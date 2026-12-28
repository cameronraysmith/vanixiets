"""cases.py PROGRAM: runs nix-store-relief against a stand-in disk of 250 GB.

`zfs` on PATH answers from a file, and the stand-in collection sets that file
to what it leaves. Each case is a function of a World; the mutants at the end
are the program with one rule taken out, and the case named beside each must
then fail.
"""

import fcntl
import json
import os
import re
import subprocess
import sys
import tempfile

GB = 1000**3
HOUR = 3600
START = 1_800_000_000
PREFIX = "vanixiets_nix_store_relief_"


class World:
    def __init__(self, program):
        self.program = program
        self.dir = tempfile.mkdtemp()
        self.now = START
        self.pool_free = 80
        os.mkdir(self.path("bin"))
        self.script("bin/zfs", 'cat "$DISK.$([ "${!#}" = zroot ] && echo pool || echo set)"')
        self.fill(70)

    def path(self, name):
        return os.path.join(self.dir, name)

    def script(self, name, body):
        with open(self.path(name), "w") as f:
            f.write(f"#!{os.environ['SHELL_PROGRAM']}\n{body}\n")
        os.chmod(self.path(name), 0o755)

    def rows(self, percent):
        used = 250 * GB * percent // 100
        free = min(250 * GB - used, self.pool_free * GB)
        return (f"zroot/root/nix\t{used}\t{250 * GB}\t{free}\n",
                f"zroot\t{used + 40 * GB}\t0\t{self.pool_free * GB}\n")

    def fill(self, percent):
        for suffix, row in zip(("set", "pool"), self.rows(percent)):
            with open(self.path(f"disk.{suffix}"), "w") as f:
                f.write(row)

    def tick(self, leaves=None, code=0, minutes=1, body=None, limit=60):
        """One run of the minute, whose collection leaves the disk `leaves`
        percent full and exits with `code`. It is stopped after `limit`
        seconds of real time, which only a hanging one may reach."""
        self.now += minutes * 60
        dataset, pool = self.rows(leaves) if leaves is not None else (None, None)
        keep = "" if leaves is None else f"printf '%s' '{dataset}' > $DISK.set; printf '%s' '{pool}' > $DISK.pool\n"
        self.script("gc", f"echo \"$@\" >> $DISK.runs\n{body or ''}\n{keep}exit {code}")
        subprocess.run(
            [sys.executable, self.program, "--hold-file", self.path("hold"), "check", "--above", "85", "--below", "80",
             "--settle", "0", "--run-limit", str(limit), "--gc-lock", self.path("gc.lock"), "--state", self.path("state"),
             "--metrics", self.path("metrics"), "--now", str(self.now), "--", self.path("gc"), "--keep-recent", "6h"],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            env=os.environ | {"PATH": self.path("bin") + ":" + os.environ["PATH"], "DISK": self.path("disk")},
        )

    @property
    def runs(self):
        try:
            with open(self.path("disk.runs")) as f:
                return f.read().splitlines()
        except FileNotFoundError:
            return []

    def metric(self, name):
        with open(self.path("metrics")) as f:
            found = re.findall(rf"^{PREFIX}{re.escape(name)} (\S+)$", f.read(), re.M)
        assert len(found) == 1, f"{name}: {found}"
        return float(found[0])

    def result(self):
        with open(self.path("metrics")) as f:
            found = re.findall(rf'^{PREFIX}result{{result="([^"]+)"}} 1$', f.read(), re.M)
        assert len(found) == 1, f"results that hold: {found}"
        return found[0]


def expect(name, got, wanted):
    assert got == wanted, f"{name}: {got!r}, not {wanted!r}"


def quiet(w):
    """At 84 % nothing starts, and the metrics are written all the same."""
    w.fill(84)
    w.tick(leaves=60)
    expect("runs", w.runs, [])
    expect("result", w.result(), "none")
    expect("last start", w.metric("last_start_timestamp_seconds"), 0)


