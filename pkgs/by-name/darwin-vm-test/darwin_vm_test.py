"""darwin-vm-test: run one darwin clone test in a disposable Tart clone.

`darwin-vm-test run NAME` clones the suspended base, resumes the clone, moves
the test configuration's closure into it, runs the test's script against a
TartMachine and deletes the clone. It refuses on any host but the one its
configuration names, while another macOS guest runs, while the records
directory belongs to another account or is writable by others, and when the
base's manifest differs from this revision's. Every run appends one row in
devloop.runtime_test_result's shape; a run whose every assertion passed also
leaves a record per output it tried. `darwin-vm-test bake` makes the base.
"""

import argparse
import contextlib
import datetime as dt
import hashlib
import ipaddress
import json
import os
import pathlib
import plistlib
import pwd
import re
import shlex
import signal
import socket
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
    "available_mib",
    "zfs_cache_mib",
    "needed_mib",
    "reason",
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

    def _run(self, *flags: str) -> None:
        with open(self.run_log, "ab") as log:
            self.process = subprocess.Popen(
                [self.tart, "run", "--no-graphics", *flags, self.vm],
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

    def pipe(self, command: str, stdin) -> str:
        """Run COMMAND as `_execute` does with STDIN (bytes or a file) as its standard input; raise unless it exits 0."""
        feed = {"input": stdin} if isinstance(stdin, bytes) else {"stdin": stdin}
        proc = subprocess.run(
            [self.tart, "exec", "-i", self.vm, "/bin/bash", "-c", guest_command(command)],
            capture_output=True,
            **feed,
        )
        status, stderr = guest_status(command, proc.returncode, proc.stderr.decode(errors="replace"))
        if stderr:
            self.log(f"stderr of `{command}`: {stderr.rstrip()}")
        if status != 0:
            raise RequestedAssertionFailed(f"command `{command}` failed (exit code {status})")
        return proc.stdout.decode()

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


def requisites(*paths: str) -> list[str]:
    """The closure of PATHS on this host, each path after every path it refers to."""
    return subprocess.run(
        ["nix-store", "--query", "--requisites", *paths], capture_output=True, text=True, check=True
    ).stdout.split()


def tart_home() -> pathlib.Path:
    return pathlib.Path(os.environ.get("TART_HOME") or pathlib.Path.home() / ".tart")


class Base:
    """The suspended base and, beside it outside Tart's own directories, its manifest and the run cache's key."""

    def __init__(self, config: dict) -> None:
        self.name = config["base"]["name"]
        self.dir = tart_home() / self.name
        self.manifest = self.dir / "manifest.json"
        self.secret_key = self.dir / "cache-key.sec"
        self.public_key = self.dir / "cache-key.pub"
        self.expected = {"digest": config["base"]["digest"], "agent": config["agent"], "nix": config["nix"]}

    def mac(self) -> str:
        return json.loads((tart_home() / "vms" / self.name / "config.json").read_text())["macAddress"]

    def refuse_stale(self, tart: str) -> dict:
        """Return the manifest, or refuse, naming both values, when it differs from this revision's or from the VM."""
        if not self.manifest.exists():
            raise Refusal(f"{self.manifest} does not exist; bake the base first with: just host darwin-vm-test-bake")
        manifest = json.loads(self.manifest.read_text())
        stale = [
            f"{key}: the base has {manifest.get(key)}, this revision {value}"
            for key, value in self.expected.items()
            if manifest.get(key) != value
        ]
        if not stale:
            listed = json.loads(
                subprocess.run([tart, "list", "--format", "json"], capture_output=True, text=True, check=True).stdout
            )
            if not any(vm["Name"] == self.name for vm in listed):
                stale.append(f"tart list shows no VM {self.name}, which {self.manifest} describes")
            elif manifest.get("mac") != self.mac():
                stale.append(f"mac: the manifest has {manifest.get('mac')}, the VM {self.mac()}")
        if stale:
            raise Refusal(
                f"the base {self.name} differs from this revision; "
                + "; ".join(stale)
                + "; bake it again with: just host darwin-vm-test-bake"
            )
        return manifest


PROBE_S = 10


def missing_paths(machine: TartMachine, roots: list[str]) -> list[str]:
    """The paths of ROOTS' closure the guest store lacks, each after every path it refers to."""
    closure = requisites(*roots)
    invalid = set(
        machine.pipe("xargs nix-store --check-validity --print-invalid", "\n".join(closure).encode()).split()
    )
    return [p for p in closure if p in invalid]


def send_paths(machine: TartMachine, paths: list[str]) -> None:
    """Stream PATHS, ordered as `requisites` orders them, into the guest store through `tart exec -i`."""
    export = subprocess.Popen(["nix-store", "--export", *paths], stdout=subprocess.PIPE)
    machine.pipe("nix-store --import >/dev/null", export.stdout)
    export.stdout.close()
    if export.wait() != 0:
        raise RequestedAssertionFailed(f"nix-store --export exited {export.returncode}")


def bridge_addresses() -> set[str]:
    """The IPv4 addresses of this host's bridge interfaces, where Tart's shared network puts each guest's gateway."""
    addresses, interface = set(), ""
    for line in subprocess.run(["ifconfig"], capture_output=True, text=True, check=True).stdout.splitlines():
        if line and not line[0].isspace():
            interface = line.split(":", 1)[0]
        elif interface.startswith("bridge") and (inet := re.match(r"\s+inet (\S+)", line)):
            addresses.add(inet[1])
    return addresses


def cache_address(gateway: str) -> str:
    """GATEWAY, once it is a private IPv4 address of one of this host's bridges; refuse anything else."""
    try:
        address = ipaddress.ip_address(gateway)
    except ValueError:
        raise Refusal(f"the guest's default gateway {gateway!r} is not an IP address; no cache was started")
    if address.version != 4 or not address.is_private or gateway not in bridge_addresses():
        raise Refusal(
            f"the guest's default gateway {gateway} is not a private IPv4 address of this host's bridges; "
            "no cache was started"
        )
    return gateway


def free_port(address: str) -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind((address, 0))
        return s.getsockname()[1]


@contextlib.contextmanager
def harmonia(exe: str, address: str, key: pathlib.Path, tmp: pathlib.Path, logger: AbstractLogger):
    """Serve this host's store on ADDRESS, signed with KEY, for as long as the block runs."""
    bind = f"{address}:{free_port(address)}"
    conf = tmp / "harmonia.toml"
    conf.write_text(f"bind = {json.dumps(bind)}\nsign_key_paths = [{json.dumps(str(key))}]\n")
    with open(tmp / "harmonia.log", "ab") as log:
        proc = subprocess.Popen(
            [exe],
            env=os.environ | {"CONFIG_FILE": str(conf)},
            stdout=log,
            stderr=subprocess.STDOUT,
            stdin=subprocess.DEVNULL,
            start_new_session=True,
        )
    logger.log(f"harmonia {proc.pid} serving on {bind}")
    try:
        yield f"http://{bind}"
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()


def cache_answers(machine: TartMachine, url: str, within_s: float) -> bool:
    """Whether the guest fetches URL's nix-cache-info within WITHIN_S seconds."""
    deadline = time.monotonic() + within_s
    while True:
        left = deadline - time.monotonic()
        if left <= 0:
            return False
        fetch = f"curl -fsS --max-time {max(1, round(left))} {url}/nix-cache-info >/dev/null"
        if machine.execute(fetch)[0] == 0:
            return True
        time.sleep(min(1.0, max(0.0, deadline - time.monotonic())))


def transfer(
    machine: TartMachine,
    roots: list[str],
    harmonia_exe: str,
    key: pathlib.Path,
    tmp: pathlib.Path,
    probe_s: float = PROBE_S,
) -> dict:
    """Move ROOTS' closure into the guest: from a host cache on the clone's gateway, or through `tart exec -i`.

    Return the path taken (`cache`, `exec-pipe`, or `none` when the guest
    held the closure), the bytes the guest lacked and the milliseconds taken.
    """
    began = time.monotonic()
    missing = missing_paths(machine, roots)
    taken, size = "none", 0
    if missing:
        size = sum(int(n) for n in subprocess.run(
            ["nix-store", "--query", "--size", *missing], capture_output=True, text=True, check=True
        ).stdout.split())
        gateway = machine.succeed("route -n get default | awk '/gateway:/ {print $2}'").strip()
        with harmonia(harmonia_exe, cache_address(gateway), key, tmp, machine.logger) as url:
            if cache_answers(machine, url, probe_s):
                taken = "cache"
                machine.succeed(f"nix copy --from {url} {' '.join(roots)}", timeout=dt.timedelta(hours=1))
        if taken == "none":
            taken = "exec-pipe"
            machine.log(f"the guest did not fetch {url}/nix-cache-info within {probe_s:g} seconds; using tart exec")
            send_paths(machine, missing)
    # The bake's nix.conf names the cache key the transfer needed; nix-darwin
    # refuses to activate over an /etc file it does not recognise.
    machine.succeed("mv /etc/nix/nix.conf /etc/nix/nix.conf.before-nix-darwin")
    return {"path": taken, "bytes": size, "ms": round((time.monotonic() - began) * 1000)}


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
    base = Base(config)
    manifest = base.refuse_stale(tart)
    refuse_running_guests(tart)
    test = Test(args.flake, args.name, args.mutant)
    logger = TerminalLogger()
    clone = f"dvt-{args.name}-{dt.datetime.now(dt.timezone.utc).strftime('%Y%m%d%H%M%S')}"
    subprocess.run([tart, "clone", config["base"]["name"], clone], check=True)
    outcome = "failed"
    script_ms = build_ms = None
    closure = None
    run_start = dt.datetime.now(dt.timezone.utc)
    with tempfile.TemporaryDirectory(prefix="darwin-vm-test-") as tmp:
        machine = TartMachine(clone, tart, logger, pathlib.Path(tmp))
        try:
            began = time.monotonic()
            with ClassTimer(test.limit_s):
                machine.start()
                closure = transfer(
                    machine,
                    [test.toplevel, *test.exercised.values()],
                    config["harmonia"],
                    base.secret_key,
                    pathlib.Path(tmp),
                )
                build_ms = closure["ms"]
                run_script(test, machine, run_start)
            script_ms = round((time.monotonic() - began) * 1000) - build_ms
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
                None,
                None,
                None,
                None,
                finished_at(),
            ),
        )
    )
    records.append_row(row)
    if outcome == "passed" and test.mutant is None:
        record = {
            "test": test.name,
            "outcome": outcome,
            "revision": test.revision,
            "base": manifest,
            "closure": closure,
            "row": row,
        }
        for output in [test.toplevel, *test.exercised.values()]:
            print(f"passing record: {records.write_passed(test.name, output, record)}")
    print(f"{test.row_name}: {outcome}")
    return 0 if outcome == "passed" else 1


