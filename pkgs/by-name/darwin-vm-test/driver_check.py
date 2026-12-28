"""The cases of checks.aarch64-darwin.darwin-vm-test-driver.

Run as `python driver_check.py CONFIG` with darwin_vm_test importable.
Each case drives TartMachine, the refusals, the class timer, the row writer,
the closure transfer or the base's manifest against a stub tart written here.
The stub answers from a scenario and refuses any guest command not sent in the
form TartMachine promises: root's PATH and HOME, the directory /, and
`set -euo pipefail`. Like macOS, it also refuses a write to /etc/fstab that
does not go through the guest-local ssh. The transfer cases add a stub
nix-store and a stub harmonia. A failing case names itself.
"""

import contextlib
import datetime as dt
import io
import json
import os
import pathlib
import plistlib
import pwd
import re
import subprocess
import sys
import tempfile
import time

import darwin_vm_test as dvt
from test_driver.errors import RequestedAssertionFailed
from test_driver.logger import TerminalLogger

STUB = r'''
import json, os, pathlib, re, sys, time
state = pathlib.Path(os.environ["STUB_STATE"])
scenario = json.loads((state / "scenario.json").read_text())
args = sys.argv[1:]
with open(state / "calls.log", "a") as calls:
    calls.write(json.dumps(args) + "\n")
outage = state / "outage"

def answers():
    if outage.exists():
        left = int(outage.read_text())
        if left > 0:
            outage.write_text(str(left - 1))
            return False
    return True

cmd = args[0]
if cmd == "list":
    vms = list(scenario.get("vms", []))
    if (state / "running").exists():
        vms.append({"Name": (state / "running").read_text(), "Running": True})
    print(json.dumps(vms))
elif cmd == "get":
    print(json.dumps({"OS": scenario["os"][args[1]]}))
elif cmd == "run":
    (state / "running").write_text(args[-1])
    while not (state / "stop").exists():
        time.sleep(0.05)
    (state / "running").unlink()
    (state / "stop").unlink()
elif cmd == "stop":
    (state / "stop").write_text("")
elif cmd == "exec":
    fed = args[1] == "-i"
    rest = args[3:] if fed else args[2:]
    if rest == ["true"]:
        sys.exit(0 if answers() else 1)
    if rest == ["/sbin/shutdown", "-r", "now"]:
        outage.write_text(str(scenario.get("restart_outage", 0)))
        sys.exit(0)
    prefix = (
        "export PATH=" + scenario["path"] + " HOME=/var/root; cd /; "
        + "trap \"printf '\\n__dvt_exit=%d\\n' \\$? >&2\" EXIT; set -euo pipefail; "
    )
    if rest[:2] != ["/bin/bash", "-c"] or not rest[2].startswith(prefix):
        print("stub tart: not a TartMachine command: " + repr(rest), file=sys.stderr)
        sys.exit(99)
    command = rest[2][len(prefix):]
    if command in scenario.get("unmarked", []):
        sys.exit(0)
    raw_exit = sys.exit
    sys.exit = lambda status=0: (sys.stderr.write(f"\n__dvt_exit={status}\n"), raw_exit(status))
    if re.fullmatch(r"date -u \d{12}\.\d{2} >/dev/null", command):
        with open(state / "clock.log", "a") as clock:
            clock.write(command + "\n")
        sys.exit(0)
    # As macOS does for the guest agent, which has no Full Disk Access; an
    # sshd session through the guest's own loopback has it.
    if "/etc/fstab" in command and not command.startswith("/usr/bin/ssh "):
        sys.stderr.write("/bin/bash: /etc/fstab: Operation not permitted\n")
        sys.exit(1)
    if fed:
        with open(state / "stdin.log", "a") as log:
            log.write(json.dumps([command, len(sys.stdin.buffer.read())]) + "\n")
    if command in scenario.get("triggers", []):
        (state / "triggered").write_text("")
    known = scenario.get("after", {}).get(command) if (state / "triggered").exists() else None
    if known is None:
        known = scenario["commands"].get(command)
    if known is None:
        known = next((p[1:] for p in scenario.get("patterns", []) if re.fullmatch(p[0], command)), None)
    status, out, err = known or [127, "", "stub tart: unknown command " + command]
    sys.stdout.write(out)
    sys.stderr.write(err)
    sys.exit(status)
else:
    sys.exit(98)
'''