def helped(w):
    """86 %, one run with the caller's arguments, 60 %: helped."""
    w.fill(86)
    w.tick(leaves=60)
    w.tick()
    expect("runs", w.runs, ["--keep-recent 6h"])
    expect("result", w.result(), "helped")
    expect("helped runs", w.metric("helped_runs_last_day"), 1)
    expect("used before", w.metric('used_bytes{limit="quota",at="before"}'), 215 * GB)
    expect("used after", w.metric('used_bytes{limit="quota",at="after"}'), 150 * GB)


def border(w):
    """A run that leaves exactly 80 % helped; 81 % did not."""
    w.fill(86)
    w.tick(leaves=80)
    expect("result at 80", w.result(), "helped")
    w.fill(86)
    w.tick(leaves=81, minutes=61)
    expect("result at 81", w.result(), "not-enough")


def no_help(w):
    """Still 83 %: not enough, and no second run within three hours even at
    90 %; one after them. Between 80 and 85 none starts at any time."""
    w.fill(88)
    w.tick(leaves=83)
    expect("result", w.result(), "not-enough")
    w.tick(minutes=600)
    expect("runs at 83 %", len(w.runs), 1)
    w.fill(88)
    w.tick(leaves=83)
    expect("runs at 88 % again", len(w.runs), 2)
    w.fill(90)
    w.tick(minutes=170)
    expect("runs within three hours", len(w.runs), 2)
    expect("result meanwhile", w.result(), "not-enough")
    w.tick(minutes=20)
    expect("runs after three hours", len(w.runs), 3)


def again(w):
    """After a run that helped, the next waits an hour; after a day the count
    of helping runs forgets the first."""
    w.fill(86)
    w.tick(leaves=60)
    w.fill(86)
    w.tick(leaves=60, minutes=50)
    expect("runs within the hour", len(w.runs), 1)
    w.tick(leaves=60, minutes=20)
    expect("runs after it", len(w.runs), 2)
    expect("helped runs", w.metric("helped_runs_last_day"), 2)
    w.tick(minutes=23 * 60)
    expect("helped runs a day later", w.metric("helped_runs_last_day"), 1)


def failed(w):
    """A collection that ends with an error failed, whatever the disk says."""
    w.fill(88)
    w.tick(leaves=60, code=1)
    expect("result", w.result(), "failed")
    expect("helped runs", w.metric("helped_runs_last_day"), 0)


def after_failure(w):
    """A failed run is tried again after ten minutes, not before."""
    w.fill(88)
    w.tick(code=1)
    w.tick(leaves=60, minutes=9)
    expect("runs within ten minutes", len(w.runs), 1)
    w.tick(leaves=60, minutes=2)
    expect("runs after them", len(w.runs), 2)
    expect("result", w.result(), "helped")


def endless(w):
    """A collection past its limit is stopped and failed."""
    w.fill(88)
    w.tick(body="exec sleep 60", limit=1)
    expect("result", w.result(), "failed")


def killed(w):
    """A run cut off with its unit is failed at the next minute."""
    w.fill(70)
    with open(w.path("state"), "w") as f:
        json.dump({"result": "running", "start": START - 60, "end": 0}, f)
    w.tick()
    expect("result", w.result(), "failed")
    assert w.metric("last_end_timestamp_seconds") >= START, "the end is not recorded"


def held(w):
    """A hold keeps the run back and says until when; without it, it starts."""
    w.fill(88)
    with open(w.path("hold"), "w") as f:
        json.dump({"until": w.now + 2 * HOUR, "by": "someone", "reason": "signing"}, f)
    os.utime(w.path("hold"), (w.now, w.now))
    w.tick(leaves=60)
    expect("runs", w.runs, [])
    expect("result", w.result(), "held")
    expect("hold's end", w.metric("hold_until_timestamp_seconds"), START + 2 * HOUR)
    with open(w.path("metrics")) as f:
        assert "someone" not in f.read(), "the metrics name the holder"
    w.tick(leaves=60, minutes=121)
    expect("runs after the hold's end", len(w.runs), 1)
    expect("result", w.result(), "helped")


