"""nix-store-relief: collect the Nix store at once when its disk fills.

    nix-store-relief check --above 85 --below 80 --metrics FILE ... -- GC ARGS
    nix-store-relief hold HOURS REASON
    nix-store-relief release

`check` runs every minute. Above --above percent it runs the collection
given after `--`. Then it waits up to --settle seconds for ZFS to show the
freed space. It records what came of it in one word.

  helped      The disk is at --below percent or less.
  not-enough  It is still above --below.
  failed      The collection ended with an error or after --run-limit.
  held        None was started, because a hold stands.
  waiting     None was started, because another one has Nix's gc.lock.

After each collection comes a pause, in which none is started. It lasts
--again-hours when the last one helped, --retry-hours when it did not, and
--failed-minutes when it failed. The caller's collection decides what may go:
this program deletes nothing itself.

The dataset's own numbers count, as `zfs list` gives them: `available` is the
lesser of what its quota and what its pool leave, and the metrics carry both,
so a message can name the one that fills. The metrics are written on every
run, also when nothing was started. The message is not sent from here: an
alert rule reads the metrics and the disk's own series.

`hold` keeps `check` from starting a collection for at most 12 hours and lapses
by itself, at a restart too. It does not stop one that already runs, nor the
hourly collection.
"""

import argparse
import fcntl
import json
import os
import pwd
import subprocess
import sys
import time

HOUR = 3600
HOLD_MAX = 12 * HOUR
RATE_WINDOW = 3 * HOUR
RATE_STEP = 600
LONGEST = 30 * 24 * HOUR
RESULTS = ("none", "running", "helped", "not-enough", "failed", "held", "waiting")


def write(path, text):
    with open(path + ".tmp", "w") as f:
        f.write(text)
    os.replace(path + ".tmp", path)


def read_json(path):
    """The object in path, or None when there is none or it is unreadable."""
    try:
        with open(path) as f:
            value = json.load(f)
    except FileNotFoundError:
        return None
    except (OSError, ValueError) as e:
        print(f"nix-store-relief: ignoring {path}: {e}", file=sys.stderr)
        return None
    return value if isinstance(value, dict) else None


class Disk:
    """The dataset mounted at path, and the pool it lies in, in bytes."""

    def __init__(self, path):
        self.name, self.used, quota, self.free = self.row(path)
        self.pool, self.pool_used, _, self.pool_free = self.row(self.name.split("/")[0])
        self.quota_free = max(0, quota - self.used) if quota else None
        self.percent = 100 * self.used / (self.used + self.free)

    @staticmethod
    def row(what):
        out = subprocess.run(
            ["zfs", "list", "-H", "-p", "-o", "name,used,quota,available", what],
            check=True, capture_output=True, text=True,
        ).stdout
        name, used, quota, free = out.rstrip("\n").split("\t")
        return name, int(used), 0 if quota in ("-", "none") else int(quota), int(free)

    def figures(self):
        """Used and free bytes against each limit; a dataset without a quota
        is limited by its pool alone."""
        figures = {"pool": [self.pool_used, self.pool_free]}
        if self.quota_free is not None:
            figures["quota"] = [self.used, self.quota_free]
        return figures


def hold_until(path, now):
    """The end of the hold that stands now, or 0."""
    hold = read_json(path)
    if hold is None:
        return 0
    try:
        until = min(float(hold["until"]), os.stat(path).st_mtime + HOLD_MAX)
    except (KeyError, TypeError, ValueError, OSError) as e:
        print(f"nix-store-relief: ignoring the hold in {path}: {e!r}", file=sys.stderr)
        return 0
    return until if until > now else 0


def collecting(lock_path):
    """Whether a collection has Nix's gc.lock. It is taken shared for a
    moment, as every build takes it, so builds do not count as one."""
    try:
        with open(lock_path) as lock:
            fcntl.flock(lock, fcntl.LOCK_SH | fcntl.LOCK_NB)
    except FileNotFoundError:
        return False
    except BlockingIOError:
        return True
    return False


