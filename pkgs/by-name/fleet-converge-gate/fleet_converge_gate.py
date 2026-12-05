"""fleet-converge-gate: decide whether comin may deploy the pending generation.

Run by comin's post-build command and by a timer on a converging host. It
accepts the generation (arms the rollback watcher, then
`comin confirmation accept`) only when no refusal rule applies, and otherwise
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

Modes:
  fleet-converge-gate              judge the pending generation on this host
  fleet-converge-gate --judge F    decide over the fixture F (JSON: config,
                                   facts, generation, now, record path, and
                                   optionally a git repository standing in
                                   for comin's), append the decision's lines
                                   to that record and print the decision as
                                   JSON; and, as the gate does, keep the
                                   refusal file and post, when the fixture's
                                   config names them; touches nothing else

The configuration is FLEET_CONVERGE_GATE_CONFIG, default
/etc/fleet-converge/gate.json, rendered from
flake.lib.fleetConvergence.gateConfigOf. Its keys cominCommand,
watchCommand and appendCommand replace comin, the watcher and the record's
helper, for checks.x86_64-linux.fleet-converge-gate only.

A refusal of one generation is kept in the file `refusal`, which outlives a
reboot, and posted once it has lasted `refusalPostAfter` seconds, through the
ntfy client the file `post` names; an accepted generation removes the file,
and an observe-only host keeps none and posts nothing.
"""

import fcntl
import json
import os
import re
import subprocess
import sys
import time
import urllib.request
from datetime import datetime, timezone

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
COMIN_FAILURES = (subprocess.CalledProcessError, subprocess.TimeoutExpired, ValueError, AttributeError)
# The push-only path list, read from the pending Main: commit's tree, as
# advance-deploy reads it.
PUSH_PATHS = "modules/lib/fleet-convergence-push-paths.json"

# The keys each deploy record line kind carries: (required, optional).
KINDS = {
    "activation": ({"host", "closure", "ts"}, {"kind", "previous_closure", "generation"}),
    "hold": ({"host", "kind", "hold", "by", "commit", "until", "ts"}, {"session", "closure"}),
    "release": ({"host", "kind", "release", "by", "ts"}, {"steering"}),
    "converged": ({"host", "kind", "converged", "commit", "closure", "ts"}, {"generation"}),
    "rejected": ({"host", "kind", "rejected", "commit", "reason", "ts"}, set()),
    "waiting": ({"host", "kind", "waiting", "commit", "ts"}, set()),
}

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
    if kind == "waiting" and line["waiting"] != "needs-push":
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
            raise Unreadable(f"line {number} is of no known kind: {text.strip()[:200]}")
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
    holds = [line for kind, line, _ in entries if kind == "hold"]
    if not holds:
        return None
    newest = holds[-1]
    released = any(
        kind == "release" and line["release"] == newest["hold"] and ts >= parse_ts(newest["ts"])
        for kind, line, ts in entries
    )
    if released or parse_ts(newest["until"]) <= now:
        return None
    return newest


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


def pushed_since(entries, moment):
    """Whether an activation newer than `moment` is a push deploy: its closure
    is named by no convergence line."""
    converged = {line["closure"] for kind, line, _ in entries if kind == "converged"}
    return any(
        kind == "activation" and ts > moment and line["closure"] not in converged
        for kind, line, ts in entries
    )