class Capture(TerminalLogger):
    def __init__(self) -> None:
        super().__init__()
        self.lines: list[str] = []

    def log(self, message: str, attributes: dict[str, str] = {}) -> None:
        self.lines.append(message)
        super().log(message, attributes)


class Failed(Exception):
    pass


def expect(condition: bool, message: str) -> None:
    if not condition:
        raise Failed(message)


class Stub:
    def __init__(self, root: pathlib.Path) -> None:
        self.state = root / "state"
        self.state.mkdir()
        self.bin = root / "bin"
        self.bin.mkdir()
        self.tart = self.bin / "tart"
        self.tart.write_text(f"#!{sys.executable}\n{STUB}")
        self.tart.chmod(0o755)
        os.environ["STUB_STATE"] = str(self.state)
        os.environ["PATH"] = f"{self.bin}:{os.environ['PATH']}"
        self.scenario({})

    def scenario(self, commands: dict, **extra) -> None:
        (self.state / "scenario.json").write_text(
            json.dumps({"path": dvt.GUEST_PATH, "commands": commands, **extra})
        )

    def calls(self) -> list[list[str]]:
        log = self.state / "calls.log"
        return [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []

    def clock_sets(self) -> int:
        log = self.state / "clock.log"
        return len(log.read_text().splitlines()) if log.exists() else 0


def machine(stub: Stub, tmp: pathlib.Path) -> tuple[dvt.TartMachine, Capture]:
    logger = Capture()
    return dvt.TartMachine("dvt-case", str(stub.tart), logger, tmp), logger


def case_exit_status(stub, tmp):
    stub.scenario({"exit 3": [3, "", ""], "true": [0, "", ""]})
    m, _ = machine(stub, tmp)
    expect(m.execute("exit 3")[0] == 3, "a guest command's exit status 3 was not returned")
    expect(m.execute("true")[0] == 0, "a guest command's exit status 0 was not returned")


def case_lost_status(stub, tmp):
    stub.scenario({}, unmarked=["lost"])
    m, _ = machine(stub, tmp)
    try:
        m.execute("lost")
        raise Failed("a tart exec that ended without the guest's exit status was read as exit 0")
    except RequestedAssertionFailed as e:
        expect("`lost`" in str(e), f"the failure does not name the command: {e}")


def case_unterminated_stderr(stub, tmp):
    stub.scenario({"half": [4, "", "no newline"]})
    m, logger = machine(stub, tmp)
    status, _ = m.execute("half")
    expect(status == 4, f"a command whose stderr ends without a newline returned {status}, not 4")
    expect(any("no newline" in line for line in logger.lines), "its standard error was not logged")


def case_output(stub, tmp):
    stub.scenario({"emit": [0, "out\n", "err\n"]})
    m, logger = machine(stub, tmp)
    status, out = m.execute("emit")
    expect(out == "out\n", f"standard output was {out!r}, not 'out\\n'")
    expect(any("err" in line for line in logger.lines), "standard error was not logged")


def case_succeed_raises(stub, tmp):
    stub.scenario({"false": [1, "", ""]})
    m, _ = machine(stub, tmp)
    try:
        m.succeed("false")
    except RequestedAssertionFailed as e:
        expect("exit code 1" in str(e), f"succeed raised without the exit code: {e}")
        return
    raise Failed("succeed did not raise on exit status 1")


def case_launchd(stub, tmp):
    stub.scenario(
        {
            "launchctl print system/org.example.running": [0, "\tstate = running\n", ""],
            "launchctl print system/org.example.done": [0, "\tstate = not running\n\tlast exit code = 0\n", ""],
            "launchctl print system/org.example.job": [
                0,
                "\tstate = not running\n\tlast exit code = 78: EX_CONFIG\n",
                "",
            ],
            "launchctl print system/org.example.missing": [113, "", "Could not find service\n"],
        }
    )
    m, _ = machine(stub, tmp)
    m.wait_for_launchd("org.example.running", timeout=dt.timedelta(seconds=5))
    m.wait_for_launchd("org.example.done", timeout=dt.timedelta(seconds=5))
    began = time.monotonic()
    try:
        m.wait_for_launchd("org.example.job", timeout=dt.timedelta(seconds=60))
        raise Failed("a job that exited 78 was accepted")
    except RequestedAssertionFailed as e:
        expect("org.example.job" in str(e) and "78" in str(e), f"the refusal does not name the job and 78: {e}")
        expect(time.monotonic() - began < 10, "a job that exited 78 was waited on instead of refused at once")
    try:
        m.wait_for_launchd("org.example.missing", timeout=dt.timedelta(seconds=2))
        raise Failed("a missing label was accepted")
    except RequestedAssertionFailed:
        pass


def case_restart(stub, tmp):
    stub.scenario({}, restart_outage=3)
    m, logger = machine(stub, tmp)
    m.start()
    expect(stub.clock_sets() == 1, "the clock was not set once after the start")
    m.restart(timeout=dt.timedelta(seconds=30))
    expect(any("answered again" in line for line in logger.lines), "restart did not log the gap")
    expect(stub.clock_sets() == 2, "the clock was not set again after the restart")
    shutdowns = [c for c in stub.calls() if c[2:] == ["/sbin/shutdown", "-r", "now"]]
    expect(len(shutdowns) == 1, f"restart ran shutdown {len(shutdowns)} times, not once, without sudo")
    m.shutdown()
    expect(not m.is_up(), "the clone still runs after shutdown")


def case_refused_helpers(stub, tmp):
    m, _ = machine(stub, tmp)
    helpers = {
        "systemctl": (lambda: m.systemctl("status x"), "launchctl"),
        "wait_for_unit": (lambda: m.wait_for_unit("sshd"), "wait_for_launchd"),
        "get_unit_info": (lambda: m.get_unit_info("x"), "launchctl"),
        "get_unit_property": (lambda: m.get_unit_property("x", "y"), "launchctl"),
        "require_unit_state": (lambda: m.require_unit_state("x"), "wait_for_launchd"),
        "start_job": (lambda: m.start_job("x"), "launchctl"),
        "stop_job": (lambda: m.stop_job("x"), "launchctl"),
        "send_key": (lambda: m.send_key("ret"), "no display"),
        "send_chars": (lambda: m.send_chars("x"), "no display"),
        "screenshot": (lambda: m.screenshot("x"), "no display"),
        "wait_for_x": (lambda: m.wait_for_x(), "no display"),
        "wait_for_window": (lambda: m.wait_for_window("x"), "no display"),
        "get_screen_text": (lambda: m.get_screen_text(), "no display"),
    }
    for name, (call, says) in helpers.items():
        try:
            call()
            raise Failed(f"{name} did not raise")
        except NotImplementedError as e:
            expect(says in str(e), f"{name} raised without naming {says}: {e}")


def case_guest_count(stub, tmp):
    vms = [
        {"Name": "operator-mac", "Running": True},
        {"Name": "a-linux", "Running": True},
        {"Name": "stopped-mac", "Running": False},
    ]
    stub.scenario({}, vms=vms, os={"operator-mac": "darwin", "a-linux": "linux", "stopped-mac": "darwin"})
    try:
        dvt.refuse_running_guests(str(stub.tart))
        raise Failed("a running macOS guest was not refused")
    except dvt.Refusal as e:
        expect("operator-mac" in str(e), f"the refusal does not name the running guest: {e}")
        expect("a-linux" not in str(e) and "stopped-mac" not in str(e), f"the refusal names another VM: {e}")
    stub.scenario({}, vms=vms[1:], os={"a-linux": "linux", "stopped-mac": "darwin"})
    dvt.refuse_running_guests(str(stub.tart))


def case_class_timer(stub, tmp):
    for label, work in (
        ("a sleep", lambda: time.sleep(10)),
        ("a running command", lambda: subprocess.run(["sleep", "10"])),
    ):
        began = time.monotonic()
        try:
            with dvt.ClassTimer(0.5):
                work()
            raise Failed(f"the class timer did not fire during {label}")
        except dvt.TimedOut:
            expect(time.monotonic() - began < 5, f"the class timer fired late during {label}")


def case_rows(stub, tmp):
    me = __import__("pwd").getpwuid(os.getuid()).pw_name
    root = tmp / "records"
    paths = (root, root / "darwin-vm-test" / "runtime-test-result.jsonl", root / "darwin-vm-test" / "passed")
    records = dvt.Records(*paths, me)
    records.ensure()
    row = dict.fromkeys(dvt.ROW_COLUMNS, None) | {"host": "stibnite", "test": "t", "outcome": "passed"}
    records.append_row(row)
    written = json.loads(records.rows.read_text().splitlines()[-1])
    expect(tuple(written) == dvt.ROW_COLUMNS, f"a row's keys are {tuple(written)}")
    try:
        records.append_row(row | {"extra": 1})
        raise Failed("a row with a column the table lacks was written")
    except AssertionError:
        pass
    try:
        dvt.Records(*paths, "someone-else").ensure()
        raise Failed("a run as another account than the operator was not refused")
    except dvt.Refusal as e:
        expect("someone-else" in str(e), f"the refusal does not name the operator: {e}")
    (tmp / "records").chmod(0o777)
    try:
        records.ensure()
        raise Failed("a records directory writable by others was not refused")
    except dvt.Refusal as e:
        expect("0777" in str(e), f"the refusal does not name the mode: {e}")
    (tmp / "records").chmod(0o755)


def run_app(args: list[str], config: pathlib.Path, **env: str) -> subprocess.CompletedProcess:
    """The app's module with CONFIG in place of the built-in one, which its wrapper sets and no caller overrides."""
    return subprocess.run(
        [sys.executable, "-m", "darwin_vm_test", *args],
        capture_output=True,
        text=True,
        env=os.environ | {"DARWIN_VM_TEST_CONFIG": str(config), **env},
    )


def case_host(stub, tmp, config):
    scutil = stub.bin / "scutil"
    scutil.write_text("#!/bin/sh\necho argentum\n")
    scutil.chmod(0o755)
    stubbed = tmp / "config.json"
    stubbed.write_text(json.dumps(json.loads(pathlib.Path(config).read_text()) | {"tart": str(stub.tart)}))
    before = len(stub.calls())
    proc = run_app(["run", "darwin-first-activation-reboot"], stubbed)
    scutil.unlink()
    expect(proc.returncode != 0, "the app ran on argentum")
    expect("argentum" in proc.stderr, f"the app's refusal does not name argentum: {proc.stderr}")
    expect(len(stub.calls()) == before, "the app invoked tart on argentum")


NIX_STORE_STUB = r'''
import json, os, pathlib, sys
closure = json.loads(pathlib.Path(os.environ["STUB_STATE"], "closure.json").read_text())
args = sys.argv[1:]
if args[:2] == ["--query", "--requisites"]:
    print("\n".join(closure))
elif args[:2] == ["--query", "--size"]:
    print("\n".join("1000" for _ in args[2:]))
elif args[0] == "--export":
    sys.stdout.buffer.write(b"nar" * 1000 * len(args[1:]))
else:
    sys.exit(97)
'''

HARMONIA_STUB = r'''
import time
time.sleep(600)
'''

CLOSURE = [f"/nix/store/{c * 32}-{n}" for c, n in (("a", "dep"), ("b", "toplevel"))]


def write_stub(stub: Stub, name: str, source: str) -> pathlib.Path:
    path = stub.bin / name
    path.write_text(f"#!{sys.executable}\n{source}")
    path.chmod(0o755)
    return path


MOVE_CONF = "mv /etc/nix/nix.conf /etc/nix/nix.conf.before-nix-darwin"

IFCONFIG_STUB = r'''
print("lo0: flags=8049<UP,LOOPBACK>\n\tinet 127.0.0.2 netmask 0xff000000")
print("bridge100: flags=8863<UP,BROADCAST>\n\tinet 127.0.0.1 netmask 0xffffff00")
print("en0: flags=8863<UP,BROADCAST>\n\tinet 10.9.9.9 netmask 0xffffff00")
'''


def transfer_scenario(
    stub: Stub, guest_lacks: list[str], cache_status: int, gateway: str = "127.0.0.1"
) -> pathlib.Path:
    """A guest lacking GUEST_LACKS of CLOSURE behind GATEWAY, whose fetch of the host cache exits CACHE_STATUS."""
    (stub.state / "closure.json").write_text(json.dumps(CLOSURE))
    write_stub(stub, "nix-store", NIX_STORE_STUB)
    write_stub(stub, "ifconfig", IFCONFIG_STUB)
    stub.scenario(
        {
            "xargs nix-store --check-validity --print-invalid": [0, "".join(p + "\n" for p in guest_lacks), ""],
            "route -n get default | awk '/gateway:/ {print $2}'": [0, gateway + "\n", ""],
            "nix-store --import >/dev/null": [0, "", ""],
            MOVE_CONF: [0, "", ""],
        },
        patterns=[
            [r"curl -fsS --max-time \d+ http://127\.0\.0\.1:\d+/nix-cache-info >/dev/null", cache_status, "", ""],
            [r"nix copy --from http://127\.0\.0\.1:\d+ " + re.escape(CLOSURE[1]), 0, "", ""],
        ],
    )
    return write_stub(stub, "harmonia", HARMONIA_STUB)


def expect_conf_moved_last(stub: Stub) -> None:
    sent = guest_commands(stub)
    expect(sent[-1:] == [MOVE_CONF], f"the bake's nix.conf was not moved aside after the transfer: {sent[-3:]}")


def guest_commands(stub: Stub) -> list[str]:
    return [c[-1].split("set -euo pipefail; ", 1)[-1] for c in stub.calls() if c[0] == "exec"]


def harmonia_pids(logger: Capture) -> list[int]:
    return [int(m[1]) for line in logger.lines if (m := re.match(r"harmonia (\d+) serving", line))]


def expect_harmonia_gone(logger: Capture) -> None:
    pids = harmonia_pids(logger)
    expect(len(pids) == 1, f"harmonia was started {len(pids)} times, not once")
    try:
        os.kill(pids[0], 0)
    except ProcessLookupError:
        return
    raise Failed(f"harmonia {pids[0]} still runs after the transfer")


def case_transfer_cache(stub, tmp):
    exe = transfer_scenario(stub, CLOSURE, 0)
    m, logger = machine(stub, tmp)
    got = dvt.transfer(m, [CLOSURE[1]], str(exe), tmp / "cache-key.sec", tmp)
    expect(got["path"] == "cache", f"a reachable cache was not used: {got}")
    expect(got["bytes"] == 2000, f"the bytes the guest lacked are {got['bytes']}, not 2000")
    sent = guest_commands(stub)
    expect(any(c.startswith("nix copy --from http://127.0.0.1:") for c in sent), "nix copy --from did not run")
    expect("nix-store --import >/dev/null" not in sent, "the exec pipe ran although the cache answered")
    conf = (tmp / "harmonia.toml").read_text()
    expect('bind = "127.0.0.1:' in conf, f"harmonia is not bound to the guest's gateway: {conf}")
    expect(str(tmp / "cache-key.sec") in conf, f"harmonia does not sign with the bake's key: {conf}")
    expect_harmonia_gone(logger)
    expect_conf_moved_last(stub)


def case_transfer_fallback(stub, tmp):
    exe = transfer_scenario(stub, CLOSURE[1:], 7)
    m, logger = machine(stub, tmp)
    began = time.monotonic()
    got = dvt.transfer(m, [CLOSURE[1]], str(exe), tmp / "cache-key.sec", tmp, probe_s=1)
    expect(time.monotonic() - began < 8, "the probe outlasted its limit")
    expect(got["path"] == "exec-pipe", f"an unreachable cache did not fall back to the exec pipe: {got}")
    expect(got["bytes"] == 1000, f"the bytes the guest lacked are {got['bytes']}, not 1000")
    expect(not any(c.startswith("nix copy") for c in guest_commands(stub)), "nix copy ran against an unreachable cache")
    fed = [json.loads(line) for line in (stub.state / "stdin.log").read_text().splitlines()]
    expect(
        ["nix-store --import >/dev/null", 3000] in fed,
        f"the guest's import was not fed the export of the one path it lacked: {fed}",
    )
    expect_harmonia_gone(logger)
    expect_conf_moved_last(stub)


def case_transfer_nothing(stub, tmp):
    exe = transfer_scenario(stub, [], 0)
    m, logger = machine(stub, tmp)
    got = dvt.transfer(m, [CLOSURE[1]], str(exe), tmp / "cache-key.sec", tmp)
    expect(got["path"] == "none" and got["bytes"] == 0, f"a guest holding the closure was sent it: {got}")
    expect(not harmonia_pids(logger), "harmonia was started for a guest holding the closure")
    expect_conf_moved_last(stub)


def case_transfer_gateway(stub, tmp):
    for gateway in ("", "10.9.9.9"):
        exe = transfer_scenario(stub, CLOSURE, 0, gateway=gateway)
        m, logger = machine(stub, tmp)
        try:
            dvt.transfer(m, [CLOSURE[1]], str(exe), tmp / "cache-key.sec", tmp)
            raise Failed(f"a cache was served to the gateway {gateway!r}")
        except dvt.Refusal as e:
            expect("no cache was started" in str(e), f"the refusal of {gateway!r} does not say so: {e}")
        expect(not harmonia_pids(logger), f"harmonia was started for the gateway {gateway!r}")


def case_manifest(stub, tmp):
    os.environ["TART_HOME"] = str(tmp / "tart")
    tart = str(stub.tart)
    try:
        base = dvt.Base(
            {"base": {"name": "base", "digest": "sha256:d"}, "agent": "/nix/store/a-agent", "nix": "/nix/store/n-nix"}
        )
        stub.scenario({}, vms=[{"Name": "base", "Running": False}])
        try:
            base.refuse_stale(tart)
            raise Failed("a base with no manifest was accepted")
        except dvt.Refusal as e:
            expect("darwin-vm-test-bake" in str(e), f"the refusal of a missing manifest does not name the bake: {e}")
        vm = tmp / "tart" / "vms" / "base"
        vm.mkdir(parents=True)
        (vm / "config.json").write_text(json.dumps({"macAddress": "aa:aa:aa:aa:aa:aa"}))
        base.dir.mkdir(parents=True)
        current = base.expected | {"mac": "aa:aa:aa:aa:aa:aa", "seed": ["/nix/store/t-toplevel"]}
        base.manifest.write_text(json.dumps(current))
        expect(base.refuse_stale(tart)["seed"] == ["/nix/store/t-toplevel"], "a current manifest was not returned")
        for key, other in (
            ("digest", "sha256:e"),
            ("agent", "/nix/store/b-agent"),
            ("nix", "/nix/store/m-nix"),
            ("mac", "bb:bb:bb:bb:bb:bb"),
        ):
            base.manifest.write_text(json.dumps(current | {key: other}))
            try:
                base.refuse_stale(tart)
                raise Failed(f"a manifest with another {key} was accepted")
            except dvt.Refusal as e:
                expect(other in str(e) and current[key] in str(e), f"the refusal does not name both {key}s: {e}")
        base.manifest.write_text(json.dumps(current))
        stub.scenario({}, vms=[])
        try:
            base.refuse_stale(tart)
            raise Failed("a manifest whose VM tart does not list was accepted")
        except dvt.Refusal as e:
            expect("tart list shows no VM base" in str(e), f"the refusal does not name the missing VM: {e}")
    finally:
        del os.environ["TART_HOME"]


def case_arguments(stub, tmp):
    p = dvt.parser()
    a = p.parse_args(["bake", "--flake", "/src", "--disk-size", "80"])
    expect(a.act is dvt.bake and a.flake == "/src" and a.disk_size == 80, f"bake's arguments parsed as {a}")
    a = p.parse_args(["run", "t", "--mutant", "m", "--keep"])
    expect(a.act is dvt.run and (a.name, a.mutant, a.keep) == ("t", "m", True), f"run's arguments parsed as {a}")
    for bad in (["bake", "t"], ["run"], ["bake", "--disk-size", "big"]):
        try:
            with contextlib.redirect_stderr(io.StringIO()):
                p.parse_args(bad)
            raise Failed(f"{bad} was accepted")
        except SystemExit:
            pass


STORE_UUID = "184F20A0-1C52-4323-AD9E-DEF8108ACF56"
SOURCE_PARTITIONS = [
    ("disk0s1", "Apple_APFS_ISC", 524288000),
    ("disk0s2", "Apple_APFS", 44107001856),
    ("disk0s3", "Apple_APFS_Recovery", 5368672256),
]


REPAIR = "printf 'y\\n' | diskutil repairDisk disk0 >/dev/null"
# What the bake added to the 50 GB source disk to make it 100 GB, less the margin.
STORE_FLOOR = 49_000_000_000


def store_scenario(
    stub: Stub, partitions=SOURCE_PARTITIONS, container_bytes: int = 49999998976, free: int = 50000037888
) -> None:
    """A guest whose disk0 holds PARTITIONS with FREE bytes after them, where the store container comes out CONTAINER_BYTES.

    Until the partition map's repair, `diskutil list` reports no free space
    at all, so a layout read before the repair refuses.
    """

    def layout(free_bytes: int) -> str:
        disk = {
            "DeviceIdentifier": "disk0",
            "Size": sum(s for _, _, s in partitions) + free_bytes,
            "Partitions": [{"DeviceIdentifier": d, "Content": c, "Size": s} for d, c, s in partitions],
        }
        return plistlib.dumps({"AllDisksAndPartitions": [disk]}).decode()

    (stub.state / "triggered").unlink(missing_ok=True)
    stub.scenario(
        {
            "diskutil list -plist disk0": [0, layout(0), ""],
            "diskutil info -plist 'Nix Store' | plutil -extract ParentWholeDisk raw -": [0, "disk8\n", ""],
            "diskutil info -plist disk8 | plutil -extract Size raw -": [0, f"{container_bytes}\n", ""],
            "diskutil info -plist /nix | plutil -extract VolumeUUID raw -": [0, STORE_UUID + "\n", ""],
        },
        triggers=[REPAIR],
        after={"diskutil list -plist disk0": [0, layout(free), ""]},
        patterns=[[r"(?s).*", 0, "", ""]],
    )


def case_store_volume(stub, tmp):
    store_scenario(stub)
    m, _ = machine(stub, tmp)
    try:
        m.succeed("echo x >>/etc/fstab")
        raise Failed("the stub accepted an fstab write through tart exec")
    except RequestedAssertionFailed:
        pass
    size = dvt.make_store_volume(m, STORE_FLOOR)
    expect(size == 49999998976, f"the store container's size was returned as {size}")
    sent = guest_commands(stub)
    add = "diskutil addPartition disk0s3 APFS 'Nix Store' 0 >/dev/null"
    expect(add in sent, "no container was added after disk0s3")
    repair = REPAIR
    expect(
        repair in sent and sent.index(repair) < sent.index(add),
        "the partition map was not repaired before the container was added",
    )
    writes = [c for c in sent if "/etc/fstab" in c]
    expect(len(writes) == 2, f"expected the refused probe and one fstab write, got {writes}")
    line = f"UUID={STORE_UUID} /nix apfs rw,noauto,nobrowse,suid,owners"
    expect(
        writes[1] == dvt.through_local_ssh(f"echo '{line}' >>/etc/fstab"),
        f"the fstab line was not written through the guest-local ssh: {writes[1]}",
    )


def case_store_layout_refused(stub, tmp):
    for label, partitions in (
        ("a partition after the recovery container", [*SOURCE_PARTITIONS, ("disk0s4", "Apple_APFS", 1_000_000_000)]),
        ("no recovery container", SOURCE_PARTITIONS[:2]),
    ):
        store_scenario(stub, partitions)
        (stub.state / "calls.log").unlink(missing_ok=True)
        m, _ = machine(stub, tmp)
        try:
            dvt.make_store_volume(m, STORE_FLOOR)
            raise Failed(f"the store volume was made on a disk with {label}")
        except dvt.Refusal as e:
            expect("disk0 holds" in str(e), f"the refusal for {label} does not name the layout: {e}")
        partitioned = [c for c in guest_commands(stub) if "addPartition" in c or "addVolume" in c]
        expect(not partitioned, f"the disk with {label} was partitioned: {partitioned}")


def case_store_container_small(stub, tmp):
    store_scenario(stub, container_bytes=20_000_000_000)
    m, _ = machine(stub, tmp)
    try:
        dvt.make_store_volume(m, STORE_FLOOR)
        raise Failed("a store container 30 GB short of the free space was accepted")
    except RequestedAssertionFailed as e:
        expect("holds 20000000000 bytes" in str(e), f"the failure does not name the container's size: {e}")
    expect(
        not [c for c in guest_commands(stub) if "/etc/fstab" in c or "mount -mountPoint" in c],
        "the short container was mounted or given an fstab line",
    )


def case_store_container_below_floor(stub, tmp):
    store_scenario(stub, container_bytes=20_000_000_000, free=20_000_000_000)
    m, _ = machine(stub, tmp)
    try:
        dvt.make_store_volume(m, STORE_FLOOR)
        raise Failed("a store container below what the bake added was accepted because the layout showed as little free")
    except RequestedAssertionFailed as e:
        expect(f"at least {STORE_FLOOR}" in str(e), f"the failure does not name the floor: {e}")
    expect(
        not [c for c in guest_commands(stub) if "/etc/fstab" in c or "mount -mountPoint" in c],
        "the container below the floor was mounted or given an fstab line",
    )


def case_automatic_login(stub, tmp):
    probe = "who; stat -f %Su /dev/console; pgrep -x Finder || true"
    stub.scenario({probe: [0, "root\n", ""]}, patterns=[[r"(?s).*", 0, "", ""]])
    m, _ = machine(stub, tmp)
    dvt.remove_automatic_login(m)
    removals = [c for c in guest_commands(stub) if "kcpassword" in c and "autoLoginUser" in c]
    expect(
        len(removals) == 1 and removals[0].startswith("/usr/bin/ssh "),
        f"the automatic login was not removed through the guest-local ssh: {guest_commands(stub)}",
    )
    dvt.expect_no_login(m)
    stub.scenario({probe: [0, "admin    console  Dec  3 05:02\nadmin\n412\n", ""]})
    try:
        dvt.expect_no_login(m)
        raise Failed("a console login as admin passed the no-login check")
    except RequestedAssertionFailed as e:
        expect("logged in" in str(e), f"the failure does not say an account is logged in: {e}")


def case_stale_base(stub, tmp, config):
    scutil = stub.bin / "scutil"
    scutil.write_text("#!/bin/sh\necho stibnite\n")
    scutil.chmod(0o755)
    loaded = json.loads(pathlib.Path(config).read_text())
    older = "/nix/store/" + "0" * 32 + "-nix-older"
    manifest = tmp / "tart" / loaded["base"]["name"] / "manifest.json"
    manifest.parent.mkdir(parents=True)
    manifest.write_text(json.dumps({"digest": loaded["base"]["digest"], "agent": loaded["agent"], "nix": older}))
    stubbed = tmp / "config.json"
    me = pwd.getpwuid(os.getuid()).pw_name
    records = tmp / "records"
    stubbed.write_text(
        json.dumps(
            loaded
            | {
                "tart": str(stub.tart),
                "recordsRoot": str(records),
                "rowFile": str(records / "darwin-vm-test" / "runtime-test-result.jsonl"),
                "passedDir": str(records / "darwin-vm-test" / "passed"),
                "operator": me,
            }
        )
    )
    proc = run_app(["run", "darwin-first-activation-reboot"], stubbed, TART_HOME=str(tmp / "tart"))
    scutil.unlink()
    expect(proc.returncode != 0, "the app ran on a base whose Nix differs from the revision's")
    expect(
        older in proc.stderr and loaded["nix"] in proc.stderr,
        f"the refusal does not name both Nix store paths: {proc.stderr}",
    )
    expect(not stub.calls(), "the app invoked tart before refusing the stale base")


def main() -> None:
    config = sys.argv[1]
    cases = [
        case_exit_status,
        case_lost_status,
        case_unterminated_stderr,
        case_output,
        case_succeed_raises,
        case_launchd,
        case_restart,
        case_refused_helpers,
        case_guest_count,
        case_class_timer,
        case_rows,
        case_transfer_cache,
        case_transfer_fallback,
        case_transfer_nothing,
        case_manifest,
        case_arguments,
        case_transfer_gateway,
        case_store_volume,
        case_store_layout_refused,
        case_store_container_small,
        case_store_container_below_floor,
        case_automatic_login,
    ]
    app_cases = [case_host, case_stale_base]
    failures = 0
    for case in [*cases, *app_cases]:
        with tempfile.TemporaryDirectory() as d:
            root = pathlib.Path(d)
            stub = Stub(root)
            tmp = root / "tmp"
            tmp.mkdir()
            try:
                if case in app_cases:
                    case(stub, tmp, config)
                else:
                    case(stub, tmp)
                print(f"{case.__name__}: passed")
            except (Failed, Exception) as e:
                failures += 1
                print(f"{case.__name__}: FAILED: {e}", file=sys.stderr)
            finally:
                os.environ["PATH"] = os.environ["PATH"].split(":", 1)[1]
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