AGENT_LABEL = "org.vanixiets.tart-guest-rpc"
AGENT_BIN = "/usr/local/libexec/tart-guest-agent"
NIX_PROFILE = "/nix/var/nix/profiles/default"
BUILD_GID = 350
BUILD_USERS = 32
LOCAL_SSH_KEY = "/var/db/vanixiets/local-ssh-key"
# sshd takes the first value it reads for an option, and reads sshd_config.d
# in name order, so the drop-in sorts before macOS's own 100-macos.conf.
SSHD_DROP_IN = "/etc/ssh/sshd_config.d/050-vanixiets.conf"


def through_local_ssh(command: str) -> str:
    """COMMAND as root through `sudo -n` in an sshd session as admin on the guest's own loopback.

    A command the guest agent runs has no Full Disk Access, so macOS denies it
    some writes, /etc/fstab among them. No script can grant that access with
    System Integrity Protection on, but an sshd session holds it while Remote
    Login is on. Loopback is outside Local Network privacy, so stibnite never
    opens an ssh connection after the first contact.
    """
    return (
        f"/usr/bin/ssh -i {LOCAL_SSH_KEY} -o BatchMode=yes -o StrictHostKeyChecking=no "
        "-o UserKnownHostsFile=/dev/null -o LogLevel=ERROR admin@localhost "
        + shlex.quote(f"sudo -n /bin/sh -c {shlex.quote(command)}")
    )