def decide(config, facts, generation, entries_or_error, now):
    """The gate's decision.

    config      host, laptop, observeOnly, nixbotMetrics, idleSeconds
    facts       deploying (bool), idleSeconds (number or None), onAC (bool or
                None), queueDepth (number or None), headMain (sha or None),
                descends ({sha: bool}: whether the generation's Main: commit
                descends from or equals sha), needsPush ({sha: [host]}: the
                hosts with a push-only path changed between sha and the Main:
                commit),
                mainTime (UTC string), and, after an evaluation on darwin,
                pressureLevel and swapouts
    generation  {uuid, deploy, message} or None when nothing is pending
    entries     read_record's result, or an Unreadable

    Returns {accept, refusals: [[code, text]], append: [line], log: [text]}.
    The first refusal is the reason reported; `append` holds at most the
    needs-push waiting line, written the first time a commit waits. With
    nothing pending the decision logs nothing, since the timer runs the gate
    every 5 minutes.
    """
    host = config["host"]
    result = {"accept": False, "refusals": [], "append": [], "log": []}
    refuse = lambda code, text: result["refusals"].append([code, text])  # noqa: E731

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
        refuse("trailer", "the deploy commit names no single Main: commit")
    else:
        entries = entries_or_error
        if config.get("observeOnly"):
            refuse("observe-only", "the host is observe-only")
        if facts.get("deploying"):
            refuse("deploying", "comin reports a deployment in progress")
        hold = active_hold(entries, now)
        if hold is not None:
            refuse("hold", f"held by {hold['by']} at {hold['commit'][:12]} until {hold['until']}")
        if any(kind == "rejected" and line["commit"] == main for kind, line, _ in entries):
            refuse("rejected", f"main {main[:12]} was rejected on this host")
        attributed = attributed_commit(entries)
        if attributed is None:
            if main != facts.get("headMain"):
                refuse("backward", f"no commit is attributed to the host and main {main[:12]} is not the deploy head's")
        elif facts.get("descends", {}).get(attributed) is not True:
            refuse("backward", f"main {main[:12]} does not descend from {attributed[:12]}, the host's newest attributed commit")
        # A head's Needs-Push: names only what changed since the head before
        # it, so the gate reads no trailer. A host with no attributed commit
        # has no base for comin's ancestry check or the backward rule (a
        # reinstall empties both), so it waits until a push attributes one;
        # a push activation alone, which a reinstall also writes, ends no
        # such wait.
        pushed = [host] if attributed is None else facts.get("needsPush", {}).get(attributed)
        if pushed is None:
            refuse("needs-push-unknown", f"comin's repository cannot tell which push-only paths of {host} main {main[:12]} changes")
        elif host in pushed:
            main_time = facts.get("mainTime")
            if attributed is None or main_time is None or not pushed_since(entries, parse_ts(main_time)):
                refuse("needs-push", f"main {main[:12]} needs a push deploy to {host}")
                if not any(kind == "waiting" and line["commit"] == main for kind, line, _ in entries):
                    result["append"].append({"host": host, "kind": "waiting", "waiting": "needs-push", "commit": main})
        if config.get("laptop"):
            idle, on_ac = facts.get("idleSeconds"), facts.get("onAC")
            if idle is None or idle < config["idleSeconds"]:
                refuse("laptop-active", f"the console was active {idle if idle is not None else 'at an unknown time'} s ago")
            if on_ac is not True:
                refuse("laptop-battery", "the host is not on AC power")
        if config.get("nixbotMetrics"):
            depth = facts.get("queueDepth")
            if depth is None:
                refuse("nixbot-unknown", "nixbot_queue_depth could not be read")
            elif depth != 0:
                refuse("nixbot-busy", f"nixbot has {depth:g} builds pending or running")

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


def read_metric(url, name):
    try:
        with urllib.request.urlopen(url, timeout=10) as response:
            body = response.read().decode()
    except OSError:
        return None
    for text in body.splitlines():
        parts = text.split()
        if len(parts) == 2 and parts[0] == name:
            try:
                return float(parts[1])
            except ValueError:
                return None
    return None


def idle_seconds(darwin):
    """Seconds since the console was last used; None when unknown."""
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
            for p in run("loginctl", "show-session", session, "-p", "IdleHint", "-p", "IdleSinceHintMonotonic").stdout.split()
            if "=" in p
        )
        if props.get("IdleHint") != "yes":
            return 0.0
        since = int(props["IdleSinceHintMonotonic"]) / 1e6
        with open("/proc/uptime") as f:
            return float(f.read().split()[0]) - since
    except (OSError, subprocess.CalledProcessError, KeyError, ValueError):
        return None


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