class Relief:
    def __init__(self, args):
        self.args = args
        self.skew = args.now - time.time() if args.now else 0
        self.state = {
            "start": 0, "end": 0, "result": "none", "blocked": None,
            "before": {}, "after": {}, "helped": [], "samples": [],
        } | (read_json(args.state) or {})
        self.held_until = 0

    def now(self):
        return time.time() + self.skew

    def sample(self, disk):
        samples = [s for s in self.state["samples"] if s[0] > self.now() - RATE_WINDOW]
        if not samples or self.now() - samples[-1][0] >= RATE_STEP:
            samples.append([self.now(), disk.used])
        self.state["samples"] = samples

    def seconds_left(self, disk):
        """Until the disk is full at the last hours' rate: what was added,
        without what was deleted meanwhile. At most 30 days."""
        samples = self.state["samples"] + [[self.now(), disk.used]]
        added = sum(max(0, b[1] - a[1]) for a, b in zip(samples, samples[1:]))
        span = samples[-1][0] - samples[0][0]
        return min(LONGEST, disk.free * span / added) if added and span else LONGEST

    def publish(self, disk):
        """Save the state and write the metrics."""
        state = self.state
        state["helped"] = [t for t in state["helped"] if t > self.now() - 24 * HOUR]
        write(self.args.state, json.dumps(state))
        lines = []

        def metric(name, help_text, samples):
            name = f"vanixiets_nix_store_relief_{name}"
            lines.extend([f"# HELP {name} {help_text}", f"# TYPE {name} gauge"])
            for labels, value in samples:
                inner = ",".join(f'{k}="{v}"' for k, v in labels.items())
                lines.append(f"{name}{{{inner}}} {value:.0f}" if inner else f"{name} {value:.0f}")

        def one(name, help_text, value):
            metric(name, help_text, [({}, value)])

        shown = state["blocked"] or state["result"]
        one("last_start_timestamp_seconds", "Start of the last collection started because the disk was filling; 0 for none.", state["start"])
        one("last_end_timestamp_seconds", "End of that collection; 0 for none.", state["end"])
        metric("result", "1 for what holds now: the last collection's result, or why none starts.",
               [({"result": r}, r == shown) for r in RESULTS])
        figures = {"now": disk.figures(), "before": state["before"], "after": state["after"]}
        for index, name in enumerate(("used_bytes", "free_bytes")):
            metric(name, f"{('Used', 'Free')[index]} bytes against the dataset's quota and in its pool, now and around the last collection.",
                   [({"limit": limit, "at": at}, pair[index])
                    for at, limits in figures.items() for limit, pair in sorted(limits.items())])
        one("full_in_seconds", "Time until the disk is full at the rate of the last three hours, at most 30 days.", self.seconds_left(disk))
        one("hold_until_timestamp_seconds", "End of the hold that keeps a collection from starting; 0 for none.", self.held_until)
        one("helped_runs_last_day", "Collections of the last 24 hours that helped.", len(state["helped"]))
        write(self.args.metrics, "\n".join(lines) + "\n")

    def check(self):
        args, state = self.args, self.state
        if state["result"] == "running":
            # The run that wrote this was killed, or the host restarted.
            print("nix-store-relief: the last collection did not end by itself")
            state.update(result="failed", end=self.now())
        disk = Disk(args.disk)
        self.sample(disk)
        self.held_until = hold_until(args.hold, self.now())
        full = disk.percent > args.above
        was_held = state["blocked"] == "held" and disk.percent > args.below
        state["blocked"] = "held" if self.held_until and (full or was_held) else None
        pause = {
            "not-enough": args.retry_hours * HOUR,
            "failed": args.failed_minutes * 60,
        }.get(state["result"], args.again_hours * HOUR)
        if full and not state["blocked"] and self.now() >= state["end"] + pause:
            if collecting(args.gc_lock):
                state["blocked"] = "waiting"
            else:
                disk = self.collect(disk)
        self.publish(disk)

    def collect(self, disk):
        args, state = self.args, self.state
        print(f"nix-store-relief: {disk.name} is {disk.percent:.1f} % full, above {args.above} %; collecting", flush=True)
        state.update(result="running", start=self.now(), end=0, before=disk.figures(), after={})
        self.publish(disk)
        code = self.run(args.gc)
        settled = time.monotonic() + args.settle
        disk = Disk(args.disk)
        while code == 0 and disk.percent > args.below and time.monotonic() < settled:
            time.sleep(min(5, args.settle))
            disk = Disk(args.disk)
        if code != 0:
            result = "failed"
        elif disk.percent <= args.below:
            result = "helped"
            state["helped"].append(self.now())
        else:
            result = "not-enough"
        state.update(result=result, end=self.now(), after=disk.figures())
        print(f"nix-store-relief: {result}: {disk.name} is {disk.percent:.1f} % full")
        return disk

    def run(self, command):
        """The command's exit status, or 1 when it was stopped at --run-limit
        or could not start. The metrics stay fresh meanwhile."""
        try:
            child = subprocess.Popen(command)
        except OSError as e:
            print(f"nix-store-relief: {e}", file=sys.stderr)
            return 1
        limit = time.monotonic() + self.args.run_limit
        while True:
            try:
                return child.wait(timeout=max(0, min(30, limit - time.monotonic())))
            except subprocess.TimeoutExpired:
                if time.monotonic() >= limit:
                    print(f"nix-store-relief: stopping the collection after {self.args.run_limit} s", file=sys.stderr)
                    child.kill()
                    child.wait()
                    return 1
                self.publish(Disk(self.args.disk))


