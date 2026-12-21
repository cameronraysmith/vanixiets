"""fleet-deploy-request: the deployer's forced command.

sshd runs `fleet-deploy-request <requester>` for every connection to the
deployer account made with a requester's session key, and
`fleet-deploy-request --steering <requester>` for one made with the person's
own steering key, with the requested command in SSH_ORIGINAL_COMMAND:

    deploy <machine> [<commit>] [--hold <hours>] [--session <id>]
    release <machine> [--session <id>]

A deploy first appends a hold line to the target's deploy record through
deploy-record-append (24 h, or --hold 1-72 h), then waits until comin on the
target reports no evaluation, build or deployment in progress (a target
without comin is idle), then activates.
A deploy that ends before it activates releases its own hold. A release
appends a release line naming the newest active hold on the target, under
the host's deploy lock; it is allowed to the session that set that hold
(same requester and same --session) and to the steering key of a requester
who reaches the target. A steering key releases only; it never deploys.
The session name `hand` is reserved: a person's clan-update-ask writes it on
the hold of a deploy from their own workstation, no request may name it, a
deploy is refused while such a hold is the newest active one, and of the
requests only a steering key releases it.
Nothing else ends a hold but its `until`.

Every request ends in exactly one exit status, recorded in requests.jsonl and
posted to the fleet-deploy topic by fleet-deploy-notify on the deployer host:

    0 deployed or released   3 refused   4 busy   5 unreachable
    6 failed     7 unhealthy 8 rolled-back 9 unconfirmed

rolled-back is reported only after the target is read running the closure it
ran before the deploy; a target the deployer cannot confirm that is not read
back on it is unconfirmed.

The configuration (FLEET_DEPLOY_CONFIG, JSON) is rendered from
flake.lib.fleetDeployer.requestConfig. Five steps can be replaced by commands
named in it, which the VM test and the fixture check use in place of the
forge's flake, the binary cache, clan and the targets: resolveCommand,
cacheCheckCommand, varsCheckCommand and deployCommand each receive the same
flake reference the real step uses; sshCommand receives the target and the
command it would run there. A deployCommand replaces the whole deploy step,
the machine-key comparison included.

The deploy step is what `clan machines update` runs on the target without
its secrets upload (clan_lib/machines/update.py at clan-core 0bf280e5), so
the deployer reads no secret and holds no age identity for it, and the
target's /var/lib/sops-nix stays as it is. Before activating, it compares the
public keys of the target's /var/lib/sops-nix/key.txt with
sops/machines/<machine>/key.json at the commit and refuses when none matches.
A NixOS target substitutes the system CI built and activates it as clan's
_nixos_activate does; a darwin target receives the commit's source by
`nix copy` and runs `darwin-rebuild switch` on it, as clan's
upload_sources and _update_darwin do.
"""

from __future__ import annotations

import fcntl
import json
import os
import re
import shlex
import subprocess
import sys
import tempfile
import time
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path

STATUS = {
    "deployed": 0,
    "released": 0,
    "refused": 3,
    "busy": 4,
    "unreachable": 5,
    "failed": 6,
    "unhealthy": 7,
    "rolled-back": 8,
    "unconfirmed": 9,
}

COMMIT = re.compile(r"[0-9a-f]{7,40}")
SESSION = re.compile(r"[A-Za-z0-9._-]{1,64}")
NAME = re.compile(r"[a-z][a-z0-9-]{0,62}")
HOURS = re.compile(r"[0-9]{1,3}")
HOLD_HOURS = 24
HOLD_MAX_HOURS = 72
# The session of a hold a person's clan-update-ask writes.
HAND = "hand"

USAGE = ("the commands are: deploy <machine> [<commit>] [--hold <hours>] [--session <id>] "
         "and release <machine> [--session <id>]")

# Absolute paths in the system profile, which carries the helper on every
# target.
RECORD = "/var/log/deploy-record.jsonl"
APPEND = "/run/current-system/sw/bin/deploy-record-append"
# comin-idle-wait's status when comin was still busy after the wait.
COMIN_BUSY = 4


class Outcome(Exception):
    def __init__(self, outcome: str, reason: str):
        super().__init__(reason)
        self.outcome = outcome
        self.reason = reason


class Activated(Outcome):
    """An outcome after the target already runs the deployed closure, whose
    hold therefore stays."""