def push_lists(git, commits):
    """The push-only lists in the trees of `commits`, merged: host -> every
    path any of them lists; None when one cannot be read."""
    merged = {}
    for commit in commits:
        shown = git("show", f"{commit}:{PUSH_PATHS}")
        if shown.returncode != 0:
            return None
        try:
            listed = json.loads(shown.stdout)
        except ValueError:
            return None
        for host, paths in listed.items():
            merged.setdefault(host, set()).update(paths)
    return merged


def push_hosts(git, attributed, main):
    """The hosts with a path, listed at `attributed` or at `main`, that
    `git diff --no-renames attributed main` reports changed, matched as
    advance-deploy matches (the listed path itself or a file under it), so a
    file deleted from or moved out of a listed path counts; None when the
    repository cannot tell."""
    lists = push_lists(git, (attributed, main))
    changed = git("diff", "--name-only", "-z", "--no-renames", attributed, main)
    if lists is None or changed.returncode != 0:
        return None
    files = [f for f in changed.stdout.split("\0") if f]
    return sorted(
        host
        for host, paths in lists.items()
        if any(f == p or f.startswith(p.rstrip("/") + "/") for p in paths for f in files)
    )


def repository_facts(repo, main, entries):
    """What the git repository `repo` tells about the Main: commit `main`:
    its time, whether it descends from the host's attributed commit, and
    whose push-only paths changed since that commit."""
    git = lambda *a: run("git", "-C", repo, *a, check=False)  # noqa: E731
    facts = {}
    shown = git("show", "-s", "--format=%cI", main)
    if shown.returncode == 0:
        facts["mainTime"] = format_ts(parse_ts(shown.stdout.strip()))
    if isinstance(entries, Unreadable):
        return facts
    attributed = attributed_commit(entries)
    if attributed:
        facts["descends"] = {attributed: git("merge-base", "--is-ancestor", attributed, main).returncode == 0}
        hosts = push_hosts(git, attributed, main)
        if hosts is not None:
            facts["needsPush"] = {attributed: hosts}
    return facts


def host_facts(config, state, generation, entries, measured):
    darwin = sys.platform == "darwin"
    repo = (state.get("builder") or {}).get("repository_path") or ""
    facts = {"deploying": bool((state.get("deployer") or {}).get("is_deploying"))}
    main = main_of(generation.get("message"))
    if main and repo:
        facts.update(repository_facts(repo, main, entries))
    # The newest head of the followed branch comin fetched, from its one remote.
    status = (state.get("fetcher") or {}).get("git_repository_status") or {}
    remotes = status.get("remotes") or []
    if len(remotes) == 1:
        facts["headMain"] = main_of((remotes[0].get("main") or {}).get("commit_msg"))
    if config.get("laptop"):
        facts["idleSeconds"] = idle_seconds(darwin)
        facts["onAC"] = on_ac(darwin)
    if config.get("nixbotMetrics"):
        facts["queueDepth"] = read_metric(config["nixbotMetrics"], "nixbot_queue_depth")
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
        facts = {**facts, **repository_facts(fixture["repository"], main, entries)}
    result = decide(fixture["config"], facts, fixture.get("generation"), entries, now)
    with open(record, "a") as f:
        for line in result["append"]:
            f.write(json.dumps({**line, "ts": format_ts(now)}) + "\n")
    track_refusal(fixture["config"], fixture.get("generation"), result, now)
    print(json.dumps(result))
    return 0


# What a person does about a lasting refusal, by its code.
REFUSAL_HINTS = {
    "hold": "It converges once the hold expires or the session that set it runs `ssh fleet-deployer release {host}`.",
    "needs-push": "Push-deploy it (just host update-ask {host}) to send its secrets; it then converges.",
    "nixbot-busy": "It converges once nixbot has no build pending or running.",
}


# The refusals of a laptop in use, the gate working as designed; a laptop
# behind for long is ConvergenceBehind's to report.
LAPTOP_CODES = {"laptop-active", "laptop-battery"}