def launch_daemon(label: str, program: list[str], **extra) -> bytes:
    return plistlib.dumps(
        {
            "Label": label,
            "ProgramArguments": program,
            "RunAtLoad": True,
            "StandardOutPath": f"/var/log/{label}.log",
            "StandardErrorPath": f"/var/log/{label}.log",
            **extra,
        }
    )


class FirstContact:
    """Apple's /usr/bin/ssh as the image's admin, used once, before the guest agent serves `tart exec`.

    The source image logs in admin/admin with passwordless sudo; the
    password is given through SSH_ASKPASS, so no other client is needed.
    """

    def __init__(self, ip: str, tmp: pathlib.Path) -> None:
        askpass = tmp / "askpass"
        askpass.write_text("#!/bin/sh\necho admin\n")
        askpass.chmod(0o700)
        self.env = os.environ | {"SSH_ASKPASS": str(askpass), "SSH_ASKPASS_REQUIRE": "force", "DISPLAY": ":0"}
        self.ssh = [
            "/usr/bin/ssh",
            *("-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=/dev/null"),
            *("-o", "PubkeyAuthentication=no", "-o", "PreferredAuthentications=password,keyboard-interactive"),
            *("-o", "ConnectTimeout=10", "-o", "LogLevel=ERROR"),
            f"admin@{ip}",
        ]

    def run(self, command: str, stdin: bytes | None = None, check: bool = True) -> subprocess.CompletedProcess:
        return subprocess.run([*self.ssh, command], input=stdin or b"", capture_output=True, env=self.env, check=check)

    def install(self, content: bytes, path: str, mode: str) -> None:
        staged = f"/tmp/{pathlib.PurePath(path).name}"
        self.run(f"cat > {shlex.quote(staged)}", content)
        self.run(
            f"sudo -n install -d -m 0755 {shlex.quote(str(pathlib.PurePath(path).parent))} && "
            f"sudo -n install -m {mode} -o root -g wheel {shlex.quote(staged)} {shlex.quote(path)} && "
            f"rm {shlex.quote(staged)}"
        )