def parse(command: str, requester: str, config: dict, record: dict | None = None,
          steering: bool = False) -> dict:
    """Parse and authorize one request; raise Outcome('refused') otherwise.

    Each of verb, session, hours, target, machine and commit is written to
    record once it is known (machine and commit once valid), so a refusal
    still records the fields established before it. ssh joins the client's
    arguments with spaces, so every word between the verb and the commit or
    the first option is the target as received, and a refusal names it whole,
    quoted as JSON. A command is printable ASCII, so this quoting is the same
    as jq's tojson, which fleet-deploy-notify's notice.jq uses.
    """
    record = {} if record is None else record
    words = command.split(" ") if command else []
    printable = command.isascii() and command.isprintable()
    if any(w == "" for w in words) or len(command) > 200 or not printable:
        raise Outcome("refused", "malformed command")
    if not words or words[0] not in ("deploy", "release"):
        raise Outcome("refused", USAGE)
    verb = record["verb"] = words[0]
    rest = words[1:]
    first = next((i for i, w in enumerate(rest) if w in ("--session", "--hold")), len(rest))
    options, rest = rest[first:], rest[:first]
    hours = HOLD_HOURS if verb == "deploy" else None
    seen = set()
    while options:
        flag, value = options[0], options[1] if len(options) > 1 else None
        if flag in seen:
            raise Outcome("refused", f"{flag} is given twice")
        seen.add(flag)
        if flag == "--session":
            if value is None or not SESSION.fullmatch(value):
                raise Outcome("refused", "--session takes one id of at most 64 [A-Za-z0-9._-]")
            if value == HAND:
                raise Outcome("refused", f"the session {HAND} is reserved for a person's own deploys")
            record["session"] = value
        elif flag == "--hold":
            if verb != "deploy":
                raise Outcome("refused", "--hold is an option of deploy")
            if value is None or not HOURS.fullmatch(value) or not 1 <= int(value) <= HOLD_MAX_HOURS:
                raise Outcome("refused", f"--hold takes a whole number of hours from 1 to {HOLD_MAX_HOURS}")
            hours = int(value)
        else:
            raise Outcome("refused", f"after the machine only --hold <hours> and --session <id> may follow; {USAGE}")
        options = options[2:]
    record["hours"] = hours
    if not rest:
        raise Outcome("refused", f"expected: {verb} <machine>")

    def target(name: str) -> bool:
        return bool(NAME.fullmatch(name)) and name in config["targets"]

    if verb == "deploy" and len(rest) == 2 and target(rest[0]):
        machine, commit = rest
    else:
        machine, commit = " ".join(rest), None
    record["target"] = machine
    if not target(machine):
        raise Outcome("refused", f"{json.dumps(machine)} is not a deploy target")
    record["machine"] = machine
    if commit is not None:
        if not COMMIT.fullmatch(commit):
            raise Outcome("refused", "a commit is 7-40 lowercase hexadecimal digits")
        record["commit"] = commit
    if steering and verb != "release":
        raise Outcome("refused", "a steering key only releases holds; deploys come from session keys")
    if machine not in config["requesters"].get(requester, []):
        raise Outcome("refused", f"{requester} may not {verb} {machine}")
    return {"verb": verb, "machine": machine, "commit": commit, "session": record.get("session"),
            "hours": hours}


def say(message: str) -> None:
    print(f"fleet-deploy: {message}", flush=True)


def run(argv: list[str], **kwargs) -> subprocess.CompletedProcess:
    return subprocess.run(argv, **kwargs)


def output(argv: list[str], **kwargs) -> str:
    return subprocess.run(argv, check=True, capture_output=True, text=True, **kwargs).stdout.strip()


