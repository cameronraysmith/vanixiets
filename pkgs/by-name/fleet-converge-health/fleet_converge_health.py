"""fleet-converge-health: comin's post-deployment command.

Reads COMIN_GENERATION, COMIN_GIT_SHA, COMIN_GIT_MSG, COMIN_STATUS and
COMIN_ERROR_MSG, and its configuration from FLEET_CONVERGE_HEALTH_CONFIG
(default /etc/fleet-converge/health.json). After the settle period, a healthy host
gets, in this order, `fleet-deploy-watch --confirm <id>`; on NixOS, only if
that was accepted, the release as the system it starts from; and a convergence
line, exit 0. A confirmation comes first because the watcher refuses it once
its window ended, and a start-up system set before that would be one the
watcher is returning the host from. When the start-up step fails the release
stays, healthy and confirmed: no line is written and the failure is posted,
exit 1. An unhealthy host gets `fleet-deploy-watch --reject <id> <reasons>`,
exit 1.
"""

import json
import os
import re
import subprocess
import sys
import time
import urllib.request

from start_up import convergence_line, main_commit, report_start_up_failure, set_start_up

DEFAULT_CONFIG = "/etc/fleet-converge/health.json"


def run(*argv):
    return subprocess.run(argv, capture_output=True, text=True)


class Unanswered(Exception):
    pass