def install_agent(machine: TartMachine, agent: str, tmp: pathlib.Path) -> None:
    """Install the guest agent as the root `--run-rpc` daemon and the guest-local ssh key, then wait for `tart exec`.

    The first contact ends by limiting sshd to keys: Remote Login stays on for
    the guest's own loopback (`through_local_ssh`), with no password accepted.
    """
    if requisites(agent) != [agent]:
        raise Refusal(f"the guest agent {agent} refers to other store paths; the bake copies its binary alone")
    ip = subprocess.run(
        [machine.tart, "ip", "--wait", "600", machine.vm], capture_output=True, text=True, check=True
    ).stdout.strip()
    contact = FirstContact(ip, tmp)
    with machine.nested(f"first contact with admin@{ip} through /usr/bin/ssh"):
        retry(lambda _last: contact.run("true", check=False).returncode == 0, dt.timedelta(minutes=10))
        contact.install(pathlib.Path(agent, "bin", "tart-guest-agent").read_bytes(), AGENT_BIN, "0755")
        plist = f"/Library/LaunchDaemons/{AGENT_LABEL}.plist"
        contact.install(launch_daemon(AGENT_LABEL, [AGENT_BIN, "--run-rpc"], KeepAlive=True), plist, "0644")
        contact.run(f"sudo -n launchctl bootstrap system {plist}")
        key = shlex.quote(LOCAL_SSH_KEY)
        contact.run(
            f"sudo -n install -d -m 0700 {shlex.quote(str(pathlib.PurePath(LOCAL_SSH_KEY).parent))} && "
            f"sudo -n ssh-keygen -q -t ed25519 -N '' -C vanixiets-local -f {key} && "
            f"install -d -m 0700 ~/.ssh && sudo -n cat {key}.pub >>~/.ssh/authorized_keys && "
            "chmod 0600 ~/.ssh/authorized_keys"
        )
        contact.install(b"PasswordAuthentication no\nKbdInteractiveAuthentication no\n", SSHD_DROP_IN, "0644")
    with machine.nested(f"waiting for tart exec in {machine.vm}"):
        retry(lambda _last: machine._exec_answers(), dt.timedelta(minutes=5))
    with machine.nested("checking the guest-local ssh and that sshd takes keys only"):
        machine.succeed(
            through_local_ssh(
                "sshd -T | grep -x 'passwordauthentication no' >/dev/null && sshd -T | grep -x 'kbdinteractiveauthentication no' >/dev/null"
            )
        )