class Deployer:
    def __init__(self, config: dict, requester: str, steering: bool = False):
        self.config = config
        self.requester = requester
        self.steering = steering
        self.state = Path(config["stateDir"])
        self.run_dir = Path(config["runDir"])
        self.ssh_key = self.state / "keys" / "id_rsa"
        self.mirror = self.state / "mirror.git"
        self.id = uuid.uuid4().hex[:12]

    # -- records ---------------------------------------------------------
    def record(self, entry: dict) -> None:
        path = self.state / "requests.jsonl"
        fd = os.open(path, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)
        with os.fdopen(fd, "a") as f:
            fcntl.flock(f, fcntl.LOCK_EX)
            f.write(json.dumps(entry, sort_keys=True) + "\n")

    def append(self, machine: str, target: str, line: dict) -> None:
        """Append one line to the target's deploy record through its helper, as root."""
        argument = shlex.quote(json.dumps(line, separators=(",", ":")))
        if self.ssh(target, self.root(machine, f"{APPEND} {argument}")).returncode != 0:
            raise Outcome("failed", f"could not append a {line['kind']} line to the deploy record of {target}")

    def hold(self, machine: str, target: str, request: dict, commit: str, closure: str) -> None:
        until = datetime.now(timezone.utc) + timedelta(hours=request["hours"])
        line = {"host": machine, "kind": "hold", "hold": self.id, "by": self.requester}
        if request["session"] is not None:
            line["session"] = request["session"]
        line["commit"] = commit
        line["closure"] = closure
        line["until"] = until.strftime("%Y-%m-%dT%H:%M:%S.") + f"{until.microsecond // 1000:03d}Z"
        self.append(machine, target, line)
        say(f"hold {self.id} on {machine} until {line['until']}")

    def release_own(self, machine: str, target: str, outcome: Outcome) -> Outcome:
        """Release this request's hold before it ends without an activation,
        so the host is held only by deploys that ran."""
        try:
            self.append(machine, target, {"host": machine, "kind": "release", "release": self.id,
                                          "by": self.requester})
            note = f"hold {self.id} is released"
        except Outcome:
            note = f"hold {self.id} could not be released and stays until it expires"
        return Outcome(outcome.outcome, f"{outcome.reason}; {note}")

    def active_hold(self, target: str) -> dict | None:
        """The newest hold line on the target, when its until lies ahead and
        no release names it: the hold fleet-converge-gate reads."""
        found = self.ssh(target, f"grep -E '\"kind\":\"(hold|release)\"' {RECORD}", capture_output=True, text=True)
        if found.returncode not in (0, 1):
            raise Outcome("failed", f"could not read the deploy record of {target}")
        lines = []
        for text in found.stdout.splitlines():
            try:
                line = json.loads(text)
            except ValueError:
                continue
            if isinstance(line, dict):
                lines.append(line)
        holds = [line for line in lines if line.get("kind") == "hold"]
        if not holds:
            return None
        newest = holds[-1]
        if any(line.get("kind") == "release" and line.get("release") == newest.get("hold") for line in lines):
            return None
        try:
            until = datetime.fromisoformat(newest["until"])
            if until <= datetime.now(timezone.utc):
                return None
        except (KeyError, TypeError, ValueError):
            return None
        return newest

    def await_comin(self, machine: str, target: str) -> None:
        """Wait through comin-idle-wait, the read clan-update-ask shares, until
        comin on the target has nothing in progress, at most cominWait."""
        argv = ["comin-idle-wait"]
        if self.config["targets"][machine]["deployUser"] != "root":
            argv.append("--sudo")
        argv += [machine, str(self.config["cominWait"]), str(self.config["probeTimeout"]), *self.ssh_argv(target)]
        with subprocess.Popen(argv, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) as wait:
            for line in wait.stderr:
                say(line.rstrip("\n"))
            reason = wait.stdout.read().strip()
        if wait.returncode == COMIN_BUSY:
            raise Outcome("busy", reason)
        if wait.returncode != 0:
            raise Outcome("failed", f"comin-idle-wait exited {wait.returncode}")

    def release(self, request: dict, entry: dict) -> tuple[str, str]:
        machine = request["machine"]
        target = self.config["targets"][machine]["targetHost"]
        if not self.reachable(target):
            raise Outcome("unreachable", f"{target} did not answer within {self.config['probeTimeout']} s")
        # The host lock keeps a release from ending the hold of a deploy that
        # is still waiting for comin or activating.
        host_lock = self.lock(self.run_dir / "lock" / machine, self.config["lockWait"])
        if host_lock is None:
            raise Outcome("busy", f"a deploy of {machine} held the lock for {self.config['lockWait']} s")
        with host_lock:
            hold = self.active_hold(target)
            if hold is None:
                raise Outcome("refused", f"{machine} has no active hold")
            entry["hold"] = hold.get("hold")
            holder = f"{hold.get('by')} (session {hold.get('session') or 'none'})"
            if not self.steering and hold.get("session") == HAND:
                raise Outcome("refused", f"hold {hold.get('hold')} on {machine} is a hand hold, set by "
                                         f"{hold.get('by')}'s own deploy; only a steering key releases it, "
                                         "or it expires")
            if not self.steering and (hold.get("by"), hold.get("session")) != (self.requester, request["session"]):
                raise Outcome("refused", f"hold {hold.get('hold')} on {machine} was set by {holder}; only that session "
                                         "or a steering key releases it")
            line = {"host": machine, "kind": "release", "release": hold["hold"], "by": self.requester}
            if self.steering:
                line["steering"] = True
            self.append(machine, target, line)
        return "released", f"hold {hold['hold']} on {machine}, set by {holder}, is released"

    # -- ssh to a target ---------------------------------------------------
    def ssh_argv(self, target: str) -> list[str]:
        """The command that runs one shell command, its last argument, on the target."""
        custom = self.config.get("sshCommand")
        return [custom, target] if custom else [
            "ssh",
            "-i", str(self.ssh_key),
            "-o", "IdentitiesOnly=yes",
            "-o", "BatchMode=yes",
            "-o", f"ConnectTimeout={self.config['probeTimeout']}",
            "-o", "ForwardAgent=no",
            target,
        ]

    def ssh(self, target: str, command: str, timeout: int | None = None, **kwargs):
        return run([*self.ssh_argv(target), command], timeout=timeout, **kwargs)

    def reachable(self, target: str) -> bool:
        try:
            return self.ssh(target, "true", timeout=self.config["probeTimeout"] + 5,
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
        except subprocess.TimeoutExpired:
            return False

    def root(self, machine: str, command: str) -> str:
        return command if self.config["targets"][machine]["deployUser"] == "root" else f"sudo {command}"

    # -- the commit gate ---------------------------------------------------
    def fetch(self) -> str:
        if not (self.mirror / "HEAD").exists():
            run(["git", "init", "--quiet", "--bare", str(self.mirror)], check=True)
        run(["git", "-C", str(self.mirror), "fetch", "--quiet", "--no-tags", self.config["forge"],
             "+refs/heads/main:refs/heads/main"], check=True)
        return output(["git", "-C", str(self.mirror), "rev-parse", "refs/heads/main"])

    def gate(self, commit: str | None) -> str:
        head = self.fetch()
        if commit is None:
            return head
        try:
            full = output(["git", "-C", str(self.mirror), "rev-parse", "--verify", "--quiet",
                           f"{commit}^{{commit}}"])
        except subprocess.CalledProcessError:
            raise Outcome("refused", f"{commit} is not a commit of main")
        if run(["git", "-C", str(self.mirror), "merge-base", "--is-ancestor", full, head]).returncode != 0:
            raise Outcome("refused", f"{commit} is not merged into main")
        return full

    # -- locks -------------------------------------------------------------
    def lock(self, path: Path, wait: int):
        path.parent.mkdir(parents=True, exist_ok=True)
        f = open(path, "a")
        deadline = time.monotonic() + wait
        while True:
            try:
                fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
                return f
            except BlockingIOError:
                if time.monotonic() >= deadline:
                    f.close()
                    return None
                time.sleep(1)

    def slot(self, wait: int):
        deadline = time.monotonic() + wait
        while True:
            for n in range(self.config["slots"]):
                f = self.lock(self.run_dir / "slot" / str(n), 0)
                if f is not None:
                    return f
            if time.monotonic() >= deadline:
                return None
            time.sleep(1)

    # -- resolution, vars check, deploy ------------------------------------
    def resolve(self, ref: str, machine: str) -> dict:
        custom = self.config.get("resolveCommand")
        if custom:
            return json.loads(output([custom, ref, machine]))
        return resolve_closure(ref, self.config["targets"][machine]["class"], machine)

    def cached(self, closure: str) -> bool:
        custom = self.config.get("cacheCheckCommand")
        argv = [custom, closure] if custom else ["nix", "path-info", "--store", self.config["cacheStore"], closure]
        return run(argv, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0

    def vars_check(self, ref: str) -> None:
        custom = self.config.get("varsCheckCommand")
        for machine in self.config["machines"]:
            argv = [custom, ref, machine] if custom else ["clan", "vars", "check", "--flake", ref, machine]
            if run(argv, env=self.env()).returncode != 0:
                raise Outcome("refused", f"clan vars check failed for {machine}; nothing is generated here")

    def env(self) -> dict:
        # os.environ is already private_environment's. clan vars check reads
        # recipients from the files' cleartext sops metadata and needs no key.
        env = dict(os.environ)
        env["CLAN_NO_COMMIT"] = "1"
        return env

    def on_target(self, machine: str, target: str, command: str, **kwargs) -> subprocess.CompletedProcess:
        return self.ssh(target, self.root(machine, command), **kwargs)

    def expected_keys(self, tree: str, machine: str) -> set[str]:
        path = Path(tree) / "sops" / "machines" / machine / "key.json"
        try:
            keys = {entry["publickey"] for entry in json.loads(path.read_text())}
        except (OSError, ValueError, KeyError, TypeError):
            raise Outcome("refused", f"the commit names no readable machine key for {machine} "
                                     f"(sops/machines/{machine}/key.json)")
        if not keys:
            raise Outcome("refused", f"sops/machines/{machine}/key.json names no key")
        return keys

    def source_path(self, ref: str) -> str:
        """The store path of the commit's source, as clan's _flake_store_path finds it."""
        metadata = json.loads(output(["nix", "flake", "metadata", "--json", ref]))
        if "path" in metadata:
            return metadata["path"]
        return json.loads(output(["nix", "flake", "prefetch", "--json", ref]))["storePath"]

    def copy_source(self, target: str, source: str) -> bool:
        # clan's upload_sources for darwin: the daemon through a login shell.
        url = f"ssh-ng://{target}?remote-program=bash -lc 'exec nix-daemon --stdio'"
        env = dict(os.environ)
        env["NIX_SSHOPTS"] = shlex.join(self.ssh_argv(target)[1:-1])
        return run(["nix", "copy", "--to", url, "--no-check-sigs", source], env=env).returncode == 0

    def prepare(self, ref: str, tree: str, machine: str, target: str, closure: str) -> str | None:
        """Bring what the activation needs onto the target and refuse a target
        whose machine key is not one the commit names. Returns the source
        path a darwin target activates from."""
        if self.config.get("deployCommand"):
            return None
        expected = self.expected_keys(tree, machine)
        source = None
        if self.config["targets"][machine]["class"] == "nixos":
            if self.on_target(machine, target, f"nix-store --realise {closure}",
                              stdout=subprocess.DEVNULL).returncode != 0:
                raise Outcome("failed", f"{target} could not substitute {closure}")
            # The deployer's own age, the fleet's x86_64-linux build, which CI
            # built as part of the deployer host's system.
            age = self.config["agePackage"]
            if self.on_target(machine, target, f"nix-store --realise {age}",
                              stdout=subprocess.DEVNULL).returncode != 0:
                raise Outcome("failed", f"{target} could not substitute {age}")
        else:
            source = self.source_path(ref)
            if not self.copy_source(target, source):
                raise Outcome("failed", f"could not copy the commit's source to {target}")
            # The commit's own age for this Mac, built or substituted there.
            attribute = shlex.quote(f'{source}#darwinConfigurations."{machine}".pkgs.age')
            built = self.on_target(
                machine, target,
                f"/run/current-system/sw/bin/nix build --no-link --print-out-paths --option accept-flake-config true {attribute}",
                capture_output=True, text=True)
            paths = built.stdout.split()
            if built.returncode != 0 or not paths:
                raise Outcome("failed", f"{target} could not build age from the commit")
            age = paths[-1]
        held = self.on_target(machine, target, f"{age}/bin/age-keygen -y /var/lib/sops-nix/key.txt",
                              capture_output=True, text=True)
        if held.returncode == 255:
            raise Outcome("failed", f"could not read the machine key of {target}")
        holds = set(held.stdout.split()) if held.returncode == 0 else set()
        if not holds & expected:
            def short(keys):
                return ", ".join(sorted(k[:16] + "…" for k in keys))
            raise Outcome("refused", f"{target} holds {short(holds) or 'no readable key'} in /var/lib/sops-nix/key.txt, "
                                     f"not a key sops/machines/{machine}/key.json names ({short(expected)}); "
                                     "its secrets could not be installed, so it is not activated; "
                                     "install its machine key with a root key first")
        return source

    def deploy(self, ref: str, machine: str, target: str, closure: str, source: str | None) -> bool:
        custom = self.config.get("deployCommand")
        if custom:
            return run([custom, ref, machine, target, closure], env=self.env()).returncode == 0
        if self.config["targets"][machine]["class"] == "nixos":
            return self.activate_nixos(machine, target, closure)
        # clan's _update_darwin with the target as its own build host, as root.
        command = ("/run/current-system/sw/bin/darwin-rebuild switch --show-trace --option keep-going true "
                   "--option accept-flake-config true -L --flake " + shlex.quote(f"{source}#{machine}"))
        return self.on_target(machine, target, command).returncode == 0

    def activate_nixos(self, machine: str, target: str, closure: str) -> bool:
        """clan's _nixos_activate: set the system profile, register the boot
        entry, then switch. The switch runs in a unit of its own, polled, so
        a switch that cuts this connection or restarts sshd keeps running."""
        if self.on_target(machine, target, f"test -e {closure}/nixos-version").returncode != 0:
            say(f"{closure} is not a NixOS system (no nixos-version)")
            return False
        if self.on_target(machine, target, f"nix-env -p /nix/var/nix/profiles/system --set {closure}").returncode != 0:
            return False

        def unit(action: str, wait: bool) -> str:
            options = "--pipe --wait --collect" if wait else "-p RemainAfterExit=yes"
            return (f"systemd-run {options} --quiet --no-ask-password --service-type=exec "
                    f"--unit=fleet-deploy-{action}-{self.id} -E LOCALE_ARCHIVE -E NIXOS_INSTALL_BOOTLOADER=0 "
                    f"-- {closure}/bin/switch-to-configuration {action}")

        if self.on_target(machine, target, unit("boot", True)).returncode != 0:
            say("switch-to-configuration boot failed")
            return False
        name = f"fleet-deploy-switch-{self.id}"
        if self.on_target(machine, target, unit("switch", False)).returncode != 0:
            return False
        timeout = self.config["probeTimeout"]
        deadline = time.monotonic() + self.config["activationWait"]
        silent_since = None
        while True:
            asked = time.monotonic()
            try:
                shown = self.on_target(machine, target, f"systemctl show -p ActiveState -p SubState {name}",
                                       capture_output=True, text=True, timeout=timeout + 5)
                state = (dict(line.split("=", 1) for line in shown.stdout.splitlines() if "=" in line)
                         if shown.returncode == 0 else None)
            except subprocess.TimeoutExpired:
                state = None
            if state is not None:
                silent_since = None
                if (state.get("ActiveState"), state.get("SubState")) != ("active", "running"):
                    break
            else:
                # A restarting sshd refuses for a moment; a target that stays
                # silent is left to the confirmation and its watcher.
                silent_since = silent_since or asked
                if time.monotonic() - silent_since >= timeout:
                    say(f"{target} stopped answering during the switch")
                    return True
            if time.monotonic() >= deadline:
                say(f"the switch was still running after {self.config['activationWait']} s")
                return False
            time.sleep(1)
        self.on_target(machine, target, f"systemctl stop {name} ; systemctl reset-failed {name}",
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if (state.get("ActiveState"), state.get("SubState")) == ("active", "exited"):
            return True
        # As clan concludes after a failed switch: the target is switched when
        # it runs the closure; failed units are the health check's to report.
        say("switch-to-configuration switch failed")
        return self.running(target) == closure

    def arm(self, machine: str, target: str) -> None:
        c = self.config
        watch = "/run/current-system/sw/bin/fleet-deploy-watch"
        args = f"{self.id} {c['activationWait']} {c['confirmWindow']}"
        if c["targets"][machine]["class"] == "nixos":
            command = (f"systemctl stop 'fleet-deploy-watch-*' ; "
                       f"systemd-run --quiet --collect --unit fleet-deploy-watch-{self.id} {watch} {args}")
        else:
            # The target's own job, declared in its configuration, bootstrapped
            # into launchd's system domain as root. A Mac still on a
            # system without that job is deployed once by hand first; its old
            # watcher does not know --arm.
            if self.ssh(target, "test -r /etc/fleet-deploy-watch/job.plist").returncode != 0:
                raise Outcome("failed", f"{target} declares no rollback watcher job (/etc/fleet-deploy-watch); "
                                        "deploy it once by hand")
            command = f"sudo {watch} --arm {args}"
        if self.ssh(target, command).returncode != 0:
            raise Outcome("failed", "could not arm the rollback watcher on the target")

    def disarm(self, machine: str, target: str) -> None:
        command = (f"systemctl stop fleet-deploy-watch-{self.id}"
                   if self.config["targets"][machine]["class"] == "nixos"
                   else "/run/current-system/sw/bin/fleet-deploy-watch --disarm")
        self.ssh(target, self.root(machine, command), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def confirm(self, machine: str, target: str) -> bool:
        cls = self.config["targets"][machine]["class"]
        directory = "/run/fleet-deploy" if cls == "nixos" else "/var/run/fleet-deploy"
        command = self.root(machine, f"touch {directory}/{self.id}.confirmed")
        return self.ssh(target, command).returncode == 0

    def running(self, target: str) -> str | None:
        """The target's /run/current-system, or None when it cannot be read."""
        try:
            current = self.ssh(target, "readlink -f /run/current-system", capture_output=True, text=True,
                               timeout=self.config["probeTimeout"] + 5)
        except subprocess.TimeoutExpired:
            return None
        if current.returncode != 0:
            return None
        return current.stdout.strip() or None

    def await_rollback(self, target: str, previous: str, closure: str) -> Outcome:
        """Read the target until it runs `previous` again or the watcher's
        window and rollbackGrace have passed; only the first is rolled-back."""
        c = self.config
        deadline = time.monotonic() + c["confirmWindow"] + c["rollbackGrace"]
        while True:
            running = self.running(target)
            if previous != closure and running == previous:
                return Outcome("rolled-back", f"{target} was not confirmed and returned to {previous}")
            if time.monotonic() >= deadline:
                break
            time.sleep(5)
        if running == closure:
            state = f"still runs the deployed {closure}"
        elif running is None:
            state = "could not be read"
        else:
            state = f"runs {running}"
        return Outcome("unconfirmed", f"{target} was not confirmed and {state}, not the previous {previous}")

    def health(self, machine: str, target: str, closure: str) -> list[str]:
        problems = []
        cls = self.config["targets"][machine]["class"]
        # The running system first: an activation can write its deploy record
        # and exit 0 without relinking /run/current-system (F72), so the record
        # alone does not show that the host runs what was deployed.
        running = self.running(target)
        if running != closure:
            problems.append(f"the running system is {running or '(unreadable)'}, not the deployed {closure}")
        # The newest line carrying a closure: hold, release and other lines
        # without one may follow the activation's.
        last = self.ssh(target, "grep '\"closure\"' /var/log/deploy-record.jsonl | tail -n 1",
                        capture_output=True, text=True)
        try:
            if json.loads(last.stdout)["closure"] != closure:
                problems.append("the newest deploy record with a closure names another closure")
        except (ValueError, KeyError, TypeError):
            problems.append("no readable deploy record with a closure")
        if cls == "nixos":
            failed = self.ssh(target, "systemctl --failed --no-legend --plain", capture_output=True, text=True)
            units = [line.split()[0] for line in failed.stdout.splitlines() if line.strip()]
            problems += [f"failed unit {u}" for u in units]
        else:
            jobs = self.ssh(target, "sudo launchctl list", capture_output=True, text=True)
            for line in jobs.stdout.splitlines()[1:]:
                parts = line.split()
                if len(parts) == 3 and parts[2].startswith("org.nixos.") and parts[1] not in ("0", "-"):
                    problems.append(f"launchd job {parts[2]} last exited {parts[1]}")
        return problems

    # -- the request ---------------------------------------------------------
    def handle(self, request: dict, entry: dict) -> tuple[str, str]:
        """Run one parsed request; each field is written to entry once resolved."""
        if request["verb"] == "release":
            return self.release(request, entry)
        machine = request["machine"]
        # A Mac is refused before anything is fetched, held or run on it
        # until deploysDarwin is set.
        if self.config["targets"][machine]["class"] == "darwin" and not self.config["deploysDarwin"]:
            raise Outcome("refused", f"{machine} is a Mac; the fleet deployer does not deploy Macs yet. "
                                     f"Deploy it by hand: just host update-ask {machine}")
        commit = self.gate(request["commit"])
        entry["commit"] = commit
        say(f"{machine} at {commit}")
        # A host that is asleep or off the network fails here, before the
        # commit is evaluated, at the address flake.lib.hosts declares.
        declared = self.config["targets"][machine]["targetHost"]
        if not self.reachable(declared):
            raise Outcome("unreachable", f"{declared} did not answer within {self.config['probeTimeout']} s")

        tree = tempfile.mkdtemp(prefix="deploy-", dir=self.state / "trees")
        run(["git", "-C", str(self.mirror), "worktree", "add", "--quiet", "--detach", tree, commit], check=True)
        # One reference for every step, so the resolve, the cache check, clan's
        # vars check, the deploy and the running-system check see one closure.
        ref = flake_ref(tree, commit)
        try:
            # Evaluation and the deploy each hold one of the slots, which bound
            # cinnabar's memory; the target is probed before its lock is taken.
            slot = self.slot(self.config["lockWait"])
            if slot is None:
                raise Outcome("busy", "every deploy slot stayed taken")
            resolved = self.resolve(ref, machine)
            closure, target = resolved["closure"], resolved["targetHost"]
            entry["closure"] = closure
            say(f"closure {closure}, target {target}")
            if self.config["targets"][machine]["class"] == "nixos" and not self.cached(closure):
                raise Outcome("refused", f"{closure} is not in {self.config['cacheStore']}: CI has not built it")
            self.vars_check(ref)
            slot.close()
            # The host can drop off during evaluation, and the commit names
            # the address the deploy uses, so the resolved target is probed again.
            if not self.reachable(target):
                raise Outcome("unreachable", f"{target} did not answer within {self.config['probeTimeout']} s")
            host_lock = self.lock(self.run_dir / "lock" / machine, self.config["lockWait"])
            if host_lock is None:
                raise Outcome("busy", f"another deploy of {machine} held the lock for {self.config['lockWait']} s")
            # A session's own hold would supersede a person's hand hold, as
            # the gate reads only the newest hold.
            held = self.active_hold(target)
            if held is not None and held.get("session") == HAND:
                raise Outcome("refused", f"{machine} is held by {held.get('by')}'s own deploy until {held.get('until')}; "
                                         "a steering key releases it, or it expires")
            # The hold comes first, so comin's gate accepts nothing new while
            # the deployer waits for what comin already started.
            self.hold(machine, target, request, commit, closure)
            entry["hold"] = self.id
            try:
                self.await_comin(machine, target)
                slot = self.slot(self.config["lockWait"])
                if slot is None:
                    raise Outcome("busy", "every deploy slot stayed taken")
                previous = self.running(target)
                if previous is None:
                    raise Outcome("failed", f"could not read the running system of {target}")
                entry["previous"] = previous
                source = self.prepare(ref, tree, machine, target, closure)
                self.arm(machine, target)
                if not self.deploy(ref, machine, target, closure, source):
                    self.disarm(machine, target)
                    # A switch can fail after the activation relinked the
                    # system, and a release after an activation would let
                    # comin revert it.
                    running = self.running(target)
                    if running == closure:
                        raise Activated("failed", f"the deploy command failed, but {target} runs {closure}; "
                                                  f"hold {self.id} stays; health not checked")
                    if running is None:
                        raise Activated("failed", f"the deploy command failed, and the running system of {target} "
                                                  f"could not be read; hold {self.id} stays; health not checked")
                    raise Outcome("failed", "the deploy command failed")
            except Activated:
                raise
            except Outcome as o:
                raise self.release_own(machine, target, o)
            except Exception as e:  # noqa: BLE001 - the hold is released whatever ended the request
                raise self.release_own(machine, target, Outcome("failed", f"{type(e).__name__}: {e}"))
            slot.close()
            say(f"activated; settling {self.config['settle']} s")
            time.sleep(self.config["settle"])
            if not (self.reachable(target) and self.confirm(machine, target)):
                say("the target is not confirmed; reading whether its watcher returns it")
                raise self.await_rollback(target, previous, closure)
            problems = self.health(machine, target, closure)
            if problems:
                raise Outcome("unhealthy", "; ".join(problems))
            return "deployed", f"{machine} runs {closure}"
        finally:
            run(["git", "-C", str(self.mirror), "worktree", "remove", "--force", tree],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def main(self, command: str) -> int:
        (self.state / "trees").mkdir(parents=True, exist_ok=True)
        entry = {
            "ts": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
            "id": self.id,
            "requester": self.requester,
            "steering": self.steering,
            "command": command[:200],
            "verb": None,
            "session": None,
            "hours": None,
            "machine": None,
            "target": None,
            "commit": None,
            "hold": None,
            "closure": None,
            "previous": None,
        }
        try:
            request = parse(command, self.requester, self.config, entry, self.steering)
            outcome, reason = self.handle(request, entry)
        except Outcome as o:
            outcome, reason = o.outcome, o.reason
        except Exception as e:  # noqa: BLE001 - every request ends in one recorded status
            outcome, reason = "failed", f"{type(e).__name__}: {e}"
        entry.update(outcome=outcome, reason=reason, finished=time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()))
        self.record(entry)
        say(f"{outcome}: {reason}")
        return STATUS[outcome]


def private_environment(state: Path) -> None:
    """Replace the inherited environment with the account's own.

    sshd, runuser or su can hand this account another user's runtime
    directory, no HOME or an unwritable TMPDIR, and clan and nix write their
    caches there (clan's under XDG_RUNTIME_DIR). Every subprocess inherits
    os.environ, so it is rebuilt once, before any of them runs: only PATH and
    FLEET_DEPLOY_CONFIG (both set by the wrapper) survive, and HOME,
    XDG_RUNTIME_DIR, XDG_CACHE_HOME and TMPDIR point into the state
    directory, the two directories created 0700.
    """
    keep = {k: os.environ[k] for k in ("PATH", "FLEET_DEPLOY_CONFIG") if k in os.environ}
    runtime, tmp = state / "runtime", state / "tmp"
    for directory in (runtime, tmp):
        directory.mkdir(mode=0o700, exist_ok=True)
        directory.chmod(0o700)
    os.environ.clear()
    os.environ.update(keep)
    os.environ.update(
        HOME=str(state),
        XDG_RUNTIME_DIR=str(runtime),
        XDG_CACHE_HOME=str(state / ".cache"),
        TMPDIR=str(tmp),
    )


def flake_ref(tree: str, commit: str) -> str:
    """The flake reference of a deploy: the worktree's git tree at the commit.

    A git reference takes only tracked files, so it yields the source, and the
    closures, that nixbot builds and the deployer deploys. A path: reference
    would also copy the worktree's .git file, giving every NixOS closure a
    hash that CI never built. clan vars check reads the vars tree from
    the worktree it names (clan_lib/flake/flake.py takes the path from the
    reference's file:// URL).
    """
    return f"git+file://{tree}?rev={commit}"


def resolve_closure(ref: str, cls: str, machine: str) -> dict:
    """Evaluate a machine's toplevel and declared deploy target at ref."""
    if cls == "nixos":
        closure = output(["nix", "eval", "--raw",
                          f"{ref}#nixosConfigurations.{machine}.config.system.build.toplevel.outPath"])
        target = output(["nix", "eval", "--raw", f"{ref}#clan.inventory.machines.{machine}.deploy.targetHost"])
    else:
        closure = output(["nix", "eval", "--raw", f"{ref}#darwinConfigurations.{machine}.system.outPath"])
        target = output(["nix", "eval", "--raw",
                         f"{ref}#darwinConfigurations.{machine}.config.clan.core.networking.targetHost"])
    return {"closure": closure, "targetHost": target}


def main() -> int:
    if len(sys.argv) == 5 and sys.argv[1] == "--resolve":
        # The fixture check: resolve <class> <machine> in the worktree <tree> at its HEAD.
        tree, cls, machine = sys.argv[2:]
        commit = output(["git", "-C", tree, "rev-parse", "HEAD"])
        print(json.dumps(resolve_closure(flake_ref(tree, commit), cls, machine)))
        return 0
    config = json.loads(Path(os.environ["FLEET_DEPLOY_CONFIG"]).read_text())
    command = os.environ.get("SSH_ORIGINAL_COMMAND", "")
    args = sys.argv[1:]
    parsing = args[:1] == ["--parse"]
    if parsing:
        args = args[1:]
    steering = args[:1] == ["--steering"]
    if steering:
        args = args[1:]
    if len(args) != 1 or not NAME.fullmatch(args[0]):
        print("usage: fleet-deploy-request [--parse] [--steering] <requester>", file=sys.stderr)
        return STATUS["refused"]
    requester = args[0]
    if parsing:
        # The fixture check: parse SSH_ORIGINAL_COMMAND for one requester.
        try:
            print(json.dumps(parse(command, requester, config, steering=steering)))
            return 0
        except Outcome as o:
            print(o.reason)
            return STATUS[o.outcome]
    private_environment(Path(config["stateDir"]))
    return Deployer(config, requester, steering).main(command)


if __name__ == "__main__":
    sys.exit(main())
