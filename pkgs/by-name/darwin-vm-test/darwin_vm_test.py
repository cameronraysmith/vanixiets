"""darwin-vm-test: run one darwin clone test in a disposable Tart clone.

`darwin-vm-test run NAME` clones the suspended base, resumes the clone, runs
the test's script against a TartMachine and deletes the clone. It refuses on
any host but the one its configuration names, while another macOS guest runs,
and while the records directory belongs to another account or is writable by
others. Every run appends one row in devloop.runtime_test_result's shape; a
run whose every assertion passed also leaves a record per output it tried.
"""

import argparse
import datetime as dt
import json
import os
import pathlib
import pwd
import re
import shlex
import signal
import subprocess
import sys
import tempfile
import time
import traceback

from test_driver.errors import RequestedAssertionFailed
from test_driver.logger import AbstractLogger, TerminalLogger
from test_driver.machine import BaseMachine, retry

GUEST_PATH = "/nix/var/nix/profiles/default/bin:/usr/bin:/bin:/usr/sbin:/sbin"
ROW_COLUMNS = (
    "host",
    "test",
    "revision",
    "drv_path",
    "class",
    "limit_s",
    "outcome",
    "script_ms",
    "build_ms",
    "finished_at",
)


class Refusal(Exception):
    """A condition under which the app does nothing and exits non-zero."""


class TimedOut(BaseException):
    """The class timer fired; no handler for Exception in a script or the driver may swallow it."""


EXIT_MARKER = "__dvt_exit="


def guest_command(command: str) -> str:
    """The shell line every guest command runs as: root's PATH and HOME, from /.

    Its EXIT trap writes the guest's status as the last line of standard
    error: `tart exec` exits 0 when its stream ends without the guest's exit
    event, and 1 on its own errors, so its status alone is not the guest's.
    """
    return (
        f"export PATH={GUEST_PATH} HOME=/var/root; cd /; "
        f"trap \"printf '\\n{EXIT_MARKER}%d\\n' \\$? >&2\" EXIT; set -euo pipefail; {command}"
    )


def guest_status(command: str, tart_status: int, stderr: str) -> tuple[int, str]:
    """The guest's exit status from the EXIT trap's line, and STDERR without it; raise when the line is missing."""
    head, _, last = stderr.rstrip("\n").rpartition("\n")
    if not last.startswith(EXIT_MARKER):
        raise RequestedAssertionFailed(
            f"tart exec ended without the exit status of `{command}` (tart exited {tart_status}): {stderr.strip()}"
        )
    return int(last[len(EXIT_MARKER) :]), head