def harden(machine: TartMachine) -> None:
    """Gatekeeper on, as on the fleet's Macs, and network time off, so the clock follows stibnite's alone."""
    machine.succeed("spctl --global-enable")
    machine.succeed(through_local_ssh("systemsetup -setusingnetworktime off >/dev/null"))
    machine.succeed(through_local_ssh("systemsetup -getusingnetworktime | grep ': Off$' >/dev/null"))


def remove_automatic_login(machine: TartMachine) -> None:
    """Remove the source image's automatic login as admin; `expect_no_login` after the cold boot judges the result."""
    machine.succeed(
        through_local_ssh(
            "rm -f /etc/kcpassword; "
            "defaults delete /Library/Preferences/com.apple.loginwindow autoLoginUser 2>/dev/null || true"
        )
    )


def expect_no_login(machine: TartMachine) -> None:
    """No account holds the console or any session, and no Finder runs."""
    status, out = machine.execute("who; stat -f %Su /dev/console; pgrep -x Finder || true")
    if status != 0 or out.split() != ["root"]:
        raise RequestedAssertionFailed(
            f"an account is logged in after the cold boot: `who`, the console's owner and Finder read {out!r}"
        )


# The partitions the source image's disk holds, in order; the free space
# after them is where the Nix store's container goes.
SOURCE_LAYOUT = [("disk0s1", "Apple_APFS_ISC"), ("disk0s2", "Apple_APFS"), ("disk0s3", "Apple_APFS_Recovery")]
# How far the store's container may fall short of the free space it is given,
# which the partition map's alignment takes.
STORE_CONTAINER_MARGIN = 1_000_000_000


def free_after_recovery(layout: dict) -> int:
    """The bytes free after the recovery container in LAYOUT, `diskutil list -plist disk0`; refuse any other layout.

    macOS refuses to delete the recovery container while System Integrity
    Protection is on, and the source image's free space lies after it, so the
    system container cannot grow; the store gets a container of its own there.
    """
    disk = layout["AllDisksAndPartitions"][0]
    partitions = disk.get("Partitions", [])
    found = [(p["DeviceIdentifier"], p["Content"]) for p in partitions]
    if found != SOURCE_LAYOUT:
        raise Refusal(f"disk0 holds {found}, not the source image's {SOURCE_LAYOUT}; nothing was partitioned")
    free = disk["Size"] - sum(p["Size"] for p in partitions)
    if free < STORE_CONTAINER_MARGIN:
        raise Refusal(f"disk0 has {free} bytes free after the recovery container; bake with a larger --disk-size")
    return free


