"""The cases of checks.aarch64-darwin.darwin-vm-test-driver.

Run as `python driver_check.py APP CONFIG` with darwin_vm_test importable.
Each case drives TartMachine, the refusals, the class timer or the row writer
against a stub tart written here, which answers from a scenario and refuses
any guest command not sent in the form TartMachine promises: root's PATH and
HOME, the directory /, and `set -euo pipefail`. A failing case names itself.
"""

import datetime as dt
import json
import os
import pathlib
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
    rest = args[2:]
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
    status, out, err = scenario["commands"].get(command, [127, "", "stub tart: unknown command " + command])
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


def case_host(stub, tmp, app, config):
    scutil = stub.bin / "scutil"
    scutil.write_text("#!/bin/sh\necho argentum\n")
    scutil.chmod(0o755)
    stubbed = tmp / "config.json"
    stubbed.write_text(json.dumps(json.loads(pathlib.Path(config).read_text()) | {"tart": str(stub.tart)}))
    before = len(stub.calls())
    proc = subprocess.run(
        [app, "run", "darwin-first-activation-reboot"],
        capture_output=True,
        text=True,
        env=os.environ | {"DARWIN_VM_TEST_CONFIG": str(stubbed)},
    )
    scutil.unlink()
    expect(proc.returncode != 0, "the app ran on argentum")
    expect("argentum" in proc.stderr, f"the app's refusal does not name argentum: {proc.stderr}")
    expect(len(stub.calls()) == before, "the app invoked tart on argentum")


def main() -> None:
    app, config = sys.argv[1:3]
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
    ]
    failures = 0
    for case in [*cases, case_host]:
        with tempfile.TemporaryDirectory() as d:
            root = pathlib.Path(d)
            stub = Stub(root)
            tmp = root / "tmp"
            tmp.mkdir()
            try:
                if case is case_host:
                    case(stub, tmp, app, config)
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