class TartMachine(BaseMachine):
    """nixpkgs' BaseMachine over `tart exec`, every command as root in the guest agent's environment."""

    def __init__(
        self,
        vm: str,
        tart: str,
        logger: AbstractLogger,
        tmp_dir: pathlib.Path,
        exec_timeout: dt.timedelta | None = None,
    ) -> None:
        super().__init__(
            out_dir=tmp_dir,
            name=vm,
            logger=logger,
            tmp_dir=tmp_dir,
            callbacks=None,
            keep_machine_state=False,
        )
        self.vm = vm
        self.tart = tart
        self.exec_timeout = exec_timeout
        self.process: subprocess.Popen | None = None
        self.run_log = tmp_dir / f"tart-run-{vm}.log"

    def _tart(self, *args: str, timeout: float | None = None, **kwargs) -> subprocess.CompletedProcess:
        return subprocess.run([self.tart, *args], capture_output=True, text=True, timeout=timeout, **kwargs)

    def is_up(self) -> bool:
        listed = json.loads(self._tart("list", "--format", "json", check=True).stdout)
        return any(vm["Name"] == self.vm and vm["Running"] for vm in listed)

    def requires_sync(self) -> bool:
        return False

    def _exec_answers(self) -> bool:
        try:
            return self._tart("exec", self.vm, "true", timeout=30).returncode == 0
        except subprocess.TimeoutExpired:
            return False

    def _run(self) -> None:
        with open(self.run_log, "ab") as log:
            self.process = subprocess.Popen(
                [self.tart, "run", "--no-graphics", self.vm],
                stdout=log,
                stderr=subprocess.STDOUT,
                stdin=subprocess.DEVNULL,
                start_new_session=True,
            )

    def start(self) -> None:
        """Resume (or boot) the clone, wait for `tart exec`, then set its clock."""
        if self.process is None or self.process.poll() is not None:
            with self.nested(f"starting {self.vm}"):
                self._run()
        with self.nested(f"waiting for tart exec in {self.vm}"):
            retry(lambda _last: self._exec_answers(), dt.timedelta(minutes=10))
        self.set_clock()

    def set_clock(self) -> None:
        """Set the guest's clock to this host's UTC time; no time server is asked."""
        now = dt.datetime.now(dt.timezone.utc).strftime("%m%d%H%M%Y.%S")
        self.succeed(f"date -u {now} >/dev/null")

    def shutdown(self) -> None:
        if self.process is not None and self.process.poll() is None:
            self._tart("stop", self.vm, timeout=120)
            self.wait_for_shutdown()

    def wait_for_shutdown(self, timeout: dt.timedelta | None = None) -> None:
        if self.process is not None:
            self.process.wait(timeout=timeout.total_seconds() if timeout else None)
        retry(lambda _last: not self.is_up(), timeout or dt.timedelta(minutes=2))

    def _execute(
        self,
        command: str,
        check_return: bool = True,
        check_output: bool = True,
        timeout: dt.timedelta | None = None,
    ) -> tuple[int, str]:
        limit = timeout or self.exec_timeout
        try:
            proc = self._tart(
                "exec",
                self.vm,
                "/bin/bash",
                "-c",
                guest_command(command),
                timeout=limit.total_seconds() if limit else None,
            )
        except subprocess.TimeoutExpired:
            raise RequestedAssertionFailed(f"command `{command}` did not finish within {limit}")
        status, stderr = guest_status(command, proc.returncode, proc.stderr)
        if stderr:
            self.log(f"stderr of `{command}`: {stderr.rstrip()}")
        return (status if check_return else -1, proc.stdout if check_output else "")

    def wait_for_launchd(
        self, label: str, domain: str = "system", timeout: dt.timedelta = dt.timedelta(minutes=5)
    ) -> None:
        """Wait until launchd's job DOMAIN/LABEL runs or has exited 0; raise at once on a non-zero exit."""

        def check(_last: bool) -> bool:
            status, out = self.execute(f"launchctl print {shlex.quote(domain + '/' + label)}")
            if status != 0:
                return False
            if re.search(r"^\s*state = running$", out, re.MULTILINE):
                return True
            code = re.search(r"^\s*last exit code = (-?\d+)", out, re.MULTILINE)
            if code is None:
                return False
            if int(code[1]) != 0:
                raise RequestedAssertionFailed(
                    f"launchd job {domain}/{label} is not running and its last exit code is {code[1]}"
                )
            return True

        with self.nested(f"waiting for launchd job {domain}/{label}"):
            retry(check, timeout)

    def restart(self, timeout: dt.timedelta = dt.timedelta(minutes=10)) -> None:
        """Restart the guest as root, wait until `tart exec` fails and answers again, then set its clock."""
        with self.nested(f"restarting {self.vm}"):
            try:
                self._tart("exec", self.vm, "/sbin/shutdown", "-r", "now", timeout=30)
            except subprocess.TimeoutExpired:
                pass
            retry(lambda _last: not self._exec_answers(), timeout)
            down = time.monotonic()

            def back(_last: bool) -> bool:
                if self.process is not None and self.process.poll() is not None:
                    self.log("tart run ended with the guest; booting the clone again")
                    self._run()
                return self._exec_answers()

            retry(back, timeout)
            self.log(f"tart exec answered again {time.monotonic() - down:.1f} seconds after it stopped")
        self.set_clock()

    def _refused(self, name: str, instead: str):
        raise NotImplementedError(f"{name} is not available on a darwin clone; {instead}")

    def systemctl(self, q: str, user: str | None = None) -> tuple[int, str]:
        self._refused("systemctl", "use launchctl through succeed")

    def wait_for_unit(self, unit: str, user: str | None = None, timeout=None) -> None:
        self._refused("wait_for_unit", "use wait_for_launchd")

    def get_unit_info(self, unit: str, user: str | None = None) -> dict[str, str]:
        self._refused("get_unit_info", "use wait_for_launchd or launchctl print")

    def get_unit_property(self, unit: str, property: str, user: str | None = None) -> str:
        self._refused("get_unit_property", "use launchctl print")

    def require_unit_state(self, unit: str, require_state: str = "active") -> None:
        self._refused("require_unit_state", "use wait_for_launchd")

    def start_job(self, jobname: str, user: str | None = None) -> tuple[int, str]:
        self._refused("start_job", "use launchctl kickstart")

    def stop_job(self, jobname: str, user: str | None = None) -> tuple[int, str]:
        self._refused("stop_job", "use launchctl kill or bootout")

    def send_key(self, key: str, delay=None, log: bool | None = True) -> None:
        self._refused("send_key", "the clone has no display")

    def send_chars(self, chars: str, delay=None) -> None:
        self._refused("send_chars", "the clone has no display")

    def screenshot(self, filename: str) -> None:
        self._refused("screenshot", "the clone has no display")

    def wait_for_x(self, timeout=None) -> None:
        self._refused("wait_for_x", "the clone has no display")

    def wait_for_window(self, regexp: str, timeout=None) -> None:
        self._refused("wait_for_window", "the clone has no display")

    def get_screen_text(self) -> str:
        self._refused("get_screen_text", "the clone has no display")