def make_store_volume(machine: TartMachine, floor: int) -> int:
    """The APFS volume "Nix Store" at /nix, on a container of its own; return the container's size in bytes.

    The partition map repaired and verified, the layout read and checked,
    synthetic.conf, a container in the free space after the recovery
    container, the volume remounted at /nix with ownership on, its fstab
    line and a mount daemon for boot. `tart set --disk-size` enlarges the
    disk but not its partition map, which `diskutil` cannot add a partition
    to until it is repaired, so the layout is read only after the repair.
    The container must reach FLOOR bytes, what the bake added to the disk
    less the margin, whatever the layout reports as free. The fstab line
    goes through `through_local_ssh`: macOS denies the guest agent's commands
    that write /etc/fstab.
    """
    with machine.nested("making the Nix Store volume"):
        machine.succeed(
            "printf 'y\\n' | diskutil repairDisk disk0 >/dev/null",
            "diskutil verifyDisk disk0 >/dev/null",
        )
        free = free_after_recovery(plistlib.loads(machine.succeed("diskutil list -plist disk0").encode()))
        machine.succeed("grep -qx nix /etc/synthetic.conf 2>/dev/null || echo nix >>/etc/synthetic.conf")
        # apfs.util -t exits non-zero even when it creates the synthetic
        # entries; the test of /nix that follows is the check.
        machine.succeed(
            "/System/Library/Filesystems/apfs.fs/Contents/Resources/apfs.util -t >/dev/null 2>&1 || true; test -d /nix"
        )
        machine.succeed("diskutil addPartition disk0s3 APFS 'Nix Store' 0 >/dev/null")
        container = machine.succeed("diskutil info -plist 'Nix Store' | plutil -extract ParentWholeDisk raw -").strip()
        size = int(machine.succeed(f"diskutil info -plist {container} | plutil -extract Size raw -"))
        if size < free - STORE_CONTAINER_MARGIN or size < floor:
            raise RequestedAssertionFailed(
                f"the Nix Store container {container} has {size} bytes, which is too small: {free} bytes were free, "
                f"it may be at most {STORE_CONTAINER_MARGIN} smaller than that, and the bake added at least {floor}"
            )
        machine.succeed(
            "diskutil unmount 'Nix Store'",
            "diskutil mount -mountPoint /nix 'Nix Store'",
            "diskutil enableOwnership /nix",
        )
        uuid = machine.succeed("diskutil info -plist /nix | plutil -extract VolumeUUID raw -").strip()
        machine.succeed(through_local_ssh(f"echo 'UUID={uuid} /nix apfs rw,noauto,nobrowse,suid,owners' >>/etc/fstab"))
        machine.pipe(
            "cat >/Library/LaunchDaemons/org.nixos.darwin-store.plist",
            launch_daemon(
                "org.nixos.darwin-store", ["/usr/sbin/diskutil", "mount", "-mountPoint", "/nix", "Nix Store"]
            ),
        )
    return size


def install_nix(
    machine: TartMachine, nix: str, version: str, features: list[str], public_key: str, store_floor: int
) -> int:
    """Install NIX from this host's store as the multi-user Nix of the guest, without an installer.

    The guest gets:

    - an APFS volume "Nix Store" at /nix (synthetic.conf, its own container of
      at least STORE_FLOOR bytes, fstab, a mount daemon for boot);
    - the build group and users at the ids nix-darwin expects;
    - Nix's closure, unpacked through `tart exec -i` and registered with
      `nix-store --load-db`;
    - nix.conf, the default profile and the nix-daemon.

    Return the store container's size in bytes.
    """
    store_bytes = make_store_volume(machine, store_floor)
    with machine.nested("adding the build group and users"):
        machine.succeed(f"dseditgroup -o create -r 'Nix build group for nix-daemon' -i {BUILD_GID} nixbld")
        for i in range(1, BUILD_USERS + 1):
            user = f"/Users/_nixbld{i}"
            machine.succeed(
                f"dscl . -create {user} UniqueID {BUILD_GID + i}",
                f"dscl . -create {user} PrimaryGroupID {BUILD_GID}",
                f"dscl . -create {user} IsHidden 1",
                f"dscl . -create {user} NFSHomeDirectory /var/empty",
                f"dscl . -create {user} UserShell /sbin/nologin",
                f"dscl . -create {user} RealName 'Nix build user {i}'",
                f"dseditgroup -o edit -t user -a _nixbld{i} nixbld",
            )
    with machine.nested(f"unpacking and registering {nix}"):
        closure = requisites(nix)
        machine.succeed("install -d -m 0755 /nix/var/nix /nix/var/nix/profiles", "install -d -m 1775 -g nixbld /nix/store")
        tar = subprocess.Popen(["tar", "-cf", "-", "-C", "/", *(p.lstrip("/") for p in closure)], stdout=subprocess.PIPE)
        machine.pipe("tar -xpf - -C /", tar.stdout)
        tar.stdout.close()
        if tar.wait() != 0:
            raise RequestedAssertionFailed(f"tar of {nix}'s closure exited {tar.returncode}")
        db = subprocess.run(["nix-store", "--dump-db", *closure], capture_output=True, check=True).stdout
        machine.pipe(f"{nix}/bin/nix-store --load-db", db)
        machine.succeed(f"{nix}/bin/nix-store --verify --check-contents")
    with machine.nested("configuring Nix and starting its daemon"):
        conf = (
            f"build-users-group = nixbld\n"
            f"experimental-features = {' '.join(features)}\n"
            f"trusted-users = root admin\n"
            f"extra-trusted-public-keys = {public_key}\n"
        )
        machine.pipe("install -d -m 0755 /etc/nix && cat >/etc/nix/nix.conf", conf.encode())
        machine.succeed(f"{nix}/bin/nix-env --profile {NIX_PROFILE} --set {nix}")
        daemon = "/Library/LaunchDaemons/org.nixos.nix-daemon.plist"
        machine.pipe(
            f"cat >{daemon}",
            launch_daemon(
                "org.nixos.nix-daemon",
                ["/bin/sh", "-c", f"/bin/wait4path /nix/store && exec {NIX_PROFILE}/bin/nix-daemon"],
                KeepAlive=True,
            ),
        )
        machine.succeed(f"launchctl bootstrap system {daemon}")
    verify_nix(machine, version)
    return store_bytes


