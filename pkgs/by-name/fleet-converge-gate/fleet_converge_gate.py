"""fleet-converge-gate: decide whether comin may deploy the pending generation.

Run by comin's post-build command and by a timer on a converging host. It
accepts the generation (arms the rollback watcher, then confirms that
generation to comin by its id) only when no refusal rule applies, and otherwise
leaves it pending. The decision is the pure function `decide` over the deploy
record's lines, the generation's commits and trailers, and the host's facts;
everything else gathers those inputs or acts on the result.

comin runs its post-build command while it holds its builder's lock, which
`comin status` also takes, and submits the built generation for deployment
only after the command returns. So run with COMIN_PHASE=build
the gate judges nothing: after a build that did not fail it writes the
generation's id (and on darwin the memory pressure and swap-outs after the
evaluation) to the hand-off file `afterBuild`, starts its own systemd unit
or launchd job without waiting for it, and exits 0. That run reads and
removes the hand-off file and reads `comin status` until the generation is
submitted, or shown as the one already deployed, for at most `submitWait`
seconds, then judges whatever is pending, as the timer's run would. Every
`comin status` call has a timeout, so a comin that holds its lock cannot
hang the gate.

On a Mac every run first returns a host that restarted before its release was
confirmed (return_after_restart). Then it ends a watcher this gate left behind for a release comin never
took (end_leftover_watcher), then finishes a confirmation that was interrupted
between the watcher's accepted verdict and the convergence line
(finish_confirmation).

Modes:
  fleet-converge-gate              finish an interrupted confirmation, then
                                   judge the pending generation on this host
  fleet-converge-gate --judge F    decide over the fixture F (JSON: config,
                                   facts, generation, now, record path, and
                                   optionally a git repository standing in
                                   for comin's, with which the key file is
                                   read too), append the decision's lines
                                   to that record and print the decision as
                                   JSON; and, as the gate does, keep the
                                   refusal file and post, when the fixture's
                                   config names them; touches nothing else

The configuration is FLEET_CONVERGE_GATE_CONFIG, default
/etc/fleet-converge/gate.json, rendered from
flake.lib.fleetConvergence.gateConfigOf. Its keys cominCommand and
watchCommand replace comin and the watcher, for
checks.x86_64-linux.fleet-converge-gate only.

A refusal of one generation is kept in the file `refusal`, which outlives a
reboot, and posted once it has lasted `refusalPostAfter` seconds, or at once
when no later run can accept it, through the ntfy client the file `post`
names; an accepted generation removes the file,
and an observe-only host keeps none and posts nothing.

On the build service's host the gate asks nixbot last (nixbot_refusal): only
for a generation that every other rule accepts does it run that system's
`switch-to-configuration dry-activate` as root, and read nixbot's metrics after
it. That run holds the switch's own lock, at which a deploy's activation would
fail, so it happens under the deploy record's lock: a deploy sets its hold
first, and waits.

While a generation waits, its first refusal and since when stand in the
textfile `waitingMetric` as one series, and in no other case is there a file.

The timer and the launchd job start the gate every minute. Such a start ends
at once (rests) unless a generation waited when the gate last judged, or
`idleInterval` seconds have passed since.
"""

import fcntl
import http.client
import json
import os
import pwd
import re
import subprocess
import sys
import time
import urllib.request
from datetime import datetime, timezone

from comin_api import COMIN_API
from comin_idle_wait import WATCHERS, ending, running_watchers
from start_up import convergence_line, read_bounded, report_start_up_failure, send_post, set_start_up
from waiting_values import WAITING

DEFAULT_CONFIG = "/etc/fleet-converge/gate.json"
# The gate's own unit (NixOS) and launchd job (darwin), as
# modules/system/fleet-convergence.nix declares them.
START_COMMAND = {
    "nixos": ["systemctl", "start", "--no-block", "fleet-converge-gate.service"],
    "darwin": ["launchctl", "kickstart", "system/org.nixos.fleet-converge-gate"],
}
# How often the run after a build reads whether comin submitted the generation.
SUBMIT_POLL = 0.5
# The longest a comin call made under the record's lock may take.
COMIN_TIMEOUT = 5
# comin's socket, which its own commands name too, and the call that confirms
# one generation by its id. `comin confirmation accept` takes no id: it
# confirms whatever is pending when it asks.
COMIN_SOCKET = "/run/comin-grpc.sock"
CONFIRM = ["grpcurl", "-plaintext", "-unix", "-import-path", COMIN_API, "-proto", "services.proto", "-d"]
# Where comin's repository holds the source's branches. One fetch brings them
# all, so the release's Main: commit and its proposal, which are there before
# the release is made, arrive with it. A branch deleted at the source stays.
MAIN = "refs/remotes/origin/main"
PROPOSED = "refs/remotes/origin/deploy-proposed"
COMIN_FAILURES = (subprocess.CalledProcessError, subprocess.TimeoutExpired, ValueError, AttributeError)
# The keys each deploy record line kind carries: (required, optional).
KINDS = {
    "activation": ({"host", "closure", "ts"}, {"kind", "previous_closure", "generation"}),
    "hold": ({"host", "kind", "hold", "by", "commit", "until", "ts"}, {"session", "closure"}),
    "release": ({"host", "kind", "release", "by", "ts"}, {"steering"}),
    "converged": ({"host", "kind", "converged", "commit", "closure", "ts"}, {"generation", "activated"}),
    "rejected": ({"host", "kind", "rejected", "commit", "reason", "ts"}, set()),
    "waiting": ({"host", "kind", "waiting", "commit", "ts"}, set()),
}
# Every word the gate refuses with. flake.lib.fleetConvergence.waitCodes lists
# the same ones for those who show them.
CODES = (
    "record", "trailer", "observe-only", "deploying", "hold", "watcher", "activating", "rejected",
    "unproven", "other-files", "off-main", "unproposed", "backward", "needs-push",
    "machine-key-unknown", "machine-key", "laptop-active", "laptop-battery", "no-session",
    "nixbot-unknown", "nixbot-step", "nixbot-busy", "no-watcher",
)
# The refusals from whose first one the time limit of nixbot-busy runs.
NIXBOT_WORK_CODES = {"nixbot-step", "nixbot-busy"}
WAITING_SERIES = "vanixiets_converge_waiting_since_timestamp_seconds"

TRAILER = re.compile(r"^([A-Za-z-]+):[ \t]*(.*?)[ \t]*$")


class Unreadable(Exception):
    pass


def parse_ts(value):
    if not isinstance(value, str):
        raise ValueError(f"timestamp {value!r} is not a string")
    return datetime.fromisoformat(value.replace("Z", "+00:00")).astimezone(timezone.utc)


