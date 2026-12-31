"""fleet-deploy-request: the deployer's forced command.

sshd runs `fleet-deploy-request <requester>` for every connection to the
deployer account made with a requester's session key, and
`fleet-deploy-request --steering <requester>` for one made with the person's
own steering key, with the requested command in SSH_ORIGINAL_COMMAND:

    deploy <machine> [<commit>] [--hold <hours>] [--session <id>]
    release <machine> [--session <id>]

A deploy first appends a hold line to the target's deploy record through
deploy-record-append (24 h, or --hold 1-72 h) and reads the record after it.
When an older hold is unfinished, neither released nor expired and with no
activation of its closure after it, the deploy ends busy; a hand deploy's hold
is unfinished for as long as it is active. Otherwise it waits
until no rollback watcher runs on the target and comin there reports no
evaluation, build or deployment in progress (a target without comin is
idle), then activates.
A deploy that ends before it activates releases its own hold. It arms its
watcher and activates only while its hold is active, so one whose hold a
person released stops.

A release appends one release line for each active hold on the target its
caller may release, under the host's deploy lock. For a session these are the
holds it set (same requester and same --session). For the steering key of a
requester who reaches the target it is all but the hold of a hand deploy that
has not finished. A steering key releases only; it never
deploys. A hold is active until it is released or expires, whatever holds
follow it.
The session name `hand` is reserved: a person's clan-update-ask writes it on
the hold of a deploy from their own workstation, which that program releases
when it ends, and no request may name it.

Every request ends in exactly one exit status, recorded in requests.jsonl and
posted to the fleet-deploy topic by fleet-deploy-notify on the deployer host:

    0 deployed or released   3 refused   4 busy   5 unreachable
    6 failed     7 unhealthy 8 rolled-back 9 unconfirmed

rolled-back is reported only after the target is read running the closure it
ran before the deploy; a target the deployer cannot confirm that is not read
back on it is unconfirmed.

On NixOS the activation is `switch-to-configuration test`, which leaves the
system the target starts from alone. The deployed system becomes that one
last, after the watcher accepted the confirmation and the health check
passed, and only while no later deploy's hold follows the request's. A
deploy that ends without that step says so, and a restart undoes it; when
the step fails or gives way to a later deploy the request ends failed, with
the deployed system running.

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
A NixOS target substitutes the system CI built and activates it in a unit of
its own, as clan's _nixos_activate does; a darwin target receives the
commit's source by `nix copy` and runs `darwin-rebuild switch` on it, as
clan's upload_sources and _update_darwin do, which also makes it the system
the Mac starts from.
"""

from __future__ import annotations

import fcntl
import json
import os
import posixpath
import re
import shlex
import subprocess
import sys
import tempfile
import time
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path

from deploy_branch import DEPLOY, Refusal, released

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
# The id every deploy program gives a hold; deploy-record-append takes no other.
HOLD_ID = re.compile(r"[0-9a-f]{12}")
HOURS = re.compile(r"[0-9]{1,3}")
HOLD_HOURS = 24
HOLD_MAX_HOURS = 72
# The session of a hold a person's clan-update-ask writes.
HAND = "hand"

USAGE = ("the commands are: deploy <machine> [<commit>] [--hold <hours>] [--session <id>] "
         "and release <machine> [--session <id>]")

# The system a target runs and, on NixOS, the one it starts from.
SYSTEM = "/run/current-system"
PROFILE = "/nix/var/nix/profiles/system"
# Absolute paths in the system profile, which carries the helper on every
# target.
RECORD = "/var/log/deploy-record.jsonl"
APPEND = f"{SYSTEM}/sw/bin/deploy-record-append"
WATCHER = "fleet-deploy-watch"
# The rollback watcher units that ended failed, one per line, name first.
FAILED_WATCHERS = f"systemctl list-units --plain --no-legend --state=failed '{WATCHER}-*'"
# comin-idle-wait's status when the target was still busy after the wait.
COMIN_BUSY = 4

# Why a command on the target did nothing, or how far it came, as its exit
# status: apart from ssh's 255 and what a shell or systemd-run gives.
UNLOCKED = 110
NO_SYSTEM = 111
NO_WATCHER = 112
HOLD_ENDED = 113
OTHER_SYSTEM = 114
LATER_HOLD = 115
NO_PROFILE = 116
NO_BOOT_ENTRY = 117
SWITCHING = 118
NOT_ENDED = 119

# switch-to-configuration holds this for its whole run, whatever its action,
# and one started meanwhile dies at once. The activation line is written while
# it is held, so a hold can read as finished before its switch ended. A shell
# command that ends the script while another activation runs; no file, no
# activation since the start. Trying the lock takes it for a moment, in which
# an activation that starts would die, so it comes last and drops it at once.
SWITCH_LOCK = "/run/nixos/switch-to-configuration.lock"
NO_SWITCH = f"[ ! -e {SWITCH_LOCK} ] || flock -s -n -E {SWITCHING} {SWITCH_LOCK} true || exit $?"


