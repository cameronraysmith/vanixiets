"""fleet-converge-health: comin's post-deployment command.

Reads COMIN_GENERATION, COMIN_GIT_SHA, COMIN_GIT_MSG, COMIN_STATUS and
COMIN_ERROR_MSG, and its configuration from FLEET_CONVERGE_HEALTH_CONFIG
(default /etc/fleet-converge/health.json). After the settle period, a healthy host
gets `fleet-deploy-watch --confirm <id>` and a convergence line, exit 0; an
unhealthy one gets `fleet-deploy-watch --reject <id> <reasons>`, exit 1.
"""

import json
import os
import re
import subprocess
import sys
import time
import urllib.request

DEFAULT_CONFIG = "/etc/fleet-converge/health.json"
TRAILER = re.compile(r"^Main:[ \t]*(\S+)[ \t]*$", re.MULTILINE)


def run(*argv):
    return subprocess.run(argv, capture_output=True, text=True)


def main_commit(message):
    """The Main: trailer of the deploy commit, or None unless it names one."""
    found = TRAILER.findall((message or "").strip().split("\n\n")[-1])
    return found[0] if len(found) == 1 else None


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


def generation_number(config, closure):
    """N of the <profile>-N-link that comin's profile names, when that
    generation's system is the deployed closure and the running system; a
    profile that still names a generation the watcher rolled back from, or a
    system activated around comin, gives none."""
    profile = config["profile"]
    link = os.readlink(profile) if os.path.islink(profile) else ""
    m = re.fullmatch(re.escape(os.path.basename(profile)) + r"-([0-9]+)-link", os.path.basename(link))
    if not m:
        return None
    system = os.path.realpath(os.path.join(os.path.dirname(profile), link))
    if system == os.path.realpath(closure) == os.path.realpath(config["currentSystem"]):
        return m.group(1)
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


def answers(url, timeout):
    try:
        with urllib.request.urlopen(url, timeout=timeout):
            return True
    except (OSError, ValueError):
        return False


def settle(config):
    """Wait out the settle period, probing until each probe has answered once;
    the probes that never answered."""
    deadline = time.monotonic() + config["settle"]
    silent = dict(config["probes"])
    while True:
        silent = {name: url for name, url in silent.items() if not answers(url, config["probeTimeout"])}
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            return silent
        time.sleep(min(remaining, config["probeInterval"]) if silent else remaining)


def failed_at_arm(config, watch_id):
    """What fleet-converge-gate found failed when it armed this watcher: the
    failed units under "units" (NixOS), the stopped org.nixos.* jobs and
    their last exit statuses under "jobs" (darwin); empty without a snapshot
    for this id."""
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


def problems(config, closure, silent, before, unanswered=None):
    found = []
    # The running system first: an activation can write its deploy record and
    # exit 0 without relinking /run/current-system.
    running = os.path.realpath(config["currentSystem"]) if os.path.exists(config["currentSystem"]) else None
    if unanswered is not None:
        found.append(unanswered)
    elif closure is None:
        found.append("comin reports no out path for the deployed generation")
    elif running != closure:
        found.append(f"the running system is {running or '(unreadable)'}, not the deployed {closure}")
    if closure is not None and newest_closure(config["record"]) != closure:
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
    found += [f"the {name} ({url}) does not answer" for name, url in sorted(silent.items())]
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
    found += problems(config, closure, silent, failed_at_arm(config, watch_id), unanswered)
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
    line = {"host": host, "kind": "converged", "converged": deploy, "commit": main_commit(os.environ.get("COMIN_GIT_MSG")),
            "closure": closure}
    generation = generation_number(config, closure)
    if generation is not None:
        line["generation"] = generation
    appended = run("deploy-record-append", "--file", config["record"], json.dumps(line))
    if appended.returncode != 0:
        print(f"fleet-converge-health: {host}: could not append the convergence line: {appended.stderr.strip()}", file=sys.stderr)
        return 1
    print(f"fleet-converge-health: {host}: {closure} is healthy and confirmed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