def format_ts(moment):
    return moment.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.") + f"{moment.microsecond // 1000:03d}Z"


def kind_of(line):
    """The line's kind, or None when its key set is not one of KINDS."""
    kind = line.get("kind", "activation")
    if kind not in KINDS:
        return None
    required, optional = KINDS[kind]
    keys = set(line)
    if not required <= keys or not keys <= required | optional:
        return None
    if kind == "waiting" and line["waiting"] not in WAITING:
        return None
    return kind


def read_record(texts):
    """Parse deploy record lines into (kind, line, ts) triples, oldest first."""
    entries = []
    for number, text in enumerate(texts, 1):
        if not text.strip():
            continue
        try:
            line = json.loads(text)
        except json.JSONDecodeError:
            raise Unreadable(f"line {number} is not JSON: {text.strip()[:200]}")
        kind = kind_of(line) if isinstance(line, dict) else None
        if kind is None:
            raise Unreadable(f"line {number} has an unknown kind or invalid fields: {text.strip()[:200]}")
        try:
            ts = parse_ts(line["ts"])
            if kind == "hold":
                parse_ts(line["until"])
        except ValueError as e:
            raise Unreadable(f"line {number}: {e}")
        entries.append((kind, line, ts))
    return entries


def trailers(message):
    """The trailer block of a commit message: name -> list of values."""
    paragraphs = [p for p in (message or "").strip().split("\n\n") if p.strip()]
    found = {}
    if len(paragraphs) < 2:
        return found
    for text in paragraphs[-1].splitlines():
        m = TRAILER.match(text)
        if m:
            found.setdefault(m.group(1).lower(), []).append(m.group(2))
    return found


def main_of(message):
    """The Main: commit a deploy commit names, or None unless it names one."""
    mains = trailers(message).get("main", [])
    return mains[0] if len(mains) == 1 else None


def active_hold(entries, now):
    """The newest hold neither released nor expired. An older hold can stand
    after a newer one was released: a session's kept for its work, and the
    one of a deploy that came after it."""
    released = {}
    for kind, line, ts in reversed(entries):
        if kind == "release":
            released.setdefault(line["release"], ts)
        elif kind == "hold" and parse_ts(line["until"]) > now:
            ended = released.get(line["hold"])
            if ended is None or ended < ts:
                return line
    return None


def attributed_commit(entries):
    """The newest commit a convergence line, or a hold whose deploy activated,
    attributes to the host.

    A hold counts only when an activation line after it names the closure the
    hold carries: a deploy that never activated, whether it released its hold
    or died holding it, did not put its commit on the host.
    """
    for i in range(len(entries) - 1, -1, -1):
        kind, line, _ = entries[i]
        if kind == "converged":
            return line["commit"]
        if kind == "hold" and "closure" in line and any(
            later_kind == "activation" and later["closure"] == line["closure"]
            for later_kind, later, _ in entries[i + 1:]
        ):
            return line["commit"]
    return None


def decide(config, facts, generation, entries_or_error, now):
    """The gate's decision.

    config      host, laptop, observeOnly, nixbotMetrics, buildNeeds and
                nixbotBusyLimit (None for no limit) where that is set,
                idleSeconds (None where a laptop in use takes a release),
                keyFile and keyJson
    facts       deploying (bool), watchers (the rollback watchers that run,
                other than this generation's own, or None when they cannot be
                read), watchersUnread (why not), activating (whether a system
                is being activated), idleSeconds (number or None), onAC (bool
                or None), withoutSession (the users of sessionUsers with no
                desktop session, on darwin), nixbot (what ask_nixbot read, once
                it has), nixbotSince (when the generation was first refused for
                nixbot's work, or None), headMain (sha or None),
                descends ({sha: bool}: whether the generation's Main: commit
                descends from or equals sha), heldKeys (the public halves of
                the identities in the host's key file, or None when they cannot
                be derived), namedKeys (the machine keys the Main: commit names
                for the host, or None when its file cannot be shown),
                ownFiles, onMain and proposed (whether the release has exactly
                the Main: commit's files, and whether that commit is on main
                and on deploy-proposed as comin last fetched them, each None
                when it cannot be read), and,
                after an evaluation on darwin, pressureLevel and swapouts
    generation  {uuid, deploy, message} or None when nothing is pending
    entries     read_record's result, or an Unreadable

    Returns {accept, refusals: [[code, text]], append: [line], log: [text],
    watchers: [name], those that caused a refusal}.
    The first refusal is the reason reported; `append` holds a waiting line
    for each thing only a person can give the host that the commit waits for,
    written the first time the commit waits for it. With
    nothing pending the decision logs nothing.
    """
    host = config["host"]
    result = {"accept": False, "refusals": [], "append": [], "log": [], "watchers": []}
    refuse = lambda code, text: result["refusals"].append([code, text])  # noqa: E731

    def wait(value):
        if not any(kind == "waiting" and line["waiting"] == value and line["commit"] == main for kind, line, _ in entries):
            result["append"].append({"host": host, "kind": "waiting", "waiting": value, "commit": main})

    if generation is None:
        return result
    main = main_of(generation.get("message"))
    deploy = generation["deploy"]
    label = f"{host} generation {generation['uuid']} ({deploy[:12]}, main {(main or '?')[:12]})"
    if "pressureLevel" in facts or "swapouts" in facts:
        result["log"].append(
            f"fleet-converge-gate: {label} evaluated: memory pressure level "
            f"{facts.get('pressureLevel', 'unknown')}, swap-outs {facts.get('swapouts', 'unknown')}"
        )

    if isinstance(entries_or_error, Unreadable):
        refuse("record", f"the deploy record is unreadable: {entries_or_error}")
    elif main is None:
        refuse("trailer", "the release commit does not have exactly one Main: trailer")
    else:
        entries = entries_or_error
        if config.get("observeOnly"):
            refuse("observe-only", "the host is observe-only")
        if facts.get("deploying"):
            refuse("deploying", "comin reports a deployment in progress")
        hold = active_hold(entries, now)
        if hold is not None:
            refuse("hold", f"held by {hold['by']} at commit {hold['commit'][:12]} until {hold['until']}")
        # Another deploy or convergence is not settled: its watcher may still
        # be returning the host, and comin can read idle meanwhile.
        watchers = facts.get("watchers")
        if watchers is None:
            refuse("watcher", f"could not determine whether a rollback watcher is running: {facts.get('watchersUnread')}")
        elif watchers:
            result["watchers"] = watchers
            refuse("watcher", f"the rollback watcher {', '.join(watchers)} runs")
        # An activation that has not relinked the running system yet would have
        # the watcher return the host to the system before it.
        if facts.get("activating"):
            refuse("activating", "another activation runs on the host")
        if any(kind == "rejected" and line["commit"] == main for kind, line, _ in entries):
            refuse("rejected", f"main {main[:12]} was rejected on this host")
        # comin builds only what a listed key signed, so an unsigned commit
        # never comes here. The signature says who released, not what: these
        # say that the release is a proposed commit of main and nothing else.
        # A branch comin has not fetched yet looks like one without the
        # commit, so none is recorded as rejected. Nor are other files: a
        # rejected line names the Main: commit, which is a good one and may
        # be released again.
        proofs = {
            "other-files": ("ownFiles", "has the same files as the release", f"the files in release {deploy[:12]} differ from those in its main commit {main[:12]}"),
            "off-main": ("onMain", "is on main", f"{main[:12]} is not on main as last fetched"),
            "unproposed": ("proposed", "is on deploy-proposed", f"{main[:12]} is not on deploy-proposed as last fetched"),
        }
        unread = [claim for name, claim, _ in proofs.values() if facts.get(name) is None]
        if unread:
            refuse("unproven", f"could not verify in comin's repository that main {main[:12]} {', '.join(unread)}")
        for code, (name, _, text) in proofs.items():
            if facts.get(name) is False:
                refuse(code, text)
        attributed = attributed_commit(entries)
        if attributed is None:
            if main != facts.get("headMain"):
                refuse("backward", f"no commit is recorded as deployed on this host, and main {main[:12]} is not the one released at the head of deploy")
        elif facts.get("descends", {}).get(attributed) is not True:
            refuse("backward", f"main {main[:12]} does not descend from {attributed[:12]}, the newest commit recorded as deployed on this host")
        # A host with no attributed commit has no base for comin's ancestry check
        # or the backward rule (a reinstall empties both), so it waits until a
        # push attributes one; an activation alone, which a reinstall also
        # writes, ends no such wait.
        # This wait is recorded before the machine key's on purpose: the alert
        # rules read a host's newest waiting line, and a push ends this one only.
        if attributed is None:
            refuse("needs-push", f"no commit is recorded as deployed on {host}; only a push deploy to it records one")
            wait("needs-push")
        # The commit's secrets open with the machine key it names. Any identity
        # counts: a replaced key stands before the earlier one, and either may
        # be the one a head names. fleet-deploy-request refuses by the same
        # rule, so a push does not end this wait, and no record line does.
        # That the secrets at a commit are encrypted to the keys its key.json
        # names is held by checks.x86_64-linux.sops-correspondence; without that
        # check the file is only a claim.
        held, named = facts.get("heldKeys"), facts.get("namedKeys")
        if held is None:
            refuse("machine-key-unknown", f"the public keys of the age identities in {config['keyFile']} could not be derived")
        elif named is None:
            refuse("machine-key-unknown", f"could not read the machine keys in {config['keyJson']} at main {main[:12]} from comin's repository")
        elif not set(held) & set(named):
            short = lambda keys: ", ".join(k[:16] + "…" for k in keys) or "none"  # noqa: E731
            refuse("machine-key", f"main {main[:12]} expects machine key {short(named)} on {host}, whose key file has {short(held)}")
            wait("machine-key")
        if config.get("laptop"):
            idle, on_ac = facts.get("idleSeconds"), facts.get("onAC")
            if config["idleSeconds"] is not None and (idle is None or idle < config["idleSeconds"]):
                refuse("laptop-active", "the console's idle time could not be read" if idle is None else f"the console was last used {idle:.0f} s ago; lock the screen, or leave it idle for {config['idleSeconds']} s")
            if on_ac is not True:
                refuse("laptop-battery", "the host is not on AC power" if on_ac is False else "whether the host is on AC power could not be read")
        if facts.get("withoutSession"):
            refuse("no-session", f"{', '.join(facts['withoutSession'])} must be logged in at the desktop, because their home configuration cannot be activated without a desktop session")
        # Last, since its answer comes from a program of the new system.
        if config.get("nixbotMetrics") and not result["refusals"]:
            refusal = nixbot_refusal(config, facts.get("nixbot"), facts.get("nixbotSince"), now)
            if refusal is not None:
                refuse(*refusal)

    if result["refusals"]:
        code, text = result["refusals"][0]
        others = [c for c, _ in result["refusals"][1:]]
        also = f" (and {len(others)} more: {', '.join(others)})" if others else ""
        result["log"].append(f"fleet-converge-gate: {label} refused: {code}: {text}{also}")
    else:
        result["accept"] = True
        result["log"].append(f"fleet-converge-gate: {label} accepted")
    return result


def run(*args, check=True, timeout=None):
    return subprocess.run(args, check=check, capture_output=True, text=True, timeout=timeout)


def read_metrics(url):
    """The text of the metrics endpoint, or None when it does not answer."""
    try:
        with urllib.request.urlopen(url, timeout=10) as response:
            return response.read().decode()
    except (OSError, http.client.HTTPException, ValueError):
        return None


def ask_nixbot(config, system):
    """What the switch to `system` would touch and then nixbot's metrics:
    {output, why, metrics}, where `why` says why the dry activation failed. It
    skips the switch's sync of the store, which waits for every running
    build's writes."""
    if system is None:
        why, output = "comin reports no system path for this generation", ""
    else:
        why, output = read_bounded(
            [f"{system}/bin/switch-to-configuration", "dry-activate"],
            time.monotonic() + config["dryActivateTimeout"], 10, {**os.environ, "NIXOS_NO_SYNC": "1"})
    return {"output": output, "why": why, "metrics": read_metrics(config["nixbotMetrics"])}


# The work items that are a step, by their kind in nixbot's work queue. Of the
# others, `change` and `rerun` build, `deliver` and `report` tell the forge,
# `refresh-schedules` reads a repository's schedules; each goes on after a
# restart.
STEP_KINDS = {"effect", "effects", "event-restart", "scheduled"}
SAMPLE = re.compile(r"(nixbot_builds|nixbot_effects|nixbot_work_queue)\{(.*)\} (\S+)")


def nixbot_work(metrics):
    """Whether a step is pending or running and how many builds run, or None
    when one of the three metrics is missing or unreadable. nixbot always
    writes a metric's TYPE line, and a sample only for a status that something
    has."""
    step, builds = False, 0
    missing = {"nixbot_builds", "nixbot_effects", "nixbot_work_queue"}
    try:
        for line in metrics.splitlines():
            if line.startswith("# TYPE "):
                missing.discard(line.split()[2])
            sample = SAMPLE.fullmatch(line)
            if sample is None:
                continue
            name, labels, count = sample.group(1), dict(re.findall(r'(\w+)="([^"]*)"', sample.group(2))), int(float(sample.group(3)))
            if name == "nixbot_builds":
                builds += count if labels["status"] in ("evaluating", "building") else 0
            elif labels["status"] in ("pending", "running") and (name == "nixbot_effects" or labels["kind"] in STEP_KINDS):
                step = step or count > 0
    except (ValueError, KeyError):
        return None
    return None if missing else (step, builds)


# What a dry activation prints of itself. switch-to-configuration names the
# units it would touch; sops-install-secrets, run as a unit, names one a line.
WOULD_ACTIVATE = "would activate the configuration..."
WOULD_TOUCH = re.compile(r"would (?:(?:stop|reload|restart|start) the following units: (.+)|(?:restart|reload) (\S+\.[a-z]+))")
# The lines of switch-to-configuration, sops-install-secrets and
# update-users-groups.pl that touch no system unit.
WOULD_NOT_TOUCH = re.compile(
    r"would (?:activate the configuration\.\.\."
    r"|NOT stop the following changed units: .+"
    r"|(?:stop|NOT restart|reload|restart|start) the following user units: .+"
    r"|restart systemd"
    r"|stop swap device: .+"
    r"|(?:add|modify|remove) (?:rendered )?secrets?: .+"
    r"|(?:revive|remove) (?:group|user) .+)"
)


def touched_needs(output, needs):
    """What of `needs` the switch would touch by its dry activation's output,
    and every line of it that may hide such a unit."""
    lines = output.splitlines()
    touched = []
    for line in lines:
        if not line.startswith("would "):
            continue
        named = WOULD_TOUCH.fullmatch(line)
        if named is not None:
            touched += [unit for unit in (named.group(1) or named.group(2)).split(", ") if unit in needs]
        elif WOULD_NOT_TOUCH.fullmatch(line) is None:
            touched.append(f"something unknown ({line[:200]})")
    if WOULD_ACTIVATE not in lines:
        touched.append("something unknown (its dry activation is cut short)")
    return list(dict.fromkeys(touched))


def nixbot_refusal(config, asked, since, now):
    """Why nixbot's work holds the release, as (code, text), or None. nixbot
    takes a build up again that a restart cut off, but no step of a push. So a
    step holds every release, and a running build only one that touches what
    builds need, until nixbotBusyLimit seconds after `since`."""
    if asked is None:
        return "nixbot-unknown", "nixbot was not asked"
    work = None if asked["metrics"] is None else nixbot_work(asked["metrics"])
    if work is None:
        return "nixbot-unknown", "nixbot's metrics could not be read, or lack its builds, effects or work queue"
    step, builds = work
    if step:
        return "nixbot-step", "nixbot has a step, such as a publication, pending or running"
    if asked["why"] is not None:
        return "nixbot-unknown", f"what the switch would restart is not known: {asked['why']}"
    touched = touched_needs(asked["output"], config["buildNeeds"])
    limit = config["nixbotBusyLimit"]
    if not touched or not builds:
        return None
    if limit is not None and since is not None and (now - parse_ts(since)).total_seconds() >= limit:
        return None
    return "nixbot-busy", f"nixbot runs {builds} builds, and the switch would touch {', '.join(touched)}"


def idle_seconds(darwin):
    """Seconds since the console was last used; None when unknown. Without
    bound while nobody can be using it: no session on the seat, a locked one,
    or the login screen, neither of which has to set logind's idle hint."""
    try:
        if darwin:
            out = run("ioreg", "-c", "IOHIDSystem", "-d", "4").stdout
            m = re.search(r'"HIDIdleTime" = (\d+)', out)
            return int(m.group(1)) / 1e9 if m else None
        session = run("loginctl", "show-seat", "seat0", "-p", "ActiveSession", "--value", check=False).stdout.strip()
        if not session:
            return float("inf")
        props = dict(
            p.split("=", 1)
            for p in run(
                "loginctl", "show-session", session,
                "-p", "IdleHint", "-p", "IdleSinceHintMonotonic", "-p", "LockedHint", "-p", "Class",
            ).stdout.split()
            if "=" in p
        )
        if props.get("LockedHint") == "yes" or props.get("Class") == "greeter":
            return float("inf")
        if props.get("IdleHint") != "yes":
            return 0.0
        since = int(props["IdleSinceHintMonotonic"]) / 1e6
        with open("/proc/uptime") as f:
            return float(f.read().split()[0]) - since
    except (OSError, subprocess.CalledProcessError, KeyError, ValueError):
        return None


def has_session(user):
    """Whether the user has a desktop session on this Mac, also one behind
    another user's."""
    try:
        return run("launchctl", "print", f"gui/{pwd.getpwnam(user).pw_uid}", check=False).returncode == 0
    except (OSError, KeyError):
        return False


def on_ac(darwin):
    try:
        if darwin:
            return "'AC Power'" in run("pmset", "-g", "ps").stdout
        base = "/sys/class/power_supply"
        mains = []
        for name in os.listdir(base):
            with open(f"{base}/{name}/type") as f:
                if f.read().strip() == "Mains":
                    with open(f"{base}/{name}/online") as g:
                        mains.append(g.read().strip() == "1")
        return any(mains) if mains else None
    except (OSError, subprocess.CalledProcessError):
        return None


def memory_facts():
    """Memory pressure level and swap-out count on darwin, after an evaluation."""
    facts = {}
    try:
        facts["pressureLevel"] = int(run("sysctl", "-n", "kern.memorystatus_vm_pressure_level").stdout.strip())
    except (OSError, subprocess.CalledProcessError, ValueError):
        pass
    try:
        m = re.search(r"^Swapouts:\s+(\d+)\.?$", run("vm_stat").stdout, re.MULTILINE)
        if m:
            facts["swapouts"] = int(m.group(1))
    except (OSError, subprocess.CalledProcessError):
        pass
    return facts


def comin_state(config, timeout=COMIN_TIMEOUT):
    return json.loads(run(config.get("cominCommand", "comin"), "status", "--json", timeout=timeout).stdout)


def pending_generation(state):
    uuid = (state.get("deploy_confirmer") or {}).get("submitted") or ""
    if not uuid:
        return None
    for g in (state.get("store") or {}).get("generations") or []:
        if g.get("uuid") == uuid:
            git = (g.get("source") or {}).get("git") or {}
            return {"uuid": uuid, "deploy": git.get("selected_commit_id", ""), "message": git.get("selected_commit_msg", "")}
    return {"uuid": uuid, "deploy": "", "message": ""}


def proven_facts(git, deploy, main):
    """Whether the release `deploy` has exactly the files of its Main: commit
    `main`, and whether that commit is on main and on the line of
    deploy-proposed, each None when the repository cannot tell. The line is
    read without main's own commits, whose messages anyone who lands one
    writes."""
    trees = [git("rev-parse", "--verify", "--quiet", f"{commit}^{{tree}}") for commit in (deploy, main)]
    on_main = git("merge-base", "--is-ancestor", main, MAIN).returncode
    proposals = git("log", "--first-parent", "-z", "--format=%B", PROPOSED, "--not", MAIN)
    return {
        "ownFiles": trees[0].stdout == trees[1].stdout if all(t.returncode == 0 for t in trees) else None,
        "onMain": {0: True, 1: False}.get(on_main),
        "proposed": any(main_of(m) == main for m in proposals.stdout.split("\0")) if proposals.returncode == 0 else None,
    }


def repository_facts(repo, deploy, main, entries, key_json):
    """What the git repository `repo` tells about the release `deploy` and its
    Main: commit `main`: what proven_facts reads, the machine keys its file
    `key_json` names, None when that cannot be shown, and whether it descends
    from the host's attributed commit."""
    git = lambda *a: run("git", "-C", repo, *a, check=False)  # noqa: E731
    shown = git("show", f"{main}:{key_json}")
    try:
        named = sorted({entry["publickey"] for entry in json.loads(shown.stdout)}) if shown.returncode == 0 else None
    except (ValueError, KeyError, TypeError):
        named = None
    facts = {"namedKeys": named}
    facts.update(proven_facts(git, deploy, main))
    if isinstance(entries, Unreadable):
        return facts
    attributed = attributed_commit(entries)
    if attributed:
        facts["descends"] = {attributed: git("merge-base", "--is-ancestor", attributed, main).returncode == 0}
    return facts


def held_keys(key_file):
    """The public halves of the identities in the host's key file: none when
    there is no file, None when they cannot be derived. What age-keygen says of
    a file it cannot parse may quote an identity, so it is never written."""
    try:
        os.stat(key_file)
        return run("age-keygen", "-y", key_file, timeout=COMIN_TIMEOUT).stdout.split()
    except FileNotFoundError as e:
        return [] if e.filename == key_file else None
    except (OSError, subprocess.CalledProcessError, subprocess.TimeoutExpired):
        return None


def watch_id_of(uuid):
    """The watcher's id for a generation, which fleet-converge-health derives
    from COMIN_GENERATION in the same way."""
    return uuid.replace("-", "")[:12]


def watchers_now():
    """The rollback watchers that run, by unit (NixOS) or job (darwin) name,
    read as a deploy's comin wait reads them, and None; or None and why they
    cannot be read. The unit's PATH has no sh."""
    try:
        read = run("/bin/sh", "-c", WATCHERS, check=False, timeout=COMIN_TIMEOUT)
    except (OSError, subprocess.TimeoutExpired) as e:
        return None, str(e)
    watchers = running_watchers(read.stdout.splitlines()) if read.returncode == 0 else None
    if watchers is None:
        return None, " ".join((read.stderr or read.stdout).split())[-300:] or f"exit status {read.returncode}, no output"
    return watchers, None


def activation_runs(config):
    """Whether switch-to-configuration holds its lock. Taking the lock even for
    an instant fails an activation that starts just then, so this is asked only
    where the answer decides."""
    try:
        with open(config["activationLock"]) as lock:
            fcntl.flock(lock, fcntl.LOCK_SH | fcntl.LOCK_NB)
    except FileNotFoundError:
        return False
    except BlockingIOError:
        return True
    return False


def own_watcher(config, watch_id, watchers):
    """Which of the running watchers watches `watch_id`, or None. darwin runs
    every watcher as one job, whose file `watching` holds the id."""
    unit = f"fleet-deploy-watch-{watch_id}"
    if unit in watchers:
        return unit
    if len(watchers) == 1 and "/" in watchers[0]:
        try:
            with open(os.path.join(config["verdicts"], "watching")) as f:
                return watchers[0] if f.read().strip() == watch_id else None
        except OSError:
            pass
    return None


def host_facts(config, state, generation, entries, measured):
    darwin = sys.platform == "darwin"
    repo = (state.get("builder") or {}).get("repository_path") or ""
    facts = {"deploying": bool((state.get("deployer") or {}).get("is_deploying"))}
    watchers, unread = watchers_now()
    if watchers is None:
        facts["watchersUnread"] = unread
    else:
        own = own_watcher(config, watch_id_of(generation["uuid"]), watchers)
        facts["watchers"] = [w for w in watchers if w != own]
    main = main_of(generation.get("message"))
    if main and repo:
        facts.update(repository_facts(repo, generation["deploy"], main, entries, config["keyJson"]))
    facts["heldKeys"] = held_keys(config["keyFile"])
    # The newest head of the followed branch comin fetched, from its one remote.
    status = (state.get("fetcher") or {}).get("git_repository_status") or {}
    remotes = status.get("remotes") or []
    if len(remotes) == 1:
        facts["headMain"] = main_of((remotes[0].get("main") or {}).get("commit_msg"))
    if config.get("laptop"):
        if config["idleSeconds"] is not None:
            facts["idleSeconds"] = idle_seconds(darwin)
        facts["onAC"] = on_ac(darwin)
    if config.get("sessionUsers"):
        facts["withoutSession"] = [user for user in config["sessionUsers"] if not has_session(user)]
    # On darwin, what the run in comin's post-build command measured.
    facts.update(measured)
    return facts


def log(config, lines):
    for text in lines:
        print(text)
    path = config.get("log")
    if path and lines:
        try:
            with open(path, "a") as f:
                for text in lines:
                    f.write(f"{format_ts(datetime.now(timezone.utc))} {text}\n")
        except OSError as e:
            print(f"fleet-converge-gate: cannot write {path}: {e}", file=sys.stderr)


def log_once(config, text):
    """log, unless the log file already says it."""
    try:
        with open(config["log"]) as f:
            if any(text in line for line in f):
                return
    except FileNotFoundError:
        pass
    log(config, [text])


def read_lines(path):
    try:
        with open(path) as f:
            return f.read().splitlines()
    except FileNotFoundError:
        return []


def judge_fixture(path):
    with open(path) as f:
        fixture = json.load(f)
    record = fixture["record"]
    now = parse_ts(fixture["now"])
    try:
        entries = read_record(read_lines(record))
    except Unreadable as e:
        entries = e
    facts = fixture["facts"]
    main = main_of((fixture.get("generation") or {}).get("message"))
    if main and fixture.get("repository"):
        config = fixture["config"]
        facts = {**facts, **repository_facts(fixture["repository"], fixture["generation"]["deploy"], main, entries, config["keyJson"]), "heldKeys": held_keys(config["keyFile"])}
    facts = {**facts, "nixbotSince": nixbot_since(fixture["config"], fixture.get("generation"))}
    result = decide(fixture["config"], facts, fixture.get("generation"), entries, now)
    with open(record, "a") as f:
        for line in result["append"]:
            f.write(json.dumps({**line, "ts": format_ts(now)}) + "\n")
    track_refusal(fixture["config"], fixture.get("generation"), result, now)
    track_waiting(fixture["config"], fixture.get("generation"), result, now)
    print(json.dumps(result))
    return 0


# What a person does about a lasting refusal, by its code.
REFUSAL_HINTS = {
    "hold": "The deployment proceeds once the hold expires. To release the hold earlier, follow \"End a hold\" in releasing.md as root on {host}.",
    "watcher": "The deployment proceeds once no rollback watcher is running.",
    "activating": "The deployment proceeds once that activation has finished.",
    "unproven": "{host} retries every minute. If this persists, check `comin status` and the branches origin/main and origin/deploy-proposed in comin's repository on {host}.",
    "off-main": "{host} retries every minute. If this persists after comin's next fetch, find out who signed the release, and release a commit that is on main.",
    "unproposed": "{host} retries every minute. If this persists after comin's next fetch, check whether the commit was built and proposed, and release one that was.",
    "other-files": "Retrying cannot fix this. Find out how the release was made before you sign another; the next release replaces it.",
    "needs-push": "Run `just host update-ask {host}` once. This push deploy records the deployed commit, and {host} then follows releases.",
    "machine-key": "If the machine key was replaced on purpose, run `just host update-ask {host}` with a root key plugged in to install the key the release expects; "
                   "otherwise find out who changed {key_json}.",
    "machine-key-unknown": "Run `age-keygen -y {key_file} >/dev/null` as root on {host} to check the key file, and check {key_json} on main.",
    "no-watcher": "{host} retries every minute and deploys nothing without the watcher, which rolls back a failed release. "
                  "The watcher's own error is just before this entry in the log on a Mac, and in `journalctl -u fleet-converge-gate` on a server.",
    "nixbot-step": "The switch could interrupt the step, and nixbot would not resume it. The deployment proceeds once no step is pending or running. If a step hangs, stop it on nixbot's page.",
    "nixbot-busy": "The deployment proceeds once nixbot is running no builds, or once the time limit for waiting on them has passed.",
    "nixbot-unknown": "This does not resolve by itself. If the reason names `dry-activate`, run that command by hand as root on {host}; otherwise check whether nixbot is running there.",
}


# The refusals of a laptop in use, the gate working as designed; a laptop
# behind for long is ConvergenceBehind's to report.
LAPTOP_CODES = {"laptop-active", "laptop-battery", "no-session"}

# The refusal no fetch and no wait can heal, and the sign of a tampered
# release: posted at once and at high priority, ahead of any other.
URGENT_CODE = "other-files"

# The one refusal that comes after an acceptance: the watcher did not start.
NOT_ARMED_CODE = "no-watcher"


def refusal_step(config, held, generation, result, now):
    """The refusal state after this judgement and the post it calls for.

    held is the state the last judgement left, {uuid, deploy, main, since,
    posted, notArmed, nixbotSince}, or None. Returns (state, post): a state of
    None removes the file, and post is None or {title, message, priority}, due
    once per generation: at once for URGENT_CODE, otherwise after
    refusalPostAfter seconds of refusal. A judgement whose every refusal is a
    LAPTOP_CODES one keeps no state. The first NOT_ARMED_CODE starts a refusal
    of its own, with its own hour and post: the gate had accepted, which ended
    every refusal before it.
    nixbotSince is the time of the generation's first NIXBOT_WORK_CODES
    refusal, and stays through every other refusal of it.
    """
    if generation is None:
        return held, None
    if result["accept"] or config.get("observeOnly"):
        return None, None
    codes = {code for code, _ in result["refusals"]}
    if codes and codes <= LAPTOP_CODES:
        return None, None
    not_armed = NOT_ARMED_CODE in codes
    earlier = held if held is not None and held.get("uuid") == generation["uuid"] else {}
    if not earlier or (not_armed and not earlier.get("notArmed")):
        main = main_of(generation.get("message"))
        held = {"uuid": generation["uuid"], "deploy": generation["deploy"], "main": main, "since": format_ts(now), "posted": False, "notArmed": not_armed}
        if "nixbotSince" in earlier:
            held["nixbotSince"] = earlier["nixbotSince"]
    if codes & NIXBOT_WORK_CODES and "nixbotSince" not in held:
        held = {**held, "nixbotSince": format_ts(now)}
    urgent = [refusal for refusal in result["refusals"] if refusal[0] == URGENT_CODE]
    lasted = (now - parse_ts(held["since"])).total_seconds()
    if held["posted"] or (not urgent and lasted <= config["refusalPostAfter"]):
        return held, None
    host = config["host"]
    code, text = (urgent or result["refusals"])[0]
    main = (held["main"] or "?")[:12]
    hint = REFUSAL_HINTS.get(code, "Read `comin status` on {host}.").format(
        host=host, key_file=config["keyFile"], key_json=config["keyJson"])
    if code == "watcher" and result["watchers"]:
        hint += f" A watcher ends by itself; {ending(host, result['watchers'])}."
    message = (
        f"{host} has refused to deploy main {main} since {held['since']}: {code}: {text}. "
        f"{hint} Log on {host}: /var/log/fleet-converge-gate.log, generation {held['uuid']}."
    )
    return {**held, "posted": True}, {
        "title": f"{host} refuses to deploy main {main}", "message": message, "priority": "high" if urgent else "default"}


def track_refusal(config, generation, result, now):
    """Apply refusal_step to the `refusal` file, posting what it calls for."""
    path = config.get("refusal")
    if not path:
        return
    try:
        with open(path) as f:
            held = json.load(f)
    except (FileNotFoundError, ValueError):
        held = None
    state, post = refusal_step(config, held, generation, result, now)
    if post is not None:
        failed = send_post(config["post"], post["title"], post["message"], post["priority"])
        if failed is not None:
            log(config, [f"fleet-converge-gate: {config['host']}: could not post the refusal ({type(failed).__name__}); the next run tries again"])
            state = {**state, "posted": False}
    if state is None:
        remove(path)
    elif state != held:
        write_file(path, json.dumps(state))


def nixbot_since(config, generation):
    """When the pending generation was first refused for nixbot's work, by the
    `refusal` file; None when it was not, or an earlier gate wrote the file."""
    try:
        with open(config.get("refusal") or "") as f:
            held = json.load(f)
    except (FileNotFoundError, ValueError):
        return None
    return held.get("nixbotSince") if generation is not None and held.get("uuid") == generation["uuid"] else None


def track_waiting(config, generation, result, now):
    """Write the textfile `waitingMetric`: one series with the refusal that
    holds the pending generation and since when it is this one. The time is
    kept in the file `waiting`, which a reboot leaves, unlike the textfile.
    With no refusal there is no textfile, nor while comin does not answer.
    Failing here keeps no release back."""
    path = config.get("waitingMetric")
    if not path:
        return
    try:
        if generation is None or result["accept"]:
            remove(path)
            remove(config["waiting"])
            return
        wait = {"uuid": generation["uuid"], "code": result["refusals"][0][0]}
        try:
            with open(config["waiting"]) as f:
                held = json.load(f)
        except (FileNotFoundError, ValueError):
            held = {}
        if {**held, **wait} != held:
            held = {**wait, "since": now.timestamp()}
            write_file(config["waiting"], json.dumps(held))
        labels = f'code="{wait["code"]}",commit="{(main_of(generation.get("message")) or "")[:12]}"'
        write_file(path, (
            f"# HELP {WAITING_SERIES} Unix time since which this host has refused the pending release for the reason in the label code.\n"
            f"# TYPE {WAITING_SERIES} gauge\n"
            f"{WAITING_SERIES}{{{labels}}} {held['since']:.0f}\n"))
    except OSError as e:
        log(config, [f"fleet-converge-gate: {config['host']}: could not update the metric for the refused release: {e}"])


def remove(path):
    try:
        os.remove(path)
    except FileNotFoundError:
        pass


def write_file(path, text):
    """Replace the file by a rename. The new one is made and never opened: the
    textfile's directory belongs to node_exporter's user, who could have put a
    link there."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    remove(path + ".tmp")
    with open(path + ".tmp", "x") as f:
        f.write(text)
    os.replace(path + ".tmp", path)


def rests(config):
    """Whether the clock started this run and nothing calls for it: no build
    was handed over, no generation waited at the last judgement, and that was
    less than `idleInterval` seconds ago. systemd names the timer in
    TRIGGER_UNIT; launchd does not tell its interval from a person."""
    if not config.get("idle") or os.path.exists(config["afterBuild"]):
        return False
    if sys.platform != "darwin" and "TRIGGER_UNIT" not in os.environ:
        return False
    try:
        return 0 <= time.time() - os.path.getmtime(config["idle"]) < config["idleInterval"]
    except FileNotFoundError:
        return False


def note_idle(config, idle):
    """Leave for `rests` whether a generation waits."""
    if not config.get("idle"):
        return
    if idle:
        write_file(config["idle"], "")
    else:
        remove(config["idle"])


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "--judge":
        return judge_fixture(sys.argv[2])
    if len(sys.argv) != 1:
        print("usage: fleet-converge-gate [--judge FIXTURE]", file=sys.stderr)
        return 2
    with open(os.environ.get("FLEET_CONVERGE_GATE_CONFIG", DEFAULT_CONFIG)) as f:
        config = json.load(f)
    if os.environ.get("COMIN_PHASE") == "build":
        return hand_off(config)
    if rests(config):
        return 0
    # A start merged into this run's job leaves its note for the next turn.
    while True:
        status = judge_once(config, take_hand_off(config))
        if status != 0 or not os.path.exists(config["afterBuild"]):
            return status


def append_held(config, line):
    """Append a line while this process holds the record's lock, which
    deploy-record-append itself would wait for."""
    subprocess.run(["deploy-record-append-held", "--file", config["record"], json.dumps(line)], check=True)


def end_leftover_watcher(config, darwin=sys.platform == "darwin"):
    """End the watcher this gate armed for a release whose acceptance failed,
    once nothing can activate under it. It would otherwise wait out
    activationWait, and every deploy and release with it.

    An acceptance whose answer was lost activates under the watcher, so it
    stays while comin deploys or shows the release as its next or its last
    deployment, as a comin does that was stopped while it deployed. It also
    stays once the host runs another system than when it was armed: a comin
    that lost its store file, as in a power cut, shows no such deployment."""
    with open(config["record"] + ".lock", "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            with open(config["failedAtArm"]) as f:
                armed = json.load(f)
            watch_id, running = armed["id"], armed["running"]
        except (OSError, ValueError, KeyError, TypeError):
            return
        if own_watcher(config, watch_id, watchers_now()[0] or []) is None:
            return
        try:
            deployer = comin_state(config).get("deployer") or {}
        except COMIN_FAILURES:
            return
        shown = [(deployer.get("deployment") or {}).get("generation"), deployer.get("generation_to_deploy")]
        if deployer.get("is_deploying") or watch_id in [watch_id_of((g or {}).get("uuid") or "") for g in shown]:
            return
        if os.path.realpath(config["currentSystem"]) != running:
            return
        disarm(config, watch_id, darwin)
        log(config, [f"fleet-converge-gate: {config['host']}: ended the watcher {watch_id}, whose release comin did not take"])


def finish_confirmation(config, darwin=sys.platform == "darwin"):
    """Finish a release that was confirmed but whose convergence line is
    missing, because the health check was stopped after the watcher's accepted
    verdict: a restart of the host or of comin, or a failed start-up step.

    The lock is held from the first read to the last write, so no hold, and
    so no deploy, lands between what is read here and what is set. A line
    appended meanwhile waits, at most for the reads before the start-up step,
    the step's startUpTimeout and then its startUpGrace. The health
    check takes no lock for its own step: comin counts as deploying until its
    post-deployment command has ended, so this returns, as does a deploy's
    wait for comin. Nothing is done under an active hold, while a watcher or
    an activation runs or while comin deploys: then what is read may be another deploy's, or not
    settled.

    While the verdict is on disk the host has not restarted since, so the
    start-up step may be what is missing and is repeated. The verdicts go with
    a restart; then only a host that runs the release and starts from it shows
    that it had been confirmed. So a system a person deployed by hand that
    equals comin's last release is, after a restart, recorded as converged
    without a health check. A release with a convergence line is finished:
    repeating its start-up step would undo what a person set since.

    comin keeps a deployment as failed when units failed in its switch, also
    where the health check found them working again and confirmed the release;
    then only the verdict tells it from a rejected one."""
    with open(config["record"] + ".lock", "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            entries = read_record(read_lines(config["record"]))
        except Unreadable:
            return
        if active_hold(entries, datetime.now(timezone.utc)) is not None:
            return
        watchers, unread = watchers_now()
        if watchers is None:
            log(config, [f"fleet-converge-gate: {config['host']}: could not determine whether a rollback watcher is running: {unread}; an interrupted confirmation, if any, stays unfinished"])
        if watchers != []:
            return
        try:
            deployer = comin_state(config).get("deployer") or {}
        except COMIN_FAILURES:
            return
        if deployer.get("is_deploying") or deployer.get("generation_to_deploy"):
            return
        deployment = deployer.get("deployment") or {}
        generation = deployment.get("generation") or {}
        git = (generation.get("source") or {}).get("git") or {}
        uuid, closure, deploy = generation.get("uuid"), generation.get("out_path"), git.get("selected_commit_id")
        if not (uuid and closure and deploy):
            return
        if any(line.get(kind) == deploy for kind, line, _ in entries if kind in ("converged", "rejected")):
            return
        # The start-up step would find the activation's lock taken.
        if activation_runs(config):
            return
        main = main_of(git.get("selected_commit_msg"))
        verdict = verdict_of(config, uuid)
        if verdict != "confirmed" and (verdict is not None or deployment.get("status") != "done"):
            return
        if verdict == "confirmed":
            # Only a system that runs is set to start.
            if os.path.realpath(config["currentSystem"]) != closure:
                return
            why = set_start_up(config, closure, darwin=darwin)
            if why is not None:
                log(config, [f"fleet-converge-gate: {report_start_up_failure(config, uuid, main, closure, why)}"])
                return
        # Read last, directly before the write: an activation that ended before
        # the watcher and the activation were read has changed them by now.
        runs, starts = (os.path.realpath(config[path]) for path in ("currentSystem", "profile"))
        if runs != closure or (verdict is None and starts != closure):
            if verdict == "confirmed":
                log(config, [f"fleet-converge-gate: {config['host']}: {closure} is the boot default, but the host now runs {runs}; not recording the release as converged"])
            return
        append_held(config, convergence_line(config, deploy, main, closure))
        log(config, [f"fleet-converge-gate: {config['host']}: finished the interrupted confirmation of {closure} (main {(main or '?')[:12]})"])


def record_unchanged(config):
    """Record that the host has a release comin does not deploy, because the
    release's system is the one comin deployed last. The line carries
    `"activated": false`, since nothing was activated or checked for it.

    comin submits no such generation, so without this line nothing on the host
    would name the release.
    comin's last deployment must have ended and have its own convergence line,
    and the host must run its system and start from it. That line and not
    comin's status says that it was confirmed: comin keeps a release as failed
    whose units failed in the switch and recovered. A release deployed again
    can be rejected with the system it was once confirmed with, so the newest
    of its converged and rejected lines counts, and no verdict of the failed
    deployment other than a confirmation may be on disk. A restart removes the
    verdicts: a failed deployment that nobody judged is taken as its last line
    says. That it starts from it
    rests on the system profile's link and on that earlier line, which is
    written only after the start-up step; the boot entry itself is not read.

    A host moved to another system since, by a push deploy or a rollback, does
    not have the release, and comin does not bring it: the log says so once
    per release, and the alert ConvergenceBehind fires for a host that runs
    another system. Everything decide refuses for is refused here too, but
    for the rules that keep an activation away from a person or a build: this
    activates nothing. ConvergenceBehind reads systems, so for such a refusal
    it does not name this host, which runs the release's system."""
    with open(config["record"] + ".lock", "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            entries = read_record(read_lines(config["record"]))
            state = comin_state(config)
        except (Unreadable, *COMIN_FAILURES):
            return
        deployer = state.get("deployer") or {}
        deployment = deployer.get("deployment") or {}
        last = deployment.get("generation") or {}
        built = (state.get("builder") or {}).get("generation") or {}
        closure = last.get("out_path")
        if deployment.get("status") not in ("done", "failed") or deployer.get("generation_to_deploy") or pending_generation(state):
            return
        if not closure or built.get("build_status") != "built" or built.get("out_path") != closure:
            return
        git, last_git = ((g.get("source") or {}).get("git") or {} for g in (built, last))
        deploy, last_deploy = git.get("selected_commit_id"), last_git.get("selected_commit_id")
        # The deploy commit of each release, with the kind of its newest line.
        judged = {line[kind]: kind for kind, line, _ in entries if kind in ("converged", "rejected")}
        if not deploy or judged.get(deploy) == "converged" or judged.get(last_deploy) != "converged":
            return
        if deployment.get("status") == "failed" and verdict_of(config, last.get("uuid") or "") not in (None, "confirmed"):
            return
        generation = {"uuid": built.get("uuid") or "", "deploy": deploy, "message": git.get("selected_commit_msg", "")}
        still = {**config, "laptop": False, "nixbotMetrics": None}
        facts = {**host_facts(still, state, generation, entries, {}), "activating": activation_runs(config)}
        result = decide(still, facts, generation, entries, datetime.now(timezone.utc))
        # Read last: an activation that ended before the watcher and the
        # activation were read above has changed them by now.
        runs, starts = (os.path.realpath(config[path]) for path in ("currentSystem", "profile"))
        if runs != closure or starts != closure:
            log_once(config, f"fleet-converge-gate: {config['host']}: comin does not deploy {deploy[:12]} (main {(main_of(git.get('selected_commit_msg')) or '?')[:12]}), because it deployed the same system last: {closure}. But the host now runs {runs} and would boot {starts}")
            return
        log(config, result["log"])
        for line in result["append"]:
            append_held(config, line)
        if result["accept"]:
            main = main_of(generation["message"])
            append_held(config, {**convergence_line(config, deploy, main, closure), "activated": False})
            log(config, [f"fleet-converge-gate: {config['host']}: main {main[:12]} leaves the system as it is; nothing was activated"])


def verdict_of(config, uuid):
    """The verdict the watcher of the generation `uuid` ended with, or None
    when there is no file of it."""
    try:
        with open(os.path.join(config["verdicts"], f"{watch_id_of(uuid)}.verdict")) as f:
            return f.readline().strip()
    except FileNotFoundError:
        return None


def return_after_restart(config):
    """Put a Mac that restarted before its release was confirmed back on the
    system it starts from.

    At a start macOS relinks the running system to the profile's, but keeps
    the jobs and files the release installed, and neither the watcher nor its
    verdicts outlast the restart. So the arm leaves the watched id and the
    release in the file `unsettled`, and one without a verdict and without a watcher was cut off.
    A watcher activates the start-up system again, outside this job, which
    that activation may load anew. The file goes once a verdict closed the
    release; a failed return gives none, so the next run tries again.

    A file written since the last start, on a Mac that runs the system it
    starts from, names a release that never came to run, as a gate leaves that
    ended while it started the watcher. There is nothing to return, so it goes.
    So does the file of a release whose activation broke off half way since
    that start with its watcher dead too, because the running system's link
    still names the old system then; the next release sets that Mac right."""
    path = config["unsettled"]
    try:
        with open(path) as f:
            watch_id, _, release = f.read().partition(" ")
    except FileNotFoundError:
        return
    watchers, _ = watchers_now()
    if watchers != []:
        return
    try:
        with open(os.path.join(config["verdicts"], f"{watch_id}.verdict")) as f:
            verdict = f.readline().strip()
    except FileNotFoundError:
        verdict = None
    if verdict is not None:
        # finish_confirmation still sets the start-up system of this release.
        if verdict != "confirmed" or os.path.realpath(config["profile"]) == os.path.realpath(config["currentSystem"]):
            os.remove(path)
        return
    try:
        if active_hold(read_record(read_lines(config["record"])), datetime.now(timezone.utc)) is not None:
            return
        if (comin_state(config).get("deployer") or {}).get("is_deploying"):
            return
    except (Unreadable, *COMIN_FAILURES):
        return
    if os.path.getmtime(path) > started_at() and os.path.realpath(config["profile"]) == os.path.realpath(config["currentSystem"]):
        os.remove(path)
        log(config, [f"fleet-converge-gate: {config['host']}: the release watched by {watch_id} never became the running system; nothing to roll back"])
        return
    log(config, [f"fleet-converge-gate: {config['host']}: restarted before the release watched by {watch_id} was confirmed; reactivating the system it boots by default"])
    subprocess.run([config.get("watchCommand", "fleet-deploy-watch"), "--return", watch_id, release], check=False)


def started_at():
    """When this Mac started, in seconds since the epoch; when that cannot be
    read, a time after everything, so an interrupted release is returned."""
    found = re.search(r"sec = (\d+)", run("sysctl", "-n", "kern.boottime", check=False).stdout)
    return int(found.group(1)) if found else float("inf")


def judge_once(config, handed):
    if config.get("unsettled"):
        return_after_restart(config)
    end_leftover_watcher(config)
    finish_confirmation(config)
    try:
        state = await_submission(config, handed["uuid"]) if handed else comin_state(config)
    except COMIN_FAILURES as e:
        log(config, [f"fleet-converge-gate: {config['host']}: comin status failed ({type(e).__name__}); no release was checked"])
        note_idle(config, True)
        if config.get("waitingMetric"):
            remove(config["waitingMetric"])
        return 1
    generation = pending_generation(state)
    if generation is None:
        record_unchanged(config)
    note_idle(config, generation is None)
    # deploy-record-append takes the same lock, so no hold is appended between
    # the read of the record and comin's acceptance.
    with open(config["record"] + ".lock", "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            entries = read_record(read_lines(config["record"]))
        except Unreadable as e:
            entries = e
        measured = (handed or {}).get("memory") or {}
        facts = host_facts(config, state, generation, entries, measured) if generation else {}
        if config.get("nixbotMetrics"):
            facts["nixbotSince"] = nixbot_since(config, generation)
        now = datetime.now(timezone.utc)
        result = decide(config, facts, generation, entries, now)
        # Every other rule accepts the generation, and nixbot was not asked.
        if [code for code, _ in result["refusals"]] == ["nixbot-unknown"]:
            facts["activating"] = activation_runs(config)
            if not facts["activating"]:
                facts["nixbot"] = ask_nixbot(config, out_path_of(state, generation["uuid"]))
                now = datetime.now(timezone.utc)
            result = decide(config, facts, generation, entries, now)
        if result["accept"] and activation_runs(config):
            result = decide(config, {**facts, "activating": True}, generation, entries, now)
        log(config, result["log"])
        for line in result["append"]:
            append_held(config, line)
        if result["accept"]:
            try:
                accept(config, generation)
            except NotArmed as e:
                refusal = (NOT_ARMED_CODE, f"the rollback watcher did not start ({e})")
                log(config, [f"fleet-converge-gate: {config['host']} generation {generation['uuid']} refused: {': '.join(refusal)}"])
                result = {**result, "accept": False, "refusals": [refusal]}
    track_refusal(config, generation, result, now)
    track_waiting(config, generation, result, now)
    return 0


def hand_off(config, darwin=sys.platform == "darwin"):
    """comin's post-build command: hand the generation to the gate's own unit
    or job and return at once, so comin releases its builder's lock and
    submits the generation, which the started run then judges. A failed
    build submits nothing, so nothing is handed."""
    if os.environ.get("COMIN_STATUS") == "failed":
        return 0
    note = {"uuid": os.environ.get("COMIN_GENERATION", "")}
    if darwin:
        note["memory"] = memory_facts()
    write_file(config["afterBuild"], json.dumps(note))
    start = START_COMMAND["darwin" if darwin else "nixos"]
    try:
        subprocess.run(start, check=True, timeout=COMIN_TIMEOUT)
    except (OSError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as e:
        log(config, [f"fleet-converge-gate: {config['host']}: could not start the gate after the build of {note['uuid']} ({type(e).__name__}); the timer will start it"])
        return 1
    return 0


def take_hand_off(config):
    """The note comin's post-build command left, removed as it is read; None
    when the run was not started by one."""
    path = config["afterBuild"]
    try:
        with open(path) as f:
            note = json.load(f)
    except (OSError, ValueError):
        return None
    finally:
        try:
            os.remove(path)
        except OSError:
            pass
    return note if isinstance(note, dict) else None


def await_submission(config, uuid):
    """comin's state once it shows the built generation `uuid` (any, when
    empty) submitted for deployment, or deployed already, which comin does
    not submit again; otherwise, after submitWait seconds, the last state
    read. A read that times out counts as neither; a wait that never read a
    state raises the last failure."""
    wait = config.get("submitWait", 30)
    deadline = time.monotonic() + wait
    state, failure = None, None
    while True:
        remaining = deadline - time.monotonic()
        try:
            state = comin_state(config, timeout=max(0.1, min(COMIN_TIMEOUT, remaining)))
            submitted = (state.get("deploy_confirmer") or {}).get("submitted") or ""
            if submitted and submitted == (uuid or submitted):
                return state
            if uuid and deployed_already(state, uuid):
                return state
        except COMIN_FAILURES as e:
            failure = e
        if time.monotonic() >= deadline:
            break
        time.sleep(SUBMIT_POLL)
    log(config, [f"fleet-converge-gate: {config['host']}: comin did not submit generation {uuid or '(unnamed)'} within {wait} s of its build; checking whichever generation is pending"])
    if state is None:
        raise failure
    return state


def out_path_of(state, uuid):
    """The system generation `uuid` built, from comin's store."""
    return next((g.get("out_path") for g in (state.get("store") or {}).get("generations") or [] if g.get("uuid") == uuid), None)


def deployed_already(state, uuid):
    """Whether comin's last deployment is of the out path generation `uuid`
    built, so comin will not submit it."""
    out = out_path_of(state, uuid)
    deployment = ((state.get("deployer") or {}).get("deployment") or {}).get("generation") or {}
    return bool(out) and deployment.get("out_path") == out


def accept(config, generation):
    """Arm the watcher and confirm GENERATION to comin; NotArmed when the
    watcher does not start."""
    # comin deploys the confirmed generation only while it is the pending one,
    # so one that replaced it since is not taken; most are found here, before a
    # watcher is armed. A comin that does not answer is not accepted for.
    host = config["host"]
    try:
        state = comin_state(config, timeout=COMIN_TIMEOUT)
    except COMIN_FAILURES as e:
        log(config, [f"fleet-converge-gate: {host}: comin status failed before the acceptance ({type(e).__name__}); not accepting"])
        return
    if pending_generation(state) != generation:
        log(config, [f"fleet-converge-gate: {host}: the pending generation changed while it was judged"])
        return
    watch_id = watch_id_of(generation["uuid"])
    # The line the watcher appends when it returns the host, rejected by the
    # health check or unconfirmed.
    rejected = {"host": host, "rejected": generation["deploy"], "commit": main_of(generation["message"])}
    arm(config, watch_id, [watch_id, str(config["activationWait"]), str(config["confirmWindow"]), json.dumps(rejected)], out_path_of(state, generation["uuid"]))
    try:
        confirm(generation["uuid"])
    except subprocess.TimeoutExpired:
        log(config, [f"fleet-converge-gate: {host}: comin did not answer the confirmation within {COMIN_TIMEOUT} s"])
        return
    except subprocess.CalledProcessError:
        # The watcher stays: an acceptance whose answer was lost activates
        # under it. The next run ends it when comin did not take the release.
        log(config, [f"fleet-converge-gate: {host}: the confirmation to comin failed; the watcher {watch_id} stays"])
        return
    if not await_deployment_start(config, generation["uuid"]):
        disarm(config, watch_id)
        try:
            confirm("")
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as e:
            log(config, [f"fleet-converge-gate: {host}: comin keeps the confirmation of generation {generation['uuid']}, since clearing it failed ({type(e).__name__})"])
        log(config, [f"fleet-converge-gate: {host}: comin did not take generation {generation['uuid']}, since another one is pending by now; the next run judges that"])


def confirm(uuid):
    """Confirm generation `uuid` to comin. An empty id is no generation's: it
    replaces a confirmation comin did not take and leaves the pending one as it
    is. comin's interface has no call that cancels."""
    named = json.dumps({"generationUuid": uuid, "for": "deploy"})
    subprocess.run([*CONFIRM, named, COMIN_SOCKET, "protobuf.Comin/Confirm"], check=True, timeout=COMIN_TIMEOUT, stdout=subprocess.DEVNULL)


class NotArmed(Exception):
    """The rollback watcher did not start."""


def arm(config, watch_id, args, release, darwin=sys.platform == "darwin"):
    """Record what has failed for fleet-converge-health, then arm the
    watcher, with the system the host runs and the one it starts from, both
    read here: a launchd job on darwin, a systemd transient unit otherwise.
    Only this generation's own watcher can run already, left by an acceptance
    comin did not answer, and is replaced. A watcher that does not start raises
    NotArmed, and what was written for it goes, since no release runs that a
    later run would have to return."""
    watch = config.get("watchCommand", "fleet-deploy-watch")
    if own_watcher(config, watch_id, watchers_now()[0] or []) is not None:
        disarm(config, watch_id, darwin)
    running = os.path.realpath(config["currentSystem"])
    # fleet-converge-health judges only what failed after this, and
    # end_leftover_watcher ends only the watcher named here.
    if config.get("failedAtArm"):
        os.makedirs(os.path.dirname(config["failedAtArm"]), exist_ok=True)
        with open(config["failedAtArm"], "w") as f:
            json.dump({"id": watch_id, "running": running, **failed_now(darwin)}, f)
    if config.get("unsettled"):
        os.makedirs(os.path.dirname(config["unsettled"]), exist_ok=True)
        with open(config["unsettled"], "w") as f:
            f.write(f"{watch_id} {release or ''}")
    systems = {
        "FLEET_DEPLOY_WATCH_RUNNING": running,
        "FLEET_DEPLOY_WATCH_STARTUP": os.path.realpath(config["profile"]),
    }
    if darwin:
        command = [watch, "--arm", *args]
        environment = {**os.environ, **systems, "FLEET_DEPLOY_WATCH_RELEASE": release or ""}
    else:
        passed = [word for name, system in systems.items() for word in ("-E", f"{name}={system}")]
        command = ["systemd-run", "--quiet", "--collect", "--unit", f"fleet-deploy-watch-{watch_id}", *passed, watch, *args]
        environment = None
    try:
        subprocess.run(command, check=True, env=environment)
    except (OSError, subprocess.CalledProcessError) as e:
        for name in ("failedAtArm", "unsettled"):
            if config.get(name):
                os.remove(config[name])
        raise NotArmed(f"exit status {e.returncode}" if isinstance(e, subprocess.CalledProcessError) else str(e)) from e


def disarm(config, watch_id, darwin=sys.platform == "darwin"):
    """Stop this generation's own watcher, which returns nothing."""
    if darwin:
        subprocess.run([config.get("watchCommand", "fleet-deploy-watch"), "--disarm"], check=False)
    else:
        subprocess.run(["systemctl", "stop", f"fleet-deploy-watch-{watch_id}"], check=False)


def failed_now(darwin):
    """What fleet-converge-health counts as failed: the failed units (NixOS),
    or the stopped org.nixos.* launchd jobs by their last exit status
    (darwin)."""
    if not darwin:
        failed = run("systemctl", "--failed", "--no-legend", "--plain", check=False).stdout
        return {"units": [line.split()[0] for line in failed.splitlines() if line.strip()]}
    jobs = {}
    for line in run("launchctl", "list", check=False).stdout.splitlines()[1:]:
        parts = line.split()
        if len(parts) == 3 and parts[2].startswith("org.nixos.") and parts[0] == "-" and parts[1] not in ("0", "-"):
            jobs[parts[2]] = parts[1]
    return {"jobs": jobs}


def await_deployment_start(config, uuid):
    """Whether comin took the confirmed generation. A confirmation of another
    generation than the pending one stays in comin's `confirmed`, which a taken
    one leaves before comin answers again, so comin showing it there will not
    deploy it.

    Keep the record's lock until comin shows the accepted generation as its
    deployment or the one it is about to deploy, so a deployer's comin wait
    that follows sees it. The deployment itself is not waited for: its
    activation appends through deploy-record-append, which needs the lock."""
    wait = config.get("deploymentStartWait", 30)
    deadline = time.monotonic() + wait
    while True:
        remaining = deadline - time.monotonic()
        try:
            state = comin_state(config, timeout=max(0.1, min(COMIN_TIMEOUT, remaining)))
            confirmed = (state.get("deploy_confirmer") or {}).get("confirmed")
            deployer = state.get("deployer") or {}
        except COMIN_FAILURES:
            confirmed, deployer = None, {}
        if confirmed == uuid:
            return False
        started = ((deployer.get("deployment") or {}).get("generation") or {}).get("uuid")
        queued = (deployer.get("generation_to_deploy") or {}).get("uuid")
        if uuid in (started, queued):
            return True
        if time.monotonic() >= deadline:
            log(config, [f"fleet-converge-gate: {config['host']}: comin did not start generation {uuid} within {wait} s of its acceptance"])
            return True
        time.sleep(0.5)


if __name__ == "__main__":
    sys.exit(main())
