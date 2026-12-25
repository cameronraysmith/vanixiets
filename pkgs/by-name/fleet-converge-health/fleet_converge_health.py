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
    """What fleet-converge-gate found when it armed this watcher: the system
    the host ran under "running", the failed units under "units" (NixOS), the
    stopped org.nixos.* jobs and their last exit statuses under "jobs"
    (darwin); empty without a snapshot for this id."""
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
    system running and no unit failed; only comin's verdict shows it."""
    if status == "done":
        return None
    if status == "failed":
        return f"comin records the deployment as failed: {error or 'no reason given'} (comin's log names the step)"
    if not status:
        return "comin gave no status for the deployment"
    return f"comin gives the deployment the status {status}, not done"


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
    release, as switch-to-configuration does before a test or a switch, and
    where one that both name differs it computes no operation for `test`: it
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
    refused = deployment_problem(os.environ.get("COMIN_STATUS"), os.environ.get("COMIN_ERROR_MSG"))
    found = [refused] if refused else []
    found += problems(config, closure, silent, failed_at_arm(config, watch_id), unanswered, done=refused is None)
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