def verify_nix(machine: TartMachine, version: str) -> None:
    """The guest's Nix is VERSION, and its store answers root and admin through the daemon."""
    reported = machine.succeed("nix --version").strip()
    if not reported.endswith(f" {version}"):
        raise RequestedAssertionFailed(f"the guest's nix --version printed {reported!r}, not version {version}")
    machine.wait_until_succeeds("nix store ping --store daemon", timeout=dt.timedelta(minutes=1))
    machine.succeed(f"sudo -u admin -H {NIX_PROFILE}/bin/nix store ping")


def seed(flake: str) -> tuple[list[str], list[str]]:
    """The default toplevels of every declared test at FLAKE, and their closures' intersection, ordered."""
    attr = f"{flake}#darwinVmTests.aarch64-darwin"
    names = json.loads(nix("eval", "--json", attr, "--apply", "builtins.attrNames"))
    toplevels = [build(f"{attr}.{name}.variants.default.toplevel") for name in names]
    closures = [requisites(t) for t in toplevels]
    common = set.intersection(*map(set, closures)) if closures else set()
    return toplevels, [p for p in (closures[0] if closures else []) if p in common]


def guest_readings(machine: TartMachine) -> dict:
    return {
        name: machine.execute(command)[1].strip()
        for name, command in (
            ("sw_vers", "sw_vers"),
            ("csrutil", "csrutil status"),
            ("spctl", "spctl --status"),
            ("fdesetup", "fdesetup status"),
            ("container", "diskutil info -plist / | plutil -extract ParentWholeDisk raw - | xargs diskutil info"),
        )
    }