def deployed_closure(config, uuid):
    """The out path comin built for the generation, or None; Unanswered when
    comin's status does not answer within the configuration's cominTimeout,
    which rejects the generation."""
    timeout = config["cominTimeout"]
    try:
        status = subprocess.run(["comin", "status", "--json"], capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        raise Unanswered(f"comin status did not answer within {timeout} s")
    try:
        state = json.loads(status.stdout)
    except ValueError:
        return None
    for g in (state.get("store") or {}).get("generations") or []:
        if g.get("uuid") == uuid:
            return g.get("out_path") or None
    return None


def newest_closure(path):
    """The closure of the newest activation line. A hold line carries the
    closure a deploy is about to activate, and one appended while comin
    deploys (the deployer then waits for comin) names another system."""
    found = None
    try:
        with open(path) as f:
            for text in f:
                try:
                    line = json.loads(text)
                except ValueError:
                    continue
                closure = line.get("closure") if isinstance(line, dict) else None
                if isinstance(closure, str) and line.get("kind", "activation") == "activation":
                    found = line["closure"]
    except OSError:
        pass
    return found


def answers(probe, timeout):
    """Whether a URL answers, or a repository gives its refs to git, asked as
    comin's fetch asks, with the credential the probe's environment presents."""
    try:
        if isinstance(probe, dict):
            asked = subprocess.run(
                ["git", "ls-remote", "--quiet", "--heads", probe["address"]],
                env={**os.environ, "GIT_TERMINAL_PROMPT": "0", **probe["environment"]},
                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=timeout,
            )
            return asked.returncode == 0
        # Cloudflare, which serves the cache, refuses urllib's own User-Agent.
        request = urllib.request.Request(probe, headers={"User-Agent": "fleet-converge-health"})
        with urllib.request.urlopen(request, timeout=timeout):
            return True
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return False


def settle(config):
    """Wait out the settle period, probing until each probe has answered once;
    the probes that never answered."""
    deadline = time.monotonic() + config["settle"]
    silent = dict(config["probes"])
    while True:
        silent = {name: probe for name, probe in silent.items() if not answers(probe, config["probeTimeout"])}
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            return silent
        time.sleep(min(remaining, config["probeInterval"]) if silent else remaining)


def failed_at_arm(config, watch_id):
    """What fleet-converge-gate found when it armed this watcher; empty without
    a snapshot for this id. The system the host ran is under "running". The
    failed units are under "units" (NixOS), the stopped org.nixos.* jobs and
    their last exit statuses under "jobs" (darwin)."""
    try:
        with open(config["failedAtArm"]) as f:
            snapshot = json.load(f)
    except (OSError, ValueError):
        return {}
    return snapshot if isinstance(snapshot, dict) and snapshot.get("id") == watch_id else {}


def deployment_problem(status, error):
    """Why comin's own verdict on the deployment rejects it, or None for
    `done`, the one status of a deployment whose every step succeeded. An
    activation script can fail, as a secrets install does, with the new
    system running and no unit failed; only comin's verdict shows it.
    switch_problem judges a `failed` one first."""
    if status == "done":
        return None
    if status == "failed":
        return f"comin records the deployment as failed: {error or 'no reason given'} (comin's log names the step)"
    if not status:
        return "comin gave no status for the deployment"
    return f"comin gives the deployment the status {status}, not done"


# What NixOS' switch-to-configuration prints. Its status 4 stands for units
# that failed and for everything in BROKEN, and it replaces the status 2 of a
# failed activation script, so only this output tells them apart. The unit of
# a failed reload stays active with its old configuration.
# checks.x86_64-linux.fleet-converge-health holds these texts against the
# program's source.
BROKEN = re.compile(
    r"Failed to run activate script"
    r"|Failed to reload \S+(: .*)?"
    r"|Unable to list users with logind: .*"
    r"|warning: failed to stat .* for user .*"
    r"|warning: user activation for .* failed"
    r"|Suppressed \d+ messages from comin\.service"
)
UNIT_FAILED = re.compile(r"Failed to (start|restart|stop) (\S+?)(?:: .*)?")
UNITS_FAILED = re.compile(r"warning: the following units failed: (.+)")
# Its ordinary lists of units, whose names may hold any word.
UNITS_LISTED = re.compile(
    r"(?:(?:stopping|reloading|restarting|starting) the following (?:user )?units"
    r"|NOT restarting the following (?:changed|user) units"
    r"|the following new units were started): .*"
)
SUSPICIOUS = re.compile(r"warning:|.*(?:failed|error)", re.IGNORECASE)
# What the switch prints of a user whose manager had closed its bus and was
# ending while /run/user/<uid> still existed: the activation as that user ends
# at its first step, before it read or changed a unit.
USER_ENDING = re.compile(
    r"^reloading user units for (\S+)\.\.\.\n"
    r"Error: Failed to open dbus connection\n"
    r"\n?"
    r"Caused by:\n"
    r" *Failed to connect to socket /run/user/(\d+)/bus: Connection refused\n"
    r"warning: user activation for \1 failed$",
    re.MULTILINE,
)
SUPPRESSED = "a596d6fe7bfa4994828e72309e95d61e"  # journald's message id for a rate limit


def switch_output(closure):
    """The lines the newest switch to `closure` printed, in their order, from
    the journal of this run of comin, and when that switch started (monotonic,
    in us); None when the journal does not show its start. A notice that
    journald left messages of comin out is among them."""
    argv = ["journalctl", "--quiet", "--reverse", "--output=json", "--output-fields=MESSAGE,MESSAGE_ID",
            f"_SYSTEMD_INVOCATION_ID={os.environ.get('INVOCATION_ID', '')}", "+", f"MESSAGE_ID={SUPPRESSED}"]
    lines = []
    try:
        journal = subprocess.Popen(argv, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, errors="replace")
    except OSError:
        return None
    with journal:
        try:
            for text in journal.stdout:
                entry = json.loads(text)
                message = entry.get("MESSAGE") or ""
                if isinstance(message, list):  # a message with control characters
                    message = bytes(message).decode(errors="replace")
                if entry.get("MESSAGE_ID") == SUPPRESSED:
                    lines.append(message)
                    continue
                logged = re.search(r'msg="((?:[^"\\]|\\.)*)"', message)
                if logged is None:
                    continue
                said = re.sub(r"\\(.)", r"\1", logged[1])
                if said.startswith(f"nix: running '{closure}/bin/switch-to-configuration "):
                    return lines[::-1], int(entry["__MONOTONIC_TIMESTAMP"])
                if said.startswith("logs: "):
                    lines.append(said.removeprefix("logs: "))
        except (KeyError, TypeError, ValueError):
            pass
        finally:
            journal.kill()
    return None


def read_switch(lines):
    """The units a switch's output says failed to stop, those it says failed
    otherwise, and the lines that speak of anything else that failed. After
    the list of failed units the program prints nothing but their `systemctl
    status`, which quotes their logs; there only its own texts count."""
    stopping, failed, other = set(), set(), []
    listed = False
    for line in lines:
        if m := UNIT_FAILED.fullmatch(line):
            (stopping if m[1] == "stop" else failed).add(m[2])
        elif m := UNITS_FAILED.fullmatch(line):
            failed.update(m[1].split(", "))
            listed = True
        elif BROKEN.fullmatch(line) or not listed and SUSPICIOUS.match(line) and not UNITS_LISTED.fullmatch(line):
            other.append(line)
    return stopping, failed, other


def without_ended_users(lines, since):
    """The lines without those of a user whose manager was ending in the
    switch and has ended, and the names of these users. The manager is looked
    up here, after the switch: it is gone, or a later login started one, which
    read the release's units. A user whose manager runs on since before the
    switch kept the old units, and those lines stay."""
    ended = []

    def drop(m):
        state = unit_state(f"user@{m[2]}.service")
        gone = state.get("ActiveState") == "inactive"
        anew = state.get("ActiveState") == "active" and at_us(state, "ActiveEnterTimestampMonotonic") > since
        if not (gone or anew):
            return m[0]
        ended.append(m[1])
        return f"reloading user units for {m[1]}..."

    return USER_ENDING.sub(drop, "\n".join(lines)).split("\n"), ended


def unit_state(unit):
    shown = run("systemctl", "show", "-p", "LoadState,ActiveState,Result,ActiveEnterTimestampMonotonic,ExecMainStartTimestampMonotonic", "--", unit)
    return dict(line.split("=", 1) for line in shown.stdout.splitlines() if "=" in line)


def at_us(state, what):
    at = state.get(what) or "0"
    return int(at) if at.isdigit() else 0


def recovered(unit, since, steady):
    """Whether a unit that failed in the switch started at `since` works: it
    became active after that and has been for `steady` seconds, or its last
    run started after that and succeeded, or the release no longer has it. One
    active for longer still runs as the system before had it, since its
    restart failed; one that keeps failing after its start becomes active anew
    each time. A target has no version of its own and is active also when a
    unit it wants failed, so its state says nothing of that unit;
    switch_problem takes it only beside a unit that is named itself."""
    state = unit_state(unit)
    if state.get("LoadState") == "not-found":
        return state.get("ActiveState") == "inactive"
    if state.get("ActiveState") == "active":
        active = at_us(state, "ActiveEnterTimestampMonotonic")
        return unit.endswith(".target") or (active > since and time.monotonic() * 1e6 - active >= steady * 1e6)
    ran = at_us(state, "ExecMainStartTimestampMonotonic") > since
    return state.get("ActiveState") == "inactive" and state.get("Result") == "success" and ran


def not_stopped(unit, since):
    """Whether a unit whose stop failed still runs as it did before the
    switch: neither stopped nor started anew since."""
    state = unit_state(unit)
    if state.get("ActiveState") in ("inactive", "failed"):
        return False
    return state.get("LoadState") == "not-found" or at_us(state, "ActiveEnterTimestampMonotonic") <= since


def switch_problem(config, error, closure, before):
    """Why a switch that comin records as failed rejects the release, or None.
    It is None when units alone failed in it and each works now. The ending
    session of a user is no failure either (without_ended_users). A unit has
    until `recover` seconds from here when it is still starting, waits for
    its automatic restart or is not yet up for `steady` seconds. One that had
    failed when the watcher was armed does not count."""
    refused = deployment_problem("failed", error)
    if config["class"] != "nixos" or closure is None or not re.fullmatch(
        re.escape(f"command {closure}/bin/switch-to-configuration ") + r"\S+ fails with exit status 4", error or ""
    ):
        return refused
    output = switch_output(closure)
    if output is None:
        return f"{refused}; the journal does not show what the switch printed"
    lines, since = output
    lines, ended = without_ended_users(lines, since)
    stopping, failed, other = read_switch(lines)
    if other:
        return f"{refused}; the switch said: {'; '.join(dict.fromkeys(other))}"
    named = stopping | failed
    if all(unit.endswith(".target") for unit in named) and (named or not ended):
        return f"{refused}; the switch names no failed unit" + (f" but {', '.join(sorted(named))}" if named else "")
    left = sorted(unit for unit in stopping if not_stopped(unit, since))
    if left:
        return f"{refused}; their stop failed and they still run as before the switch: {', '.join(left)}"
    known = failed & set(before.get("units") or [])
    judged = waiting = failed - known
    deadline = time.monotonic() + config["recover"]
    while waiting := {unit for unit in waiting if not recovered(unit, since, config["steady"])}:
        if time.monotonic() >= deadline:
            return f"{refused}; not working again: {', '.join(sorted(waiting))}"
        time.sleep(min(config["probeInterval"], max(0, deadline - time.monotonic())))
    said = f"failed in the switch and work again: {', '.join(sorted(judged)) or 'none'}"
    if stopping:
        said += f"; their stop failed and they stopped or started anew since: {', '.join(sorted(stopping))}"
    if known:
        said += f"; left out, since they had failed before: {', '.join(sorted(known))}"
    if ended:
        said += f"; the session of these users was ending in the switch and has ended: {', '.join(ended)}"
    print(f"fleet-converge-health: {config['host']}: {said}")
    return None


def read_inhibitors(system):
    try:
        with open(os.path.join(system, "switch-inhibitors")) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def restart_needed(config, closure, running, before):
    """Why only a restart takes a release that comin records as done while the
    host still runs the system it ran when the watcher was armed, or None.

    comin compares the switch inhibitors of the running system and the
    release, as switch-to-configuration does before a test or a switch. Where
    one that both name differs, comin computes no operation for `test`: it
    activates nothing and records the deployment as done."""
    if config["class"] != "nixos" or running is None or before.get("running") != running:
        return None
    old, new = read_inhibitors(running), read_inhibitors(closure)
    changed = sorted(name for name, value in old.items() if name in new and new[name] != value)
    if not changed:
        return None
    return (
        f"comin activated nothing, because the release changes {', '.join(changed)}, which NixOS lists as a switch inhibitor: "
        f"a component a running system must not be switched to; only a restart takes such a release: as root on {config['host']}, run "
        f"`nix-env -p {config['profile']} --set {closure} && {closure}/bin/switch-to-configuration boot`, then restart it"
    )


def problems(config, closure, silent, before, unanswered=None, done=True):
    found = []
    # The running system first: an activation can write its deploy record and
    # exit 0 without relinking /run/current-system.
    running = os.path.realpath(config["currentSystem"]) if os.path.exists(config["currentSystem"]) else None
    restart = restart_needed(config, closure, running, before) if done and closure not in (None, running) else None
    if unanswered is not None:
        found.append(unanswered)
    elif closure is None:
        found.append("comin reports no out path for the deployed generation")
    elif restart is not None:
        found.append(restart)
    elif running != closure:
        found.append(f"the running system is {running or '(unreadable)'}, not the deployed {closure}")
    if closure is not None and restart is None and newest_closure(config["record"]) != closure:
        found.append("the newest activation line in the deploy record names another closure")
    if config["class"] == "nixos":
        failed = run("systemctl", "--failed", "--no-legend", "--plain")
        units = [line.split()[0] for line in failed.stdout.splitlines() if line.strip()]
        failed_before = set(before.get("units") or [])
        found += [f"failed unit {unit}" for unit in units if unit not in failed_before]
        if run("systemctl", "is-active", "--quiet", config["collector"]).returncode != 0:
            found.append(f"the collector {config['collector']} is not running")
    else:
        jobs = {}
        for line in run("launchctl", "list").stdout.splitlines()[1:]:
            parts = line.split()
            if len(parts) == 3:
                jobs[parts[2]] = parts
        # A running job keeps its last exit status, so only a stopped one
        # counts as failed; one stopped with the status it had at the arm
        # failed before this generation.
        failed_before = before.get("jobs") or {}
        for label, (pid, last, _) in sorted(jobs.items()):
            if label.startswith("org.nixos.") and pid == "-" and last not in ("0", "-") and failed_before.get(label) != last:
                found.append(f"launchd job {label} last exited {last}")
        if jobs.get(config["collector"], ["-"])[0] == "-":
            found.append(f"the collector {config['collector']} is not running")
    for name, probe in sorted(silent.items()):
        found.append(f"the {name} ({probe['address'] if isinstance(probe, dict) else probe}) does not answer")
    return found


def main():
    if len(sys.argv) != 1:
        print("usage: fleet-converge-health (run by comin after a deployment)", file=sys.stderr)
        return 2
    with open(os.environ.get("FLEET_CONVERGE_HEALTH_CONFIG", DEFAULT_CONFIG)) as f:
        config = json.load(f)
    host = config["host"]
    uuid = os.environ.get("COMIN_GENERATION", "")
    deploy = os.environ.get("COMIN_GIT_SHA", "")
    if not uuid:
        print(f"fleet-converge-health: {host}: COMIN_GENERATION is not set", file=sys.stderr)
        return 2
    # The id fleet-converge-gate armed the watcher with.
    watch_id = uuid.replace("-", "")[:12]
    silent = settle(config)
    try:
        closure, unanswered = deployed_closure(config, uuid), None
    except Unanswered as e:
        closure, unanswered = None, str(e)
    before = failed_at_arm(config, watch_id)
    verdict, error = os.environ.get("COMIN_STATUS"), os.environ.get("COMIN_ERROR_MSG")
    if verdict == "failed":
        refused = switch_problem(config, error, closure, before)
    else:
        refused = deployment_problem(verdict, error)
    found = [refused] if refused else []
    found += problems(config, closure, silent, before, unanswered, done=verdict == "done")
    if found:
        reason = "; ".join(found)
        print(f"fleet-converge-health: {host}: generation {uuid} fails: {reason}")
        verdict = run("fleet-deploy-watch", "--reject", watch_id, reason)
        if verdict.returncode != 0:
            print(f"fleet-converge-health: {host}: the watcher refused the rejection: {verdict.stderr.strip()}", file=sys.stderr)
        return 1
    verdict = run("fleet-deploy-watch", "--confirm", watch_id)
    if verdict.returncode != 0:
        print(f"fleet-converge-health: {host}: healthy, but the watcher refused the confirmation: {verdict.stderr.strip()}", file=sys.stderr)
        return 1
    commit = main_commit(os.environ.get("COMIN_GIT_MSG"))
    if config["class"] == "nixos":
        why = set_start_up(config, closure)
        if why is not None:
            print(f"fleet-converge-health: {report_start_up_failure(config, uuid, commit, closure, why)}", file=sys.stderr)
            return 1
    line = convergence_line(config, deploy, commit, closure)
    appended = run("deploy-record-append", "--file", config["record"], json.dumps(line))
    if appended.returncode != 0:
        print(f"fleet-converge-health: {host}: could not append the convergence line: {appended.stderr.strip()}", file=sys.stderr)
        return 1
    print(f"fleet-converge-health: {host}: {closure} is healthy and confirmed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
