"""fleet-repair: put a commit from a clone on this disk on one NixOS server.

    fleet-repair <host> <commit> [--address <address>]

Run in the flake's directory of the clone, by a person at a terminal, for the
time when the forge, the build service or the private network is down. It
fetches nothing itself, evaluates here, builds on the server, shows what
changes and asks. After a yes it does what the fleet deployer does, through the same
program: it holds the server, waits for its comin, compares the machine keys,
arms the rollback watcher, activates, and makes the system the start-up system
once it is confirmed. It uploads no secret and needs no root key.

It differs from a deploy by the fleet deployer in three ways:

- The server is dialled at <address>, by default its public address, under its
  fleet name, so its pinned host key and the login key for that name still
  apply and no name is looked up. A server without a public address needs one
  given, such as the one the home router gave pyrite.
- The server is judged against what had failed on it before: a unit that failed
  already does not count. A server that is worse than before returns at once.
- The hold stays for HOURS after a repair that stands. Its `commit` is the last
  commit attributed to the server, never the repair's: the server takes only a
  release that descends from it, and no release descends from a commit that
  reaches the main branch under another id. Its `session` is `repair <commit>`,
  the repair's own commit.
"""

from __future__ import annotations

import argparse
import getpass
import json
import os
import re
import select
import shlex
import signal
import subprocess
import sys
import tempfile
import termios
import time
from datetime import datetime, timezone

from fleet_deploy_request import (
    APPEND, COMMIT, NAME, STATUS, SYSTEM, WATCHER, Deployer, Outcome, finished, flake_ref, output, run, say,
)

HOURS = 72
# A deploy that waits an hour for comin is of no use here; what keeps the
# server busy is named after this many seconds.
COMIN_WAIT = 600
# The first connection can take longer than the deployer's bound.
PROBE_TIMEOUT = 20
# How long the question after a failed activation waits. With the settling and
# the health check before it, it ends inside the watcher's window.
ANSWER = 90


def nix(*args: str) -> list[str]:
    return ["nix", "--accept-flake-config", *args]


def attributed(lines: list[dict]) -> str | None:
    """The newest commit attributed to the server, as fleet-converge-gate reads
    it: by a convergence, or by a hold whose system was activated."""
    for i in range(len(lines) - 1, -1, -1):
        kind = lines[i].get("kind")
        if kind == "converged" or kind == "hold" and finished(lines, i):
            return lines[i].get("commit")
    return None


class Repair(Deployer):
    def __init__(self, config: dict, person: str, address: str, recover: int):
        super().__init__(config, person)
        self.address = address
        self.recover = recover
        self.before: set[str] = set()
        self.switch_failed = False

    def ssh_argv(self, target: str) -> list[str]:
        # HostKeyAlias: the host key is known under the fleet's name, and ssh
        # looks it up under HostName otherwise. ControlPath=none: a connection
        # that is already open would answer though the new system lets nobody in.
        return ["ssh", "-o", f"HostName={self.address}", "-o", f"HostKeyAlias={target.split('@')[-1]}", "-o", "ControlPath=none", "-o", "BatchMode=yes",
                "-o", f"ConnectTimeout={self.config['probeTimeout']}", "-o", "ServerAliveInterval=10",
                "-o", "ServerAliveCountMax=6", "-o", "ForwardAgent=no", target]

    def on_target(self, machine: str, target: str, command: str, **kwargs) -> subprocess.CompletedProcess:
        """Notes whether the switch's unit failed: the deployer itself takes a
        failed switch as done once the target runs the system."""
        done = super().on_target(machine, target, command, **kwargs)
        if command.startswith("systemctl show ") and command.endswith(f" {self.switch}"):
            self.switch_failed = "ActiveState=failed" in done.stdout.splitlines()
        return done

    @property
    def switch(self) -> str:
        return f"fleet-deploy-switch-{self.id}"

    def kept(self, machine: str, target: str) -> bool:
        """Whether the person keeps a system whose activation failed."""
        self.on_target(machine, target, f"journalctl --quiet --no-pager --output=cat --lines=20 --unit={self.switch}")
        say(f"the activation on {target} reported a failure, but no unit failed that had not failed before")
        termios.tcflush(sys.stdin, termios.TCIFLUSH)
        print(f"Keep the new system? Without an answer within {ANSWER} s, {machine} returns to the previous one [y/N] ", end="", file=sys.stderr, flush=True)
        ready, _, _ = select.select([sys.stdin], [], [], ANSWER)
        return bool(ready) and sys.stdin.readline().strip() in ("y", "Y")

    def arm(self, machine: str, target: str, closure: str, warned: list[str]) -> tuple[str, str]:
        self.before = {f"failed unit {unit}" for unit in self.failed_units(target)}
        return super().arm(machine, target, closure, warned)

    def judge(self, machine: str, target: str, closure: str, previous: str, startup: str) -> None:
        """Confirm the system only when it is no worse than the one before;
        otherwise have the watcher return the server at once."""
        if not self.reachable(target):
            say(f"{target} accepts no new ssh login; its rollback watcher returns it to the previous system")
            raise self.await_rollback(machine, target, previous, closure)
        deadline = time.monotonic() + self.recover
        while True:
            problems = [p for p in self.health(machine, target, closure) if p not in self.before]
            if not problems or time.monotonic() >= deadline:
                break
            time.sleep(5)
        if self.switch_failed and not problems and not self.kept(machine, target):
            problems = ["the activation reported a failure, and nobody kept the system"]
        if problems:
            why = "; ".join(problems)
            say(f"{target} does not keep the new system ({why}); returning it to the previous one")
            self.on_target(machine, target, f"{self.armed}/sw/bin/{WATCHER} --reject {self.id} {shlex.quote(why)}")
        elif self.confirm(machine, target):
            return
        ended = self.await_rollback(machine, target, previous, closure)
        raise Outcome(ended.outcome, "; ".join([*problems, ended.reason]))

    def build(self, target: str, derivations: list[str]) -> None:
        """Build on the server, which takes from the binary caches what they have."""
        env = {**os.environ, "NIX_SSHOPTS": shlex.join(self.ssh_argv(target)[1:-1])}
        built = run(nix("build", "--no-link", "--print-build-logs", "--eval-store", "auto", "--store", f"ssh-ng://{target}",
                        *(f"{drv}^out" for drv in derivations)), env=env)
        if built.returncode != 0:
            raise Outcome("failed", f"the system did not build on {target}")

    def announce(self, target: str, title: str, message: str) -> None:
        """Post through the server's own ntfy client, as its rollback watcher
        does. A post that fails changes nothing."""
        try:
            post = json.loads(self.ssh(target, "cat /etc/fleet-converge/post.json", timeout=30, capture_output=True, text=True).stdout)
            command = shlex.join(["env", f"NTFY_TOKEN_FILE={post['tokenFile']}", "timeout", "20", post["command"], message, post["topic"],
                                  "-H", "Priority: high", "-H", f"Title: {title}"])
            sent = self.ssh(target, command, timeout=40, stdout=subprocess.DEVNULL).returncode == 0
        except (KeyError, OSError, TypeError, ValueError, subprocess.TimeoutExpired):
            sent = False
        say("announced on the alert topic" if sent else "could not announce this on the alert topic; the hold stands without it")