def refusal_step(config, held, generation, result, now):
    """The refusal state after this judgement and the post it calls for.

    held is the state the last judgement left, {uuid, deploy, main, since,
    posted}, or None. Returns (state, post): a state of None removes the
    file, and post is None or {title, message}, due once a refusal of one
    generation has lasted refusalPostAfter seconds and not yet posted. A
    judgement whose every refusal is a LAPTOP_CODES one keeps no state.
    """
    if generation is None:
        return held, None
    if result["accept"] or config.get("observeOnly"):
        return None, None
    codes = {code for code, _ in result["refusals"]}
    if codes and codes <= LAPTOP_CODES:
        return None, None
    if held is None or held.get("uuid") != generation["uuid"]:
        main = main_of(generation.get("message"))
        return {"uuid": generation["uuid"], "deploy": generation["deploy"], "main": main, "since": format_ts(now), "posted": False}, None
    if held["posted"] or (now - parse_ts(held["since"])).total_seconds() <= config["refusalPostAfter"]:
        return held, None
    host = config["host"]
    code, text = result["refusals"][0]
    main = (held["main"] or "?")[:12]
    hint = REFUSAL_HINTS.get(code, "Read `comin status` on {host}.").format(host=host)
    message = (
        f"{host} has refused generation {held['uuid']} (main {main}) since {held['since']}: {code}: {text}. "
        f"{hint} Log: /var/log/fleet-converge-gate.log on {host}."
    )
    return {**held, "posted": True}, {"title": f"{host} refuses main {main}", "message": message}


def send_post(config, post):
    """Post through the ntfy client the `post` file names; whether it went."""
    try:
        with open(config["post"]) as f:
            settings = json.load(f)
        argv = [settings["command"], post["message"], settings["topic"], "-H", "Priority: default", "-H", f"Title: {post['title']}"]
        subprocess.run(argv, env={**os.environ, "NTFY_TOKEN_FILE": settings["tokenFile"]}, check=True, timeout=30)
        return True
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as e:
        log(config, [f"fleet-converge-gate: {config['host']}: could not post the lasting refusal ({type(e).__name__}); the next run tries again"])
        return False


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
    if post is not None and not send_post(config, post):
        state = held
    if state is None:
        try:
            os.remove(path)
        except FileNotFoundError:
            pass
    elif state != held:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path + ".tmp", "w") as f:
            json.dump(state, f)
        os.replace(path + ".tmp", path)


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
    # A start merged into this run's job leaves its note for the next turn.
    while True:
        status = judge_once(config, take_hand_off(config))
        if status != 0 or not os.path.exists(config["afterBuild"]):
            return status