class Outcome(Exception):
    def __init__(self, outcome: str, reason: str):
        super().__init__(reason)
        self.outcome = outcome
        self.reason = reason


class KeepsHold(Outcome):
    """An outcome that releases no hold: the target runs the deployed closure
    or may, or the hold has already ended."""


def active_holds(lines: list[dict]) -> list[int]:
    """Where the holds stand that are neither released nor expired, oldest
    first."""
    now = datetime.now(timezone.utc)

    def ahead(line: dict) -> bool:
        try:
            return datetime.fromisoformat(line["until"]) > now
        except (KeyError, TypeError, ValueError):
            return False

    released = {line.get("release") for line in lines if line.get("kind") == "release"}
    return [i for i, line in enumerate(lines)
            if line.get("kind") == "hold" and line.get("hold") not in released and ahead(line)]


def activated(line: dict) -> str | None:
    """The closure an activation line names. A line without `kind` is one; a
    hold line's closure is only about to be activated."""
    return line.get("closure") if line.get("kind", "activation") == "activation" else None


def finished(lines: list[dict], at: int) -> bool:
    """Whether the closure of the hold at `at` was activated after it."""
    closure = lines[at].get("closure")
    return closure is not None and any(activated(line) == closure for line in lines[at + 1:])


def plain(value: object) -> str:
    """A value of the record as a message may show it: a person reads it beside
    commands to paste as root, so nothing in it may read as one or break the
    line. deploy-record-append takes no other, but root can write the file."""
    return re.sub(r"[^A-Za-z0-9 ._@+:-]", "?", str(value))[:128]


def named(hold: dict) -> str:
    return f"hold {plain(hold.get('hold'))}, set by {plain(hold.get('by'))} (session {plain(hold.get('session') or 'none')})"