def on_signals(handler) -> None:
    for name in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(name, handler)


def interrupted(number: int, _frame) -> None:
    """End as any other failure does, so the hold is released and the watcher
    stopped while nothing is activated yet; a second signal is ignored."""
    on_signals(signal.SIG_IGN)
    raise Outcome("failed", f"stopped by {signal.Signals(number).name}")


def resolve(ref: str, machine: str) -> tuple[dict, dict]:
    """What the commit says of the server and of the fleet's deploys, and the
    derivations of its system."""
    account = getpass.getuser()
    if not re.fullmatch(r"[a-z_][a-z0-9_-]*", account):
        raise Outcome("refused", f"flake.lib.personOf has no person for the account {account}, and the deploy hold must name one")
    # The leading dot: without it nix looks among the flake's packages first,
    # and nixpkgs' own lib is there.
    fleet = json.loads(output(nix("eval", "--json", f"{ref}#.lib", "--apply", f"""l: {{
      host = if l.hosts ? {machine} then {{ inherit (l.hosts.{machine}) class targetHost; publicIPv4 = l.hosts.{machine}.publicIPv4 or null; }} else null;
      person = l.personOf "{account}";
      config = l.fleetDeployer.requestConfig // {{ inherit (l.fleetConvergence.startUpConfig) startUpTimeout startUpGrace; }};
      inherit (l.fleetConvergence.healthConfigOf "{machine}" "nixos") recover;
    }}""")))
    if machine not in fleet["config"]["targets"] or fleet["host"]["class"] != "nixos":
        raise Outcome("refused", f"{machine} is no NixOS server the commit deploys")
    system = json.loads(output(nix("eval", "--json", f"{ref}#nixosConfigurations.{machine}", "--apply", """h: {
      system = { drv = h.config.system.build.toplevel.drvPath; out = "${h.config.system.build.toplevel}"; };
      age = { drv = h.pkgs.age.drvPath; out = "${h.pkgs.age.out}"; };
    }""")))
    return fleet, system