def held_too_long(w):
    """A hold written by hand for days counts for 12 hours."""
    w.fill(88)
    with open(w.path("hold"), "w") as f:
        json.dump({"until": w.now + 99 * HOUR}, f)
    os.utime(w.path("hold"), (w.now, w.now))
    w.tick(minutes=11 * 60)
    expect("runs after 11 hours", w.runs, [])
    w.tick(leaves=60, minutes=2 * 60)
    expect("runs after 13 hours", len(w.runs), 1)


def beside_another(w):
    """While another collection has gc.lock none starts; a build's shared
    lock does not hold it up."""
    w.fill(88)
    with open(w.path("gc.lock"), "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        w.tick(leaves=60)
        expect("runs", w.runs, [])
        expect("result", w.result(), "waiting")
        fcntl.flock(lock, fcntl.LOCK_SH)
        w.tick(leaves=60)
    expect("runs beside a build", len(w.runs), 1)


def pool_fills(w):
    """The pool can fill before the quota: 86 % by the pool's free space."""
    w.pool_free = 20
    w.fill(50)
    w.tick(leaves=30)
    expect("runs", len(w.runs), 1)
    expect("quota's free bytes", w.metric('free_bytes{limit="quota",at="before"}'), 125 * GB)
    expect("pool's free bytes", w.metric('free_bytes{limit="pool",at="before"}'), 20 * GB)


def rate(w):
    """25 GB added in an hour and 100 GB free: full in four hours, though
    50 GB were deleted in between."""
    w.pool_free = 200
    w.fill(70)
    w.tick()
    w.fill(80)
    w.tick(minutes=30)
    w.fill(60)
    w.tick(minutes=15)
    w.fill(60)
    w.tick(minutes=15)
    expect("full in", w.metric("full_in_seconds"), 100 * HOUR / 25)


CASES = [quiet, helped, border, no_help, again, failed, after_failure, endless, killed, held, held_too_long, beside_another, pool_fills, rate]

MUTANTS = [
    (quiet, "disk.percent > args.above", "disk.percent > args.below"),
    (border, "disk.percent <= args.below", "disk.percent < args.below"),
    (no_help, "args.retry_hours * HOUR", "0"),
    (again, "args.again_hours * HOUR", "0"),
    (after_failure, "args.failed_minutes * 60", "args.retry_hours * HOUR"),
    (after_failure, "args.failed_minutes * 60", "0"),
    (failed, 'if code != 0:\n            result = "failed"\n        elif', "if"),
    (killed, 'if state["result"] == "running":', "if False:"),
    (held, 'if self.held_until and (full or was_held)', "if False"),
    (held_too_long, ", os.stat(path).st_mtime + HOLD_MAX)", ", float('inf'))"),
    (beside_another, "if collecting(args.gc_lock):", "if False:"),
    (beside_another, "fcntl.LOCK_SH | ", "fcntl.LOCK_EX | "),
    (pool_fills, 'figures = {"pool": [self.pool_used, self.pool_free]}', 'figures = {"pool": [self.used, self.quota_free]}'),
    (rate, "max(0, b[1] - a[1])", "b[1] - a[1]"),
]


def main():
    program = sys.argv[1]
    for case in CASES:
        case(World(program))
        print(f"ok {case.__name__}")
    with open(program) as f:
        source = f.read()
    for number, (case, rule, without) in enumerate(MUTANTS):
        assert source.count(rule) == 1, f"mutant {number}: {rule!r} is not in the program exactly once"
        mutant = os.path.join(tempfile.mkdtemp(), "mutant.py")
        with open(mutant, "w") as f:
            f.write(source.replace(rule, without))
        try:
            case(World(mutant))
        except AssertionError as e:
            print(f"ok {case.__name__} fails without {rule!r}: {e}")
        else:
            sys.exit(f"{case.__name__} passes without {rule!r}")


if __name__ == "__main__":
    main()