class ClassTimer:
    """Raise TimedOut in the main thread once the class limit has passed."""

    def __init__(self, limit_s: float) -> None:
        self.limit_s = limit_s

    def _fire(self, _signum, _frame):
        raise TimedOut(f"the class limit of {self.limit_s:g} seconds passed")

    def __enter__(self) -> "ClassTimer":
        self.previous = signal.signal(signal.SIGALRM, self._fire)
        signal.setitimer(signal.ITIMER_REAL, self.limit_s)
        return self

    def __exit__(self, *_exc) -> None:
        signal.setitimer(signal.ITIMER_REAL, 0)
        signal.signal(signal.SIGALRM, self.previous)


def refuse_unless_host(expected: str) -> None:
    host = subprocess.run(["scutil", "--get", "LocalHostName"], capture_output=True, text=True).stdout.strip()
    if host != expected:
        raise Refusal(f"darwin-vm-test runs only on {expected}; this host is {host or 'unnamed'}")


def refuse_running_guests(tart: str) -> None:
    """Refuse while any macOS guest runs under Tart: Apple's licence allows two, and the second stays free."""
    listed = json.loads(subprocess.run([tart, "list", "--format", "json"], capture_output=True, text=True, check=True).stdout)
    running = []
    for vm in listed:
        if not vm["Running"]:
            continue
        info = json.loads(
            subprocess.run([tart, "get", vm["Name"], "--format", "json"], capture_output=True, text=True, check=True).stdout
        )
        if info["OS"] == "darwin":
            running.append(vm["Name"])
    if running:
        raise Refusal(f"another macOS guest runs under Tart: {', '.join(running)}; stop it first, no clone was made")


class Records:
    """The rows and passing records under a root only the deploy account may write; the paths are handed in."""

    def __init__(self, root: pathlib.Path, rows: pathlib.Path, passed: pathlib.Path, operator: str) -> None:
        self.root = root
        self.rows = rows
        self.passed = passed
        self.operator = operator

    def ensure(self) -> None:
        me = pwd.getpwuid(os.getuid()).pw_name
        if me != self.operator:
            raise Refusal(f"run darwin-vm-test as {self.operator}, who owns {self.root}; this is {me}")
        for path in (self.root, self.rows.parent):
            if not path.exists():
                path.mkdir(mode=0o755)
                path.chmod(0o755)
            st = path.stat()
            owner = pwd.getpwuid(st.st_uid).pw_name
            if owner != self.operator or st.st_mode & 0o022:
                raise Refusal(
                    f"{path} is owned by {owner} with mode {st.st_mode & 0o7777:04o}; "
                    f"it must belong to {self.operator} and be writable by no one else"
                )

    def append_row(self, row: dict) -> None:
        assert tuple(row) == ROW_COLUMNS, f"a row's columns are {ROW_COLUMNS}, not {tuple(row)}"
        fd = os.open(self.rows, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o644)
        with os.fdopen(fd, "a") as f:
            f.write(json.dumps(row) + "\n")

    def write_passed(self, test: str, output: str, record: dict) -> pathlib.Path:
        directory = self.passed / test
        directory.mkdir(mode=0o755, parents=True, exist_ok=True)
        path = directory / f"{pathlib.PurePath(output).name.split('-', 1)[0]}.json"
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps({"output": output, **record}, indent=2) + "\n")
        tmp.chmod(0o644)
        tmp.replace(path)
        return path


def finished_at() -> str:
    return dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")


def nix(*args: str) -> str:
    return subprocess.run(["nix", *args], capture_output=True, text=True, check=True).stdout


def build(installable: str) -> str:
    built = json.loads(nix("build", "--no-link", "--json", installable))
    return built[0]["outputs"]["out"]


