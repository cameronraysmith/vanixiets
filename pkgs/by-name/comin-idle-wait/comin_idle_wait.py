"""comin-idle-wait: wait until nothing on a host is deploying or returning it.

    comin-idle-wait [--sudo] [--prefix <text>] <host> <wait> <probe-timeout> <command>...

<command> runs one shell command on the host, as `ssh <target>` does; the
program appends the status read as its last argument, prefixed with `sudo`
under --sudo, so it runs as root. The host is idle when one read finds no
rollback watcher (fleet-deploy-watch) running and then comin with nothing in
progress. Exit 0 once it is; exit 4 when it is still busy after <wait>
seconds, with the reason on stdout, which for a running watcher also gives the
command that ends it on purpose. With a <wait> of 0 one read decides. Each
change in what keeps the host busy is reported on stderr, each line led by
<text>.

fleet-converge-gate starts the watcher before comin accepts a release, and the
watcher runs until the release's verdict, or until it has returned the host.
So a caller that has written its hold, after which the gate accepts nothing,
finds the watcher of every accepted release, also where comin's own status
reads idle: before it marks the deployment started, and after a failed one
while the watcher returns the host. A release comin starts only after its
watcher gave up waiting for an activation is not seen.
"""

import json
import shlex
import subprocess
import sys
import time

# The watchers that run, one `<name> <load> <active> ...` line each as
# systemctl prints them, or `unreadable`. Without --all systemctl lists a unit
# that is active, starting, stopping or has a job queued, and one that failed.
# On darwin the watcher is the one launchd job /etc/fleet-deploy-watch names,
# printed as <domain>/<label> and running while it is loaded; launchctl exits
# 113 for a job that is not.
WATCH = "/etc/fleet-deploy-watch"
WATCHERS = (
    'if [ "$(uname -s)" = Darwin ]; then '
    f"if [ -e {WATCH}/label ] || [ -L {WATCH}/label ]; then "
    f"domain=$(cat {WATCH}/domain) && label=$(cat {WATCH}/label) && "
    '{ launchctl print "$domain/$label" >/dev/null 2>&1; '
    'case $? in 0) echo "$domain/$label loaded active" ;; 113) ;; *) false ;; esac; } || echo unreadable; fi; '
    'else systemctl list-units --plain --no-legend "fleet-deploy-watch-*" || echo unreadable; fi'
)
COMIN = "/run/current-system/sw/bin/comin"
# comin's state as JSON, `absent` on a host without comin, `not-running` when
# its daemon does not answer.
COMIN_STATUS = f"if [ -x {COMIN} ]; then {COMIN} status --json || echo not-running; else echo absent; fi"
# The watchers first: comin starts a release while its watcher runs, so with
# no watcher left comin has started it and reads busy until it is done. Read
# the other way round, comin could read idle just before it starts and the
# watcher end, confirmed, before its own read, with comin still finishing.
SEPARATOR = "-- comin"
STATUS = f'{WATCHERS}; echo "{SEPARATOR}"; {COMIN_STATUS}'
POLL = 5
# How long a status read may take beyond the connection's own timeout.
MARGIN = 30
BUSY = 4
USAGE = "usage: comin-idle-wait [--sudo] [--prefix <text>] <host> <wait> <probe-timeout> <command>..."


def running_watchers(lines):
    """The names of the watchers that run, or None when they cannot be read."""
    rows = [line.split() for line in lines if line.strip()]
    if any(len(row) < 3 for row in rows):
        return None
    return [row[0].removesuffix(".service") for row in rows if row[2] != "failed"]


def comin_work(text):
    """What comin has in progress, or None when it is idle, not running or
    not installed. A state that cannot be read is work."""
    if text in ("absent", "not-running"):
        return None
    try:
        state = json.loads(text)
        builder = state.get("builder") or {}
        deployer = state.get("deployer") or {}
        deployment = deployer.get("deployment") or {}
    except (ValueError, AttributeError):
        return "an unreadable comin status"
    phases = [phase for phase, on in (
        ("evaluation", builder.get("is_evaluating") is True),
        ("build", builder.get("is_building") is True),
        ("deployment", deployer.get("is_deploying") is True or deployment.get("status") == "running"),
        # A generation comin was told to deploy and has not started yet.
        ("pending deployment", deployer.get("generation_to_deploy") is not None),
    ) if on]
    return " and ".join(f"a {phase}" for phase in phases) or None


def read(command, timeout):
    """One read of the host: (running watchers, comin's work). A read that
    does not answer in time or fails counts as comin's work."""
    try:
        status = subprocess.run(command, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return [], "an unanswered comin status"
    lines = status.stdout.splitlines()
    if status.returncode != 0 or SEPARATOR not in lines:
        return [], "an unreadable comin status"
    at = lines.index(SEPARATOR)
    return running_watchers(lines[:at]), comin_work("\n".join(lines[at + 1:]).strip())


def ending(host, watchers):
    """The command that ends the running watchers, and what follows. The
    watcher takes either command's SIGTERM as its end: it closes its verdict
    and does not start a return, but a return it has begun is cut off."""
    command = f"launchctl bootout {watchers[0]}" if "/" in watchers[0] else f"systemctl stop {' '.join(watchers)}"
    return (f"to end the watcher on purpose, run as root on {host}: {command}; after that nothing returns {host} "
            "to its previous system, and a return already under way may stop partway")


def reason(host, watchers, work, ended):
    """What keeps the host busy, in the past tense once the wait has ended."""
    parts = []
    if watchers is None:
        parts.append(f"the state of the rollback watcher on {host} could not be read")
    elif watchers:
        parts.append(f"the rollback watcher {', '.join(w.split('/')[-1] for w in watchers)} {'ran' if ended else 'runs'} on {host}")
    if work is not None:
        parts.append(f"comin on {host} {'had' if ended else 'has'} {work} in progress")
    return " and ".join(parts)


def main(argv):
    sudo, prefix = False, ""
    while argv[:1] in (["--sudo"], ["--prefix"]):
        if argv[0] == "--sudo":
            sudo, argv = True, argv[1:]
        elif len(argv) > 1:
            prefix, argv = argv[1], argv[2:]
        else:
            break
    if len(argv) < 4 or not argv[1].isdigit() or not argv[2].isdigit():
        print(USAGE, file=sys.stderr)
        return 2
    host, wait, probe_timeout, command = argv[0], int(argv[1]), int(argv[2]), argv[3:]
    command = [*command, ("sudo " if sudo else "") + f"sh -c {shlex.quote(STATUS)}"]
    deadline = time.monotonic() + wait
    last = None
    while True:
        # No read outlasts the wait by more than the connection's timeout.
        left = max(0, deadline - time.monotonic())
        found = read(command, probe_timeout + min(MARGIN, left))
        if found == ([], None):
            return 0
        left = deadline - time.monotonic()
        if left <= 0:
            watchers = found[0]
            print(f"{reason(host, *found, ended=True)} for {wait} s" + (f"; {ending(host, watchers)}" if watchers else ""))
            return BUSY
        if found != last:
            print(f"{prefix}{reason(host, *found, ended=False)}; waiting", file=sys.stderr, flush=True)
            last = found
        time.sleep(min(POLL, left))


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