def judge_once(config, handed):
    try:
        state = await_submission(config, handed["uuid"]) if handed else comin_state(config)
    except COMIN_FAILURES as e:
        log(config, [f"fleet-converge-gate: {config['host']}: comin status failed ({type(e).__name__}); nothing judged"])
        return 1
    generation = pending_generation(state)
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
        now = datetime.now(timezone.utc)
        result = decide(config, facts, generation, entries, now)
        log(config, result["log"])
        if result["accept"]:
            accept(config, generation)
    for line in result["append"]:
        subprocess.run([config.get("appendCommand", "deploy-record-append"), json.dumps(line)], check=True)
    track_refusal(config, generation, result, now)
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
    path = config["afterBuild"]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + ".tmp", "w") as f:
        json.dump(note, f)
    os.replace(path + ".tmp", path)
    start = START_COMMAND["darwin" if darwin else "nixos"]
    try:
        subprocess.run(start, check=True, timeout=COMIN_TIMEOUT)
    except (OSError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as e:
        log(config, [f"fleet-converge-gate: {config['host']}: could not start the gate after the build of {note['uuid']} ({type(e).__name__}); the timer judges it"])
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
    log(config, [f"fleet-converge-gate: {config['host']}: comin did not submit generation {uuid or '(unnamed)'} within {wait} s of its build; judging what is pending"])
    if state is None:
        raise failure
    return state


def deployed_already(state, uuid):
    """Whether comin's last deployment is of the out path generation `uuid`
    built, so comin will not submit it."""
    out = next((g.get("out_path") for g in (state.get("store") or {}).get("generations") or [] if g.get("uuid") == uuid), None)
    deployment = ((state.get("deployer") or {}).get("deployment") or {}).get("generation") or {}
    return bool(out) and deployment.get("out_path") == out


def accept(config, generation):
    # comin accepts whatever generation is submitted, so the gate accepts only
    # if it is still the one judged; a comin that does not answer is not
    # accepted for.
    host = config["host"]
    try:
        current = pending_generation(comin_state(config, timeout=COMIN_TIMEOUT))
    except COMIN_FAILURES as e:
        log(config, [f"fleet-converge-gate: {host}: comin status failed before the acceptance ({type(e).__name__}); not accepting"])
        return
    if current != generation:
        log(config, [f"fleet-converge-gate: {host}: the pending generation changed while it was judged"])
        return
    # fleet-converge-health derives the same id from COMIN_GENERATION.
    watch_id = generation["uuid"].replace("-", "")[:12]
    # The line the watcher appends when it returns the host, rejected by the
    # health check or unconfirmed.
    rejected = {"host": host, "rejected": generation["deploy"], "commit": main_of(generation["message"])}
    arm(config, watch_id, [watch_id, str(config["activationWait"]), str(config["confirmWindow"]), json.dumps(rejected)])
    try:
        subprocess.run([config.get("cominCommand", "comin"), "confirmation", "accept"], check=True, timeout=COMIN_TIMEOUT)
    except subprocess.TimeoutExpired:
        log(config, [f"fleet-converge-gate: {host}: comin confirmation accept did not answer within {COMIN_TIMEOUT} s"])
        return
    await_deployment_start(config, generation["uuid"])


def arm(config, watch_id, args, darwin=sys.platform == "darwin"):
    """Record what has failed for fleet-converge-health, then arm the
    watcher: a launchd job on darwin, a systemd transient unit otherwise."""
    watch = config.get("watchCommand", "fleet-deploy-watch")
    if not darwin:
        subprocess.run(["systemctl", "stop", "fleet-deploy-watch-*"], check=False)
    # fleet-converge-health judges only what failed after this.
    if config.get("failedAtArm"):
        os.makedirs(os.path.dirname(config["failedAtArm"]), exist_ok=True)
        with open(config["failedAtArm"], "w") as f:
            json.dump({"id": watch_id, **failed_now(darwin)}, f)
    if darwin:
        subprocess.run([watch, "--arm", *args], check=True)
    else:
        subprocess.run(["systemd-run", "--quiet", "--collect", "--unit", f"fleet-deploy-watch-{watch_id}", watch, *args], check=True)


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
    """Keep the record's lock until comin shows the accepted generation as its
    deployment or the one it is about to deploy, so a deployer's comin wait
    that follows sees it. The deployment itself is not waited for: its
    activation appends through deploy-record-append, which needs the lock."""
    wait = config.get("deploymentStartWait", 30)
    deadline = time.monotonic() + wait
    while True:
        remaining = deadline - time.monotonic()
        try:
            deployer = comin_state(config, timeout=max(0.1, min(COMIN_TIMEOUT, remaining))).get("deployer") or {}
        except COMIN_FAILURES:
            deployer = {}
        started = ((deployer.get("deployment") or {}).get("generation") or {}).get("uuid")
        queued = (deployer.get("generation_to_deploy") or {}).get("uuid")
        if uuid in (started, queued):
            return
        if time.monotonic() >= deadline:
            log(config, [f"fleet-converge-gate: {config['host']}: comin did not start generation {uuid} within {wait} s of its acceptance"])
            return
        time.sleep(0.5)


if __name__ == "__main__":
    sys.exit(main())