def repair(machine: str, wanted: str, address: str | None, work: str) -> int:
    here = output(["git", "rev-parse", "--show-toplevel"])
    directory = output(["git", "rev-parse", "--show-prefix"]).rstrip("/") or "."
    try:
        rev = output(["git", "-C", here, "rev-parse", "--verify", "--quiet", f"{wanted}^{{commit}}"])
    except subprocess.CalledProcessError:
        raise Outcome("refused", f"{wanted} is no commit in {here}")
    tree = f"{work}/clone"
    run(["git", "clone", "--quiet", "--shared", "--no-checkout", here, tree], check=True)
    run(["git", "-C", tree, "checkout", "--quiet", "--detach", rev], check=True)
    ref = flake_ref(tree, rev, directory)
    say(f"{machine} from {rev[:12]} in {here}; evaluating here")
    fleet, system = resolve(ref, machine)
    host, config, closure = fleet["host"], fleet["config"], system["system"]["out"]
    address = address or host["publicIPv4"]
    if not address:
        raise Outcome("refused", f"{machine} has no public address; give the one it has in this network with --address")
    target = host["targetHost"]
    config |= {
        "stateDir": f"{work}/state", "runDir": f"{work}/run", "agePackage": system["age"]["out"],
        "source": {"directory": directory}, "cominWait": COMIN_WAIT, "probeTimeout": PROBE_TIMEOUT,
    }
    server = Repair(config, fleet["person"], address, fleet["recover"])
    if not server.reachable(target):
        raise Outcome("unreachable", f"{target} did not answer at {address}")
    commit = attributed(server.read_record(target))
    if commit is None or not COMMIT.fullmatch(commit):
        raise Outcome("refused", f"no commit is recorded for the system on {machine}, as after a new install; `just host update-ask {machine}` records one")
    known = run(["git", "-C", tree, "merge-base", "--is-ancestor", commit, rev], stderr=subprocess.DEVNULL).returncode
    say(f"{machine} last deployed {commit[:12]}; " + {
        0: "this commit contains it",
        1: f"this commit does NOT contain it, so {machine} loses its changes",
    }.get(known, "this clone does not have it, so whether this commit contains it is unknown"))
    # The newest commit of main in the repair: a release before it would lack
    # what the server has now.
    base = run(["git", "-C", here, "merge-base", rev, "refs/remotes/origin/main"], capture_output=True, text=True)
    floor = f" Release nothing older than {base.stdout[:12]} for {machine}." if base.returncode == 0 else ""
    say(f"building {closure} on {machine} at {address}")
    server.build(target, [system["system"]["drv"], system["age"]["drv"]])
    warned = server.failed_watchers(machine, target)
    for unit in warned:
        server.warn_failed_watcher(target, unit)
    if server.running(target) == closure:
        say(f"{machine} runs this system already")
    elif server.ssh(target, f"{SYSTEM}/sw/bin/nix store diff-closures {SYSTEM} {closure}").returncode != 0:
        say("the difference could not be shown")
    if input(f"Activate {machine}? [y/N] ") not in ("y", "Y"):
        say(f"{machine} is not changed")
        return 0
    request = {"machine": machine, "session": f"repair {rev[:12]}", "hours": HOURS}
    try:
        outcome, reason = server.carry_out(request, {}, commit, ref, tree, target, closure, warned)
        on_signals(signal.SIG_IGN)
    except Outcome as o:
        on_signals(signal.SIG_IGN)
        if o.outcome == "rolled-back":
            o = server.release_own(machine, target, o)
        outcome, reason = o.outcome, o.reason
    say(f"{outcome}: {reason}")
    if outcome not in ("deployed", "rolled-back"):
        say(f"unless it was confirmed, {machine} returns to its previous system by itself within {config['confirmWindow'] // 60} minutes after a switch has ended; "
            f"see what it runs: {shlex.join([*server.ssh_argv(target)[:5], target])} readlink -f {SYSTEM}")
    if server.until:
        until = datetime.fromtimestamp(server.until, timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
        release = json.dumps({"host": machine, "kind": "release", "release": server.id, "by": fleet["person"]}, separators=(",", ":"))
        command = shlex.join([*server.ssh_argv(target)[:5], target, shlex.join([APPEND, release])])
        say(f"{machine} has a deploy hold and deploys no release until {until}. End the hold once a release exists that contains the repair; "
            f"if it ends earlier, the next release undoes the repair.{floor} Then run:\n{command}")
        server.announce(target, f"{machine} has a deploy hold for a manual repair",
                        f"{machine}: repair by hand from {rev[:12]}, {outcome}. It deploys no release until {until}. "
                        f"End the hold once a release contains the repair.{floor}")
    return STATUS[outcome]


def main() -> int:
    parser = argparse.ArgumentParser(prog="fleet-repair", description="Put a commit from this clone on one NixOS server.")
    parser.add_argument("host")
    parser.add_argument("commit", help="a commit or branch of the clone this runs in")
    parser.add_argument("--address", help="the address to dial instead of the recorded one")
    args = parser.parse_args()
    if not NAME.fullmatch(args.host):
        parser.error(f"{args.host} is no host name")
    if not (sys.stdin.isatty() and sys.stderr.isatty()):
        print("fleet-repair: this must be run by a person at a terminal; no terminal is attached, so nothing was done", file=sys.stderr)
        return STATUS["refused"]
    on_signals(interrupted)
    with tempfile.TemporaryDirectory(prefix="fleet-repair-") as work:
        try:
            return repair(args.host, args.commit, args.address, work)
        except Outcome as o:
            say(f"{o.outcome}: {o.reason}; {args.host} is not changed")
            return STATUS[o.outcome]
        except EOFError:
            say(f"no answer; {args.host} is not changed")
            return STATUS["refused"]
        except subprocess.CalledProcessError as e:
            if e.stderr:
                sys.stderr.write(e.stderr)
            say(f"failed: {e.cmd[0]} exited {e.returncode}; {args.host} is not changed")
            return STATUS["failed"]


if __name__ == "__main__":
    sys.exit(main())