class Test:
    """One declared clone test, or one of its mutants, as the flake at FLAKE holds it."""

    def __init__(self, flake: str, name: str, mutant: str | None) -> None:
        self.name = name
        self.mutant = mutant
        attr = f"{flake}#darwinVmTests.aarch64-darwin.{name}"
        described = json.loads(
            nix(
                "eval",
                "--json",
                attr,
                "--apply",
                "t: { inherit (t) script class limit; variants = builtins.mapAttrs (_: v: builtins.attrNames v.exercised) t.variants; }",
            )
        )
        variant = mutant or "default"
        if variant not in described["variants"]:
            mutants = sorted(v for v in described["variants"] if v != "default")
            raise Refusal(f"{name} has no mutant {mutant}; its mutants are: {', '.join(mutants) or 'none'}")
        self.script = described["script"]
        self.size_class = described["class"]
        self.limit_s = described["limit"]
        self.toplevel = build(f"{attr}.variants.{variant}.toplevel")
        self.exercised = {
            e: build(f"{attr}.variants.{variant}.exercised.{e}") for e in described["variants"][variant]
        }
        meta = json.loads(nix("flake", "metadata", "--json", flake))
        self.revision = meta.get("revision") or meta.get("dirtyRevision") or ""
        self.row_name = name if mutant is None else f"{name}:{mutant}"


def run_script(test: Test, machine: TartMachine, run_start: dt.datetime) -> None:
    code = compile(test.script, f"darwinVmTests.aarch64-darwin.{test.name}.script", "exec")
    exec(
        code,
        {
            "machine": machine,
            "toplevel": test.toplevel,
            "exercised": test.exercised,
            "mutant": test.mutant,
            "run_start": run_start.strftime("%Y-%m-%d %H:%M:%S"),
            "retry": retry,
            "RequestedAssertionFailed": RequestedAssertionFailed,
        },
    )


def run(config: dict, args: argparse.Namespace) -> int:
    refuse_unless_host(config["host"])
    records = Records(
        pathlib.Path(config["recordsRoot"]),
        pathlib.Path(config["rowFile"]),
        pathlib.Path(config["passedDir"]),
        config["operator"],
    )
    records.ensure()
    tart = config["tart"]
    refuse_running_guests(tart)
    test = Test(args.flake, args.name, args.mutant)
    logger = TerminalLogger()
    clone = f"dvt-{args.name}-{dt.datetime.now(dt.timezone.utc).strftime('%Y%m%d%H%M%S')}"
    subprocess.run([tart, "clone", config["base"]["name"], clone], check=True)
    outcome = "failed"
    script_ms = build_ms = None
    run_start = dt.datetime.now(dt.timezone.utc)
    with tempfile.TemporaryDirectory(prefix="darwin-vm-test-") as tmp:
        machine = TartMachine(clone, tart, logger, pathlib.Path(tmp))
        try:
            began = time.monotonic()
            with ClassTimer(test.limit_s):
                machine.start()
                run_script(test, machine, run_start)
            script_ms = round((time.monotonic() - began) * 1000) - (build_ms or 0)
            outcome = "passed"
        except TimedOut as e:
            outcome = "timed_out"
            logger.error(str(e))
            script_ms = round((time.monotonic() - began) * 1000) - (build_ms or 0)
        except Exception:
            logger.error(traceback.format_exc())
        finally:
            try:
                machine.shutdown()
            except Exception:
                logger.error(traceback.format_exc())
                subprocess.run([tart, "stop", clone], capture_output=True)
            if args.keep and outcome != "passed":
                logger.log(f"kept the clone {clone}; delete it with: tart delete {clone}")
            else:
                subprocess.run([tart, "delete", clone], check=True)
    row = dict(
        zip(
            ROW_COLUMNS,
            (
                config["host"],
                test.row_name,
                test.revision,
                test.toplevel,
                test.size_class,
                test.limit_s,
                outcome,
                script_ms,
                build_ms,
                finished_at(),
            ),
        )
    )
    records.append_row(row)
    if outcome == "passed" and test.mutant is None:
        record = {"test": test.name, "outcome": outcome, "revision": test.revision, "row": row}
        for output in [test.toplevel, *test.exercised.values()]:
            print(f"passing record: {records.write_passed(test.name, output, record)}")
    print(f"{test.row_name}: {outcome}")
    return 0 if outcome == "passed" else 1


def main() -> None:
    config = json.loads(pathlib.Path(os.environ["DARWIN_VM_TEST_CONFIG"]).read_text())
    parser = argparse.ArgumentParser(prog="darwin-vm-test", description=__doc__.splitlines()[0])
    commands = parser.add_subparsers(dest="command", required=True)
    p_run = commands.add_parser("run", help="run one clone test, or one of its mutants")
    p_run.add_argument("name")
    p_run.add_argument("--mutant", help="run this mutant instead; it never leaves a passing record")
    p_run.add_argument("--keep", action="store_true", help="keep the clone of a run that did not pass")
    p_run.add_argument("--flake", default=".", help="the flake holding the test (default: the working directory)")
    args = parser.parse_args()
    try:
        sys.exit(run(config, args))
    except Refusal as e:
        print(f"darwin-vm-test: {e}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