def bake(config: dict, args: argparse.Namespace) -> int:
    """Make the suspended base from Cirrus's image at the recorded digest."""
    refuse_unless_host(config["host"])
    me = pwd.getpwuid(os.getuid()).pw_name
    if me != config["operator"]:
        raise Refusal(f"run the bake as {config['operator']}, whose ~/.tart the runs use; this is {me}")
    tart = config["tart"]
    base = Base(config)
    listed = json.loads(subprocess.run([tart, "list", "--format", "json"], capture_output=True, text=True, check=True).stdout)
    if base.dir.exists() or any(vm["Name"] == base.name for vm in listed):
        raise Refusal(f"{base.name} exists; remove it first with: tart delete {base.name}; rm -r {base.dir}")
    refuse_running_guests(tart)
    toplevels, seeded = seed(args.flake)
    logger = TerminalLogger()
    base.dir.mkdir(mode=0o700, parents=True)
    try:
        secret = nix("key", "generate-secret", "--key-name", f"{base.name}-1")
        fd = os.open(base.secret_key, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "w") as f:
            f.write(secret)
        public = subprocess.run(
            ["nix", "key", "convert-secret-to-public"], input=secret, capture_output=True, text=True, check=True
        ).stdout.strip()
        base.public_key.write_text(public + "\n")
        subprocess.run([tart, "clone", config["base"]["source"], base.name], check=True)
        source_gb = json.loads(
            subprocess.run([tart, "get", base.name, "--format", "json"], capture_output=True, text=True, check=True).stdout
        )["Disk"]
        # Tart's disk sizes are in units of 10^9 bytes.
        store_floor = (args.disk_size - source_gb) * 1_000_000_000 - STORE_CONTAINER_MARGIN
        subprocess.run([tart, "set", base.name, "--disk-size", str(args.disk_size)], check=True)
        with tempfile.TemporaryDirectory(prefix="darwin-vm-test-bake-") as tmp:
            machine = TartMachine(base.name, tart, logger, pathlib.Path(tmp), exec_timeout=dt.timedelta(minutes=30))
            machine._run()
            install_agent(machine, config["agent"], pathlib.Path(tmp))
            harden(machine)
            remove_automatic_login(machine)
            store_bytes = install_nix(
                machine, config["nix"], config["nixVersion"], config["nixExperimentalFeatures"], public, store_floor
            )
            if seeded:
                with machine.nested(f"seeding {len(seeded)} paths common to {len(toplevels)} toplevels"):
                    send_paths(machine, missing_paths(machine, seeded))
            with machine.nested("shutting the guest down for the cold boot"):
                try:
                    machine._tart("exec", base.name, "/bin/sh", "-c", "sync; /sbin/shutdown -h now", timeout=60)
                except subprocess.TimeoutExpired:
                    pass
                machine.process.wait(timeout=600)
            machine._run("--suspendable")
            machine.start()
            expect_no_login(machine)
            verify_nix(machine, config["nixVersion"])
            readings = guest_readings(machine)
            system_free = int(machine.succeed("diskutil info -plist / | plutil -extract APFSContainerFree raw -"))
            manifest = {
                **base.expected,
                "source": config["base"]["source"],
                "agentRevision": config["base"]["agentRevision"],
                "seed": toplevels,
                "seedPaths": len(seeded),
                "publicKey": public,
                "keyFingerprint": hashlib.sha256(public.encode()).hexdigest(),
                "mac": base.mac(),
                "nixContainerBytes": store_bytes,
                "systemContainerFreeBytes": system_free,
                "guest": readings,
                "bakedAt": finished_at(),
            }
            subprocess.run([tart, "suspend", base.name], check=True)
            machine.process.wait(timeout=300)
    except BaseException:
        subprocess.run([tart, "stop", base.name], capture_output=True)
        subprocess.run([tart, "delete", base.name], capture_output=True)
        for path in (base.secret_key, base.public_key):
            path.unlink(missing_ok=True)
        base.dir.rmdir()
        raise
    base.manifest.write_text(json.dumps(manifest, indent=2) + "\n")
    base.manifest.chmod(0o644)
    print(f"{base.name} baked and suspended; manifest: {base.manifest}")
    return 0


def parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(prog="darwin-vm-test", description=__doc__.splitlines()[0])
    commands = p.add_subparsers(dest="command", required=True)
    p_run = commands.add_parser("run", help="run one clone test, or one of its mutants")
    p_run.add_argument("name")
    p_run.add_argument("--mutant", help="run this mutant instead; it never leaves a passing record")
    p_run.add_argument("--keep", action="store_true", help="keep the clone of a run that did not pass")
    p_run.add_argument("--flake", default=".", help="the flake holding the test (default: the working directory)")
    p_run.set_defaults(act=run)
    p_bake = commands.add_parser("bake", help="create the suspended base VM that the test runs clone")
    p_bake.add_argument("--flake", default=".", help="the flake whose tests seed the store (default: the working directory)")
    p_bake.add_argument("--disk-size", type=int, default=100, help="the base's disk in GB (default: 100)")
    p_bake.set_defaults(act=bake)
    return p


def main() -> None:
    config = json.loads(pathlib.Path(os.environ["DARWIN_VM_TEST_CONFIG"]).read_text())
    args = parser().parse_args()
    try:
        sys.exit(args.act(config, args))
    except Refusal as e:
        print(f"darwin-vm-test: {e}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