def age(hold: dict, now: dict) -> str:
    """How long before the line `now` the hold was written, by the target's
    clock, which stamped both."""
    try:
        minutes = int((datetime.fromisoformat(now["ts"]) - datetime.fromisoformat(hold["ts"])).total_seconds() // 60)
    except (KeyError, TypeError, ValueError):
        return "an unknown time"
    return f"{minutes // 60} h {minutes % 60} min"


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
        self.watcher = f"{WATCHER}-{self.id}"
        # When this request's hold expires, in seconds since the epoch.
        self.until = 0
        # The system whose watcher this request armed, while it is armed.
        self.armed: str | None = None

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
        self.until = int(until.timestamp())
        line = {"host": machine, "kind": "hold", "hold": self.id, "by": self.requester}
        if request["session"] is not None:
            line["session"] = request["session"]
        line["commit"] = commit
        line["closure"] = closure
        line["until"] = until.strftime("%Y-%m-%dT%H:%M:%S.") + f"{until.microsecond // 1000:03d}Z"
        try:
            self.append(machine, target, line)
        except Outcome as o:
            # The line can be there though the answer was lost.
            raise self.release_own(machine, target, o)
        say(f"hold {self.id} on {machine} until {line['until']}")

    def release_own(self, machine: str, target: str, outcome: Outcome) -> Outcome:
        """Release this request's hold before it ends without an activation,
        so the host is held only by deploys that ran."""
        try:
            self.append(machine, target, {"host": machine, "kind": "release", "release": self.id,
                                          "by": self.requester})
            self.until = 0
            note = f"hold {self.id} is released"
        except Outcome:
            note = f"hold {self.id} could not be released and stays until it expires"
        return Outcome(outcome.outcome, f"{outcome.reason}; {note}")

    def read_record(self, target: str) -> list[dict]:
        """The hold, release and activation lines of the target's deploy record."""
        found = self.ssh(target, f"grep -E '\"(hold|release|closure)\":' {RECORD}", capture_output=True, text=True)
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
        return lines

    def give_way(self, machine: str, target: str) -> None:
        """End busy when an older hold is unfinished. Read after this request's
        own hold was appended: appends take the record's lock, so of two
        deploys that start together the later one finds the other's hold.

        A hand deploy's hold counts while it is active, also once its system
        was activated. A restart into that system writes the activation line
        while the program on the workstation still switches, and that program
        releases its hold when it ends."""
        lines = self.read_record(target)
        own = next((i for i, line in enumerate(lines) if line.get("kind") == "hold" and line.get("hold") == self.id), None)
        if own is None:
            raise Outcome("failed", f"the deploy record of {target} does not show hold {self.id}")
        older = [i for i in active_holds(lines) if i < own and (lines[i].get("session") == HAND or not finished(lines, i))]
        if older:
            def ends(i: int) -> str:
                h = lines[i]
                if not HOLD_ID.fullmatch(str(h.get("hold"))):
                    return f"its id does not have the format that the deploy programs write, so no release command is printed; inspect it in {RECORD} on {machine}"
                if h.get("session") != HAND:
                    return "it can be released by that session or with a steering key"
                ask = f"it was set {age(h, lines[own])} ago by a manual deploy and ends with that deploy or when it expires; check with {plain(h.get('by'))} whether it is still running"
                if not finished(lines, i):
                    return ask
                line = {"host": machine, "kind": "release", "release": h["hold"], "by": f"root on {machine}"}
                return (f"{ask}, and only when it is known to have ended, release the hold, with a steering key by `release {machine}`, "
                        f"or as root on {machine} by: {APPEND} {shlex.quote(json.dumps(line, separators=(',', ':')))}")
            holds = " and ".join(f"{named(lines[i])}, until {plain(lines[i]['until'])}; {ends(i)}" for i in older)
            raise Outcome("busy", f"an older deploy of {machine} has not finished: {holds}")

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
            lines = self.read_record(target)
            at = active_holds(lines)
            if not at:
                raise Outcome("refused", f"{machine} has no active hold")
            entry["hold"] = lines[at[-1]]["hold"]
            own = (self.requester, request["session"])
            mine, stay = [], []
            for i in at:
                h = lines[i]
                if h.get("session") == HAND and not finished(lines, i):
                    stay.append(f"{named(h)}, belongs to a manual deploy of {machine} that has not finished; a release request cannot "
                                f"end it, and it expires at {plain(h['until'])}")
                elif self.steering or (h.get("by"), h.get("session")) == own:
                    mine.append(h)
                elif h.get("session") == HAND:
                    stay.append(f"{named(h)}, is active on {machine}; only a steering key can release it before it expires")
                else:
                    stay.append(f"{named(h)}, is active on {machine}; only that session or a steering key can release it")
            if not mine:
                raise Outcome("refused", "; ".join(stay))
            entry["hold"] = ",".join(h["hold"] for h in mine)
            done = []
            for h in mine:
                line = {"host": machine, "kind": "release", "release": h["hold"], "by": self.requester}
                if self.steering:
                    line["steering"] = True
                try:
                    self.append(machine, target, line)
                except Outcome as o:
                    raise Outcome(o.outcome, "; ".join([*done, f"{o.reason} for {named(h)}"]))
                done.append(f"{named(h)}, is released on {machine}")
        return "released", "; ".join(done + stay)

    # -- ssh to a target ---------------------------------------------------
    def ssh_argv(self, target: str) -> list[str]:
        """The command that runs one shell command, its last argument, on the
        target. Most calls have no time limit of their own, since one can take
        long, so ssh asks a silent target for an answer: one that lost its
        power closes no connection, and the call would hold the host's lock
        for as long as the kernel keeps the connection, about two hours."""
        custom = self.config.get("sshCommand")
        return [custom, target] if custom else [
            "ssh",
            "-i", str(self.ssh_key),
            "-o", "IdentitiesOnly=yes",
            "-o", "BatchMode=yes",
            "-o", f"ConnectTimeout={self.config['probeTimeout']}",
            "-o", f"ServerAliveInterval={self.config['probeTimeout']}",
            "-o", "ServerAliveCountMax=6",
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
    def fetch(self) -> tuple[str, str | None]:
        """The heads of the source's main and, while a release is required,
        of its deploy branch: None when it has none."""
        if not (self.mirror / "HEAD").exists():
            run(["git", "init", "--quiet", "--bare", str(self.mirror)], check=True)
        address = self.config["source"]["address"]
        env = {**os.environ, "GIT_TERMINAL_PROMPT": "0", **self.config["source"]["environment"]}
        branches = ["main"]
        # A listing that fails ends the request; only an answer without the
        # branch says that it is missing.
        if self.config["requireRelease"] and output(["git", "ls-remote", "--heads", address, f"refs/heads/{DEPLOY}"], env=env):
            branches.append(DEPLOY)
        run(["git", "-C", str(self.mirror), "fetch", "--quiet", "--no-tags", address,
             *(f"+refs/heads/{b}:refs/heads/{b}" for b in branches)], check=True, env=env)
        heads = [output(["git", "-C", str(self.mirror), "rev-parse", f"refs/heads/{b}"]) for b in branches]
        return heads[0], heads[1] if len(heads) == 2 else None

    def released(self, head: str | None) -> str:
        """The Main: commit of the newest release on deploy signed by a signer
        of the configuration this program runs under. What stands above it
        without being a release is passed by, as the servers do."""
        if head is None:
            raise Outcome("refused", f"there is no release to deploy from: the source has no branch {DEPLOY}")
        # deploy_branch's git commands find their repository by GIT_DIR, which
        # would misdirect every later git and nix command.
        os.environ["GIT_DIR"] = str(self.mirror)
        try:
            newest, _ = released(head, self.config["allowedSigners"])
        except Refusal as refusal:
            raise Outcome("refused", str(refusal))
        finally:
            del os.environ["GIT_DIR"]
        if newest is None:
            raise Outcome("refused", f"{DEPLOY} {head[:12]} holds no release signed by a key this deployer knows")
        return newest

    def gate(self, commit: str | None) -> str:
        head, deploy = self.fetch()
        release = self.released(deploy) if self.config["requireRelease"] else None
        if commit is None:
            commit = release or head
        try:
            full = output(["git", "-C", str(self.mirror), "rev-parse", "--verify", "--quiet",
                           f"{commit}^{{commit}}"])
        except subprocess.CalledProcessError:
            raise Outcome("refused", f"{commit} is not a commit of main")
        if run(["git", "-C", str(self.mirror), "merge-base", "--is-ancestor", full, head]).returncode != 0:
            raise Outcome("refused", f"{commit} is not merged into main")
        if release and run(["git", "-C", str(self.mirror), "merge-base", "--is-ancestor", full, release]).returncode != 0:
            raise Outcome("refused", f"{commit} is not released: the newest release contains main only up to {release[:12]}. "
                                     "To release a newer commit, a person with a steering key runs `just release`")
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
                raise Outcome("refused", f"clan vars check failed for {machine}; the deployer does not generate missing vars")

    def env(self) -> dict:
        # os.environ is already private_environment's. clan vars check reads
        # recipients from the files' cleartext sops metadata and needs no key.
        env = dict(os.environ)
        env["CLAN_NO_COMMIT"] = "1"
        return env

    def on_target(self, machine: str, target: str, command: str, **kwargs) -> subprocess.CompletedProcess:
        return self.ssh(target, self.root(machine, command), **kwargs)

    def script(self, machine: str, target: str, commands: str, **kwargs) -> subprocess.CompletedProcess:
        """Run a shell script on the target as root, as one command."""
        return self.on_target(machine, target, f"sh -c {shlex.quote(commands)}", **kwargs)

    def locked(self, commands: str) -> str:
        """The commands under the deploy record's lock, which
        deploy-record-append and fleet-converge-gate take too."""
        return f"exec 9>>{RECORD}.lock && flock -x -w {self.config['lockWait']} 9 || exit {UNLOCKED}; {commands}"

    def still_held(self) -> str:
        """A shell condition: this request's hold is in the record, not
        released and not expired. It matches text, so it depends on the
        compact JSON deploy-record-append writes (`jq -c`): a space after a
        colon would hide the hold, and its release too."""
        return (f"{{ grep -q '\"hold\":\"{self.id}\"' {RECORD} && ! grep -q '\"release\":\"{self.id}\"' {RECORD} "
                f"&& [ \"$(date +%s)\" -lt {self.until} ]; }}")

    def key_json(self, machine: str) -> str:
        """The file that names a machine's keys, from the repository's top."""
        return posixpath.normpath(posixpath.join(self.config["source"]["directory"], "sops/machines", machine, "key.json"))

    def expected_keys(self, tree: str, machine: str) -> set[str]:
        path = self.key_json(machine)
        try:
            keys = {entry["publickey"] for entry in json.loads((Path(tree) / path).read_text())}
        except (OSError, ValueError, KeyError, TypeError):
            raise Outcome("refused", f"the commit names no readable machine key for {machine} "
                                     f"({path})")
        if not keys:
            raise Outcome("refused", f"{path} names no key")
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
            raise Outcome("refused", f"the machine key in /var/lib/sops-nix/key.txt on {target} is {short(holds) or 'missing or unreadable'}, "
                                     f"but {self.key_json(machine)} lists {short(expected)}; "
                                     "the machine could not decrypt its secrets, so nothing was activated; "
                                     "install the listed machine key with a root key first")
        return source

    def deploy(self, ref: str, machine: str, target: str, closure: str, source: str | None) -> bool:
        custom = self.config.get("deployCommand")
        if custom:
            return run([custom, ref, machine, target, closure], env=self.env()).returncode == 0
        if self.config["targets"][machine]["class"] == "nixos":
            return self.activate_nixos(machine, target, closure)
        # clan's _update_darwin with the target as its own build host, as root.
        # The watcher is this request's when its job is loaded and names it.
        # The record's lock is not taken: it could not be kept past the check,
        # since the activation appends its own line.
        watch = "/etc/fleet-deploy-watch"
        status = self.script(machine, target, (
            f"launchctl print \"$(cat {watch}/domain)/$(cat {watch}/label)\" >/dev/null 2>&1 "
            f"&& grep -q '^{self.id} ' /var/run/fleet-deploy/request || exit {NO_WATCHER}; "
            f"{self.still_held()} || exit {HOLD_ENDED}; "
            f"exec {SYSTEM}/sw/bin/darwin-rebuild switch --show-trace --option keep-going true "
            f"--option accept-flake-config true -L --flake {shlex.quote(f'{source}#{machine}')}")).returncode
        self.refused(status, target, closure)
        return status == 0

    def refused(self, status: int, target: str, closure: str) -> None:
        """Raise for an arming or activating command that found it must not
        go on."""
        if status == UNLOCKED:
            raise Outcome("failed", f"timed out waiting for the deploy record's lock on {target}, so nothing was activated")
        if status == NO_SYSTEM:
            raise Outcome("failed", f"{closure} is not a NixOS system (no nixos-version), so nothing was activated")
        if status == NO_WATCHER:
            raise Outcome("failed", f"the request's rollback watcher {self.watcher} no longer runs on {target}, "
                                    "as after a restart, so nothing was activated")
        if status == SWITCHING:
            raise Outcome("busy", f"another activation is running on {target} (it holds {SWITCH_LOCK}), so nothing was activated")
        if status == HOLD_ENDED:
            raise KeepsHold("failed", f"the request's hold {self.id} was released or expired on {target} "
                                      "before the activation, so nothing was activated")

    def unit(self, name: str, options: str, command: str) -> str:
        return (f"systemd-run {options} --quiet --no-ask-password --service-type=exec --unit={name} "
                f"-E LOCALE_ARCHIVE -E NIXOS_INSTALL_BOOTLOADER=0 -- {command}")

    def activate_nixos(self, machine: str, target: str, closure: str) -> bool:
        """Switch without making the closure the system the target starts from.
        The switch runs in a unit of its own, polled, so a switch that cuts
        this connection or restarts sshd keeps running. The command that
        starts the unit also finds this request's watcher running, its hold
        active and no other activation running, and drops the record's lock once the unit started, since the
        activation appends its own line."""
        name = f"fleet-deploy-switch-{self.id}"
        start = self.unit(name, "-p RemainAfterExit=yes", f"{closure}/bin/switch-to-configuration test")
        status = self.script(machine, target, self.locked(
            f"test -e {closure}/nixos-version || exit {NO_SYSTEM}; "
            f"systemctl is-active --quiet {self.watcher} || exit {NO_WATCHER}; "
            f"{self.still_held()} || exit {HOLD_ENDED}; {NO_SWITCH}; {start}")).returncode
        self.refused(status, target, closure)
        # 255 is ssh's own: the connection went, perhaps after the start.
        if status not in (0, 255):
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
                    return status == 0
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
        say("switch-to-configuration test failed")
        return self.running(target) == closure

    def failed_watchers(self, machine: str, target: str) -> list[str]:
        if self.config["targets"][machine]["class"] != "nixos":
            return []
        listed = self.on_target(machine, target, FAILED_WATCHERS, capture_output=True, text=True)
        return [line.split()[0] for line in listed.stdout.splitlines() if line.strip()]

    def warn_failed_watcher(self, target: str, unit: str) -> None:
        say(f"the rollback watcher {unit} on {target} failed, so a rollback that it had started "
            "may not have completed")

    def arm(self, machine: str, target: str, closure: str, warned: list[str]) -> tuple[str, str]:
        """Start the watcher with the system the target runs and the one it
        starts from, and return both. They are read by the command that
        starts it, since the target can change between two commands; they
        travel as environment variables, which an older watcher ignores. The
        same command finds this request's hold active: once it is released,
        fleet-converge-gate can accept a release and arm a watcher of its own.
        On NixOS it finds no other activation running too: a watcher armed
        beside one would return the target from that one's system. The unit is not collected, so one that fails stays to be found."""
        c = self.config
        nixos = c["targets"][machine]["class"] == "nixos"
        watch = f"{SYSTEM}/sw/bin/{WATCHER}"
        args = f"{self.id} {c['activationWait']} {c['confirmWindow']}"
        systems = 'FLEET_DEPLOY_WATCH_RUNNING="$running" {}FLEET_DEPLOY_WATCH_STARTUP="$startup"'
        if nixos:
            free = f"{NO_SWITCH}; "
            clear = (f"for unit in $({FAILED_WATCHERS} | cut -d ' ' -f 1); do "
                     'systemctl reset-failed "$unit" && echo "cleared $unit"; done; ')
            start = f"systemd-run --quiet --unit {self.watcher} -E {systems.format('-E ')} {watch} {args}"
        else:
            # The target's own job, declared in its configuration, bootstrapped
            # into launchd's system domain as root. A Mac still on a
            # system without that job is deployed once by hand first; its old
            # watcher does not know --arm.
            if self.ssh(target, "test -r /etc/fleet-deploy-watch/job.plist").returncode != 0:
                raise Outcome("failed", f"{target} declares no rollback watcher job (/etc/fleet-deploy-watch); "
                                        "deploy it once by hand")
            free = clear = ""
            start = f"{systems.format('')} {watch} --arm {args} >&2"
        commands = (f"{self.still_held()} || exit {HOLD_ENDED}; "
                    f"{free}{clear}running=$(readlink -f {SYSTEM}) && startup=$(readlink -f {PROFILE}) || exit 1; "
                    'for system in "$running" "$startup"; do case $system in /nix/store/*) ;; *) exit 1 ;; esac; done; '
                    f'{start} || exit 1; echo "running $running"; echo "startup $startup"')
        # macOS has no flock command, so a Mac's check and arming are not under
        # the lock; it ships lockf, which is to take it once Macs are deployed.
        armed = self.script(machine, target, self.locked(commands) if nixos else commands,
                            stdout=subprocess.PIPE, text=True)
        self.refused(armed.returncode, target, closure)
        words = [line.split() for line in armed.stdout.splitlines()]
        for unit in [w[1] for w in words if w[:1] == ["cleared"]]:
            if unit not in warned:
                self.warn_failed_watcher(target, unit)
            say(f"cleared the failed unit {unit}")
        said = {w[0]: w[1] for w in words if len(w) == 2}
        if armed.returncode != 0 or "running" not in said or "startup" not in said:
            if nixos:
                # It can run though the answer was lost, and would keep every
                # deploy waiting; on darwin the job could be another's.
                self.stop_watcher(machine, target)
            raise Outcome("failed", "could not arm the rollback watcher on the target")
        self.armed = said["running"]
        return said["running"], said["startup"]

    def stop_watcher(self, machine: str, target: str) -> None:
        command = (f"systemctl stop {self.watcher}" if self.config["targets"][machine]["class"] == "nixos"
                   else f"{SYSTEM}/sw/bin/{WATCHER} --disarm")
        self.on_target(machine, target, command, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def disarm(self, machine: str, target: str) -> None:
        if self.armed is not None:
            self.armed = None
            self.stop_watcher(machine, target)

    def confirm(self, machine: str, target: str) -> bool:
        """Whether the watcher took the confirmation: it refuses one after its
        window ended or another verdict. Given through the program of the
        system that armed it, since the deployed system can carry another
        version."""
        return self.on_target(machine, target, f"{self.armed}/sw/bin/{WATCHER} --confirm {self.id}").returncode == 0

    def start_from(self, machine: str, target: str, closure: str, startup: str) -> None:
        """Make the deployed system the one the target starts from, in one
        command under the deploy record's lock, unless the target runs another
        system or any hold line follows this request's own: a later deploy can
        have finished and released its hold already.

        Every hold and activation line waits while the lock is held, so the
        step is a unit that systemd stops after startUpTimeout and kills
        startUpGrace later, with every process it started. It does not inherit
        the lock, and systemd-run returns even when a process blocked on the
        disk outlives the kill, one more startUpGrace later. The connection
        ends after all of that has passed."""
        limit, grace = self.config["startUpTimeout"], self.config["startUpGrace"]
        step = shlex.quote(f"{SYSTEM}/sw/bin/nix-env -p {PROFILE} --set {closure} || exit {NO_PROFILE}; "
                           f"{closure}/bin/switch-to-configuration boot || exit {NO_BOOT_ENTRY}")
        start = self.unit(f"fleet-deploy-boot-{self.id}",
                          f"--pipe --wait --collect -p RuntimeMaxSec={limit} -p TimeoutStopSec={grace}", f"/bin/sh -c {step}")
        commands = self.locked(
            f"running=$(readlink -f {SYSTEM}); [ \"$running\" = {closure} ] || {{ echo \"$running\"; exit {OTHER_SYSTEM}; }}; "
            f"last=$(grep '\"kind\":\"hold\"' {RECORD} | tail -n 1); "
            f"case $last in *'\"hold\":\"{self.id}\"'*) ;; *) echo \"$last\"; exit {LATER_HOLD} ;; esac; "
            f"begin=$(date +%s); {start} >&2 || {{ status=$?; "
            # systemd-run reports a unit that ran out of time as 1.
            f"case $status in {NO_PROFILE}|{NO_BOOT_ENTRY}) ;; "
            f"*) [ $(($(date +%s) - begin)) -lt {limit} ] || status={NOT_ENDED} ;; esac; exit $status; }}")
        answer = self.config["lockWait"] + limit + 2 * grace + 2 * self.config["probeTimeout"]
        healthy = f"{target} runs {closure}, confirmed and healthy, but"
        unknown = f"so whether {target} starts from it is unknown"
        try:
            done = self.script(machine, target, commands, stdout=subprocess.PIPE, text=True, timeout=answer)
        except subprocess.TimeoutExpired:
            raise KeepsHold("failed", f"{healthy} the step that makes it the start-up system gave no answer within "
                                      f"{answer} s, {unknown}")
        status, said = done.returncode, done.stdout.strip()
        if status == 0:
            return
        if status == NOT_ENDED:
            raise KeepsHold("failed", f"{healthy} the step that makes it the start-up system did not end within "
                                      f"{limit} s and was stopped, {unknown}")
        if status == OTHER_SYSTEM:
            raise KeepsHold("failed", f"{closure} was confirmed and healthy on {target}, but is not its start-up system, "
                                      f"because a later deploy took over: {target} runs {said or '(unreadable)'}")
        if status == LATER_HOLD:
            try:
                later = named(json.loads(said))
            except (ValueError, AttributeError):
                later = "a hold that could not be read"
            raise KeepsHold("failed", f"{healthy} it is not the start-up system, because a later deploy took over: "
                                      f"{later}, was set after this request's; if that deploy did not activate, "
                                      "repeat this request")
        if status == NO_BOOT_ENTRY:
            raise KeepsHold("failed", f"{healthy} switch-to-configuration boot failed: the system profile names it and "
                                      "the boot entry may still name another system")
        reason = {UNLOCKED: "timed out waiting for the deploy record's lock", NO_PROFILE: "nix-env --set failed"}.get(status)
        if reason is None:
            raise KeepsHold("failed", f"{healthy} the step that makes it the start-up system ended with status {status}, {unknown}")
        raise KeepsHold("failed", f"{healthy} {reason}" + self.not_start_up(machine, target, closure, startup))

    def not_start_up(self, machine: str, target: str, closure: str, startup: str) -> str:
        """What a restart does to a deployed system that keeps running without
        the start-up step. Empty for darwin, whose activation includes it."""
        if self.config["targets"][machine]["class"] != "nixos":
            return ""
        if startup == closure:
            return f"; {closure} already was the start-up system"
        return f"; {closure} is not the start-up system: a restart returns {target} to {startup}"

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

    def await_rollback(self, machine: str, target: str, previous: str, closure: str) -> Outcome:
        """Read the target until it runs `previous` again or the watcher's
        window and rollbackGrace have passed; only the first is rolled-back."""
        c = self.config
        deadline = time.monotonic() + c["confirmWindow"] + c["rollbackGrace"]
        unset = ("; the deployer did not make it the start-up system"
                 if c["targets"][machine]["class"] == "nixos" else "")
        while True:
            running = self.running(target)
            if previous != closure and running == previous:
                return Outcome("rolled-back", f"{target} was not confirmed on {closure} and returned to {previous}{unset}")
            if time.monotonic() >= deadline:
                break
            time.sleep(5)
        if running == closure:
            state = f"still runs the deployed {closure}"
        elif running is None:
            state = "could not be read (the rollback watcher can still roll it back)"
        else:
            state = f"runs {running}"
        return Outcome("unconfirmed", f"{target} was not confirmed on {closure} and {state}, not the previous {previous}{unset}")

    def health(self, machine: str, target: str, closure: str) -> list[str]:
        problems = []
        cls = self.config["targets"][machine]["class"]
        # The running system first: an activation can write its deploy record
        # and exit 0 without relinking /run/current-system (F72), so the record
        # alone does not show that the host runs what was deployed.
        running = self.running(target)
        if running != closure:
            problems.append(f"the running system is {running or '(unreadable)'}, not the deployed {closure}")
        try:
            closures = [c for c in map(activated, self.read_record(target)) if c is not None]
        except Outcome:
            closures = []
        if not closures:
            problems.append("no readable activation line in the deploy record")
        elif closures[-1] != closure:
            problems.append("the newest activation line in the deploy record names another closure")
        if cls == "nixos":
            problems += [f"failed unit {u}" for u in self.failed_units(target)]
        else:
            jobs = self.ssh(target, "sudo launchctl list", capture_output=True, text=True)
            for line in jobs.stdout.splitlines()[1:]:
                parts = line.split()
                if len(parts) == 3 and parts[2].startswith("org.nixos.") and parts[1] not in ("0", "-"):
                    problems.append(f"launchd job {parts[2]} last exited {parts[1]}")
        return problems

    def failed_units(self, target: str) -> list[str]:
        failed = self.ssh(target, "systemctl --failed --no-legend --plain", capture_output=True, text=True)
        return [line.split()[0] for line in failed.stdout.splitlines() if line.strip()]

    def judge(self, machine: str, target: str, closure: str, previous: str, startup: str) -> None:
        """Confirm the activated system and check its health; raise unless both
        hold."""
        if not (self.reachable(target) and self.confirm(machine, target)):
            say("could not confirm the new system on the target; checking whether the rollback watcher restores the previous one")
            raise self.await_rollback(machine, target, previous, closure)
        problems = self.health(machine, target, closure)
        if problems:
            # Neither released nor disarmed, on purpose: the system keeps
            # running for the session to repair, so its hold must keep
            # comin away, and the confirmation ended the watcher.
            raise Outcome("unhealthy", "; ".join(problems) + self.not_start_up(machine, target, closure, startup))

    def carry_out(self, request: dict, entry: dict, commit: str, ref: str, tree: str, target: str,
                  closure: str, warned: list[str]) -> tuple[str, str]:
        """Hold the target, activate the closure under a rollback watcher,
        judge it and make it the start-up system."""
        machine = request["machine"]
        # The hold comes first, so comin's gate accepts nothing new while
        # the deployer waits for what comin already started.
        self.hold(machine, target, request, commit, closure)
        entry["hold"] = self.id
        try:
            self.give_way(machine, target)
            self.await_comin(machine, target)
            slot = self.slot(self.config["lockWait"])
            if slot is None:
                raise Outcome("busy", "timed out waiting for a free deploy slot")
            source = self.prepare(ref, tree, machine, target, closure)
            previous, startup = self.arm(machine, target, closure, warned)
            entry["previous"] = previous
            if not self.deploy(ref, machine, target, closure, source):
                self.disarm(machine, target)
                # A switch can fail after the activation relinked the
                # system, and a release after an activation would let
                # comin revert it.
                running = self.running(target)
                if running == closure:
                    restart = self.not_start_up(machine, target, closure, startup)
                    raise KeepsHold("failed", f"the deploy command failed, but {target} runs {closure}; "
                                              f"hold {self.id} stays; health not checked{restart}")
                if running is None:
                    raise KeepsHold("failed", f"the deploy command failed, and the running system of {target} "
                                              f"could not be read; hold {self.id} stays; health not checked")
                raise Outcome("failed", "the deploy command failed")
        except Exception as e:  # noqa: BLE001 - the hold is released whatever ended the request
            self.disarm(machine, target)
            if isinstance(e, KeepsHold):
                raise
            raise self.release_own(machine, target, e if isinstance(e, Outcome)
                                   else Outcome("failed", f"{type(e).__name__}: {e}"))
        slot.close()
        say(f"activated; waiting {self.config['settle']} s before the health check")
        time.sleep(self.config["settle"])
        self.judge(machine, target, closure, previous, startup)
        if self.config["targets"][machine]["class"] == "darwin":
            return "deployed", f"{machine} runs {closure}"
        self.start_from(machine, target, closure, startup)
        return "deployed", f"{machine} runs {closure} and starts from it"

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
        # A host that is asleep or off the network fails here, before the
        # commit is evaluated, at the address flake.lib.hosts declares.
        declared = self.config["targets"][machine]["targetHost"]
        if not self.reachable(declared):
            raise Outcome("unreachable", f"{declared} did not answer within {self.config['probeTimeout']} s")
        # Before any other message, so the requester's log opens with it.
        warned = self.failed_watchers(machine, declared)
        for unit in warned:
            self.warn_failed_watcher(declared, unit)
        say(f"{machine} at {commit}")

        tree = tempfile.mkdtemp(prefix="deploy-", dir=self.state / "trees")
        run(["git", "-C", str(self.mirror), "worktree", "add", "--quiet", "--detach", tree, commit], check=True)
        # One reference for every step but clan's vars check, so the resolve,
        # the cache check, the deploy and the running-system check see one closure.
        directory = self.config["source"]["directory"]
        ref = flake_ref(tree, commit, directory)
        try:
            # Evaluation and the deploy each hold one of the slots, which bound
            # cinnabar's memory; the target is probed before its lock is taken.
            slot = self.slot(self.config["lockWait"])
            if slot is None:
                raise Outcome("busy", "timed out waiting for a free deploy slot")
            resolved = self.resolve(ref, machine)
            closure, target = resolved["closure"], resolved["targetHost"]
            entry["closure"] = closure
            say(f"closure {closure}, target {target}")
            if self.config["targets"][machine]["class"] == "nixos" and not self.cached(closure):
                raise Outcome("refused", f"{closure} is not in {self.config['cacheStore']}: CI has not built it")
            self.vars_check(clan_ref(tree, commit, directory))
            slot.close()
            # The host can drop off during evaluation, and the commit names
            # the address the deploy uses, so the resolved target is probed again.
            if not self.reachable(target):
                raise Outcome("unreachable", f"{target} did not answer within {self.config['probeTimeout']} s")
            host_lock = self.lock(self.run_dir / "lock" / machine, self.config["lockWait"])
            if host_lock is None:
                raise Outcome("busy", f"another deploy of {machine} held the lock for {self.config['lockWait']} s")
            return self.carry_out(request, entry, commit, ref, tree, target, closure, warned)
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


def flake_ref(tree: str, commit: str, directory: str) -> str:
    """The flake reference of a deploy: the flake in the directory of the
    worktree's git tree at the commit.

    A git reference takes only tracked files, so it yields the source, and the
    closures, that nixbot builds and the deployer deploys. A path: reference
    would also copy the worktree's .git file, giving every NixOS closure a
    hash that CI never built.
    """
    return f"git+file://{tree}?rev={commit}" + ("" if directory == "." else f"&dir={directory}")


def clan_ref(tree: str, commit: str, directory: str) -> str:
    """The reference of the same flake for clan, which reads the vars tree
    from the path it names.

    clan drops the directory of a git reference and evaluates the flake at
    the repository's top (clan_lib/flake/flake.py), so a flake in a directory
    is named by its path. The vars check builds nothing, so the closure is
    still the one flake_ref gives. A varsCheckCommand receives this one too.
    """
    return flake_ref(tree, commit, directory) if directory == "." else f"path:{tree}/{directory}"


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
    if len(sys.argv) == 6 and sys.argv[1] == "--resolve":
        # The fixture check: resolve <class> <machine> of the flake in <directory> of the worktree <tree> at its HEAD.
        tree, directory, cls, machine = sys.argv[2:]
        commit = output(["git", "-C", tree, "rev-parse", "HEAD"])
        print(json.dumps(resolve_closure(flake_ref(tree, commit, directory), cls, machine)))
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