def hold(args):
    if not 0 < args.hours * HOUR <= HOLD_MAX:
        sys.exit("nix-store-relief: a hold lasts more than 0 and at most 12 hours")
    until = time.time() + args.hours * HOUR
    who = os.environ.get("SUDO_USER") or pwd.getpwuid(os.getuid()).pw_name
    write(args.hold, json.dumps({"until": until, "by": who, "reason": args.reason}) + "\n")
    print(f"held by {who} until {time.strftime('%F %H:%M %Z', time.localtime(until))}")


def release(args):
    try:
        os.unlink(args.hold)
    except FileNotFoundError:
        print("no hold stood")


def main():
    parser = argparse.ArgumentParser(prog="nix-store-relief")
    parser.add_argument("--hold-file", dest="hold", default="/run/nix-store-relief/hold.json")
    commands = parser.add_subparsers(dest="command", required=True)
    check = commands.add_parser("check")
    check.add_argument("--disk", default="/nix")
    check.add_argument("--above", type=float, required=True)
    check.add_argument("--below", type=float, required=True)
    check.add_argument("--retry-hours", type=float, default=3)
    check.add_argument("--again-hours", type=float, default=1)
    check.add_argument("--failed-minutes", type=float, default=10)
    check.add_argument("--settle", type=float, default=180)
    check.add_argument("--run-limit", type=float, default=1800)
    check.add_argument("--gc-lock", default="/nix/var/nix/gc.lock")
    check.add_argument("--state", required=True)
    check.add_argument("--metrics", required=True)
    check.add_argument("--now", type=float, help="the time to take as now, for tests")
    check.add_argument("gc", nargs="+", help="the collection to run")
    holding = commands.add_parser("hold")
    holding.add_argument("hours", type=float)
    holding.add_argument("reason")
    commands.add_parser("release")
    args = parser.parse_args()
    if args.command == "check":
        Relief(args).check()
    else:
        {"hold": hold, "release": release}[args.command](args)


if __name__ == "__main__":
    main()
