"""comin-idle-wait: wait until nothing on a host is deploying or returning it.

    comin-idle-wait [--sudo] [--prefix <text>] <host> <wait> <probe-timeout> <command>...

<command> runs one shell command on the host, as `ssh <target>` does; the
program appends the status read as its last argument, prefixed with `sudo`
under --sudo, so it runs as root. The host is idle when one read finds no
rollback watcher (fleet-deploy-watch) running, then comin with nothing in
progress, and then, on NixOS, no switch-to-configuration holding its lock.
Exit 0 once it is; exit 4 when it is still busy after <wait>
seconds, with the reason on stdout, which for a running watcher also gives the
command that ends it on purpose. With a <wait> of 0 one read decides. Each
change in what keeps the host busy is reported on stderr, each line led by
<text>.

fleet-converge-gate starts the watcher before comin accepts a release, and the
watcher runs until the release's verdict, or until it has returned the host.
So a caller that has written its hold, after which the gate accepts nothing,
finds the watcher of every accepted release, also where comin's own status
reads idle. That is before it marks the deployment started, and after a failed
one while the watcher returns the host. A release comin starts only after its
watcher gave up waiting for an activation is not seen before its switch runs.

A switch can outlast its watcher, which waits for it only so long, and the
deploy that started it then reads as finished. A deploy that begins meanwhile
sets the system profile and fails on the lock before it writes the boot entry.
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
# The file switch-to-configuration locks for its whole run, as its filesystem's
# device and its inode, and the kernel's table of locks, both read without taking
# the lock: that, even for an instant, fails a switch starting then. The file
# is absent when nothing has switched since the start; on darwin nothing takes
# such a lock.
SWITCH_LOCK = "/run/nixos/switch-to-configuration.lock"
SWITCH = (
    f'if [ "$(uname -s)" != Darwin ] && [ -e {SWITCH_LOCK} ]; then '
    f'{{ stat -c "%Hd %Ld %i" {SWITCH_LOCK} && cat /proc/locks; }} || echo unreadable; fi'
)
# What starts another is read before it, so that whatever started since shows in
# a later part. The watchers first: comin starts a release while its watcher
# runs, so with no watcher left comin has started it and reads busy until it is
# done. The switch last: a watcher and a release each start one, which can
# outlast both, while no switch arms a watcher, and a comin that a switch
# restarts deploys nothing under the caller's hold.
# The empty line ends a comin status that ends without one.
SEPARATOR = "-- comin"
SWITCH_SEPARATOR = "-- switch"
STATUS = f'{WATCHERS}; echo "{SEPARATOR}"; {COMIN_STATUS}; echo; echo "{SWITCH_SEPARATOR}"; {SWITCH}'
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


def running_switch(lines):
    """The process id of the switch that holds its lock, None when none does,
    or `unreadable`. The table gives a lock as `<n>: FLOCK ADVISORY WRITE <pid>
    <major>:<minor>:<inode> ...`, the device in hex and each half with two
    digits or more; inode numbers repeat between filesystems. A shared lock is
    a deploy or the gate trying whether a switch runs."""
    if not lines:
        return None
    try:
        major, minor, inode = map(int, lines[0].split())
    except ValueError:
        return "unreadable"
    held = f"{major:02x}:{minor:02x}:{inode}"
    for line in lines[1:]:
        fields = line.split()
        if fields[1:2] == ["FLOCK"] and fields[3:4] == ["WRITE"] and fields[5:6] == [held]:
            return fields[4]
    return "unreadable" if lines[-1] == "unreadable" else None


def read(command, timeout):
    """One read of the host: (running watchers, comin's work, running switch).
    A read that does not answer in time or fails counts as comin's work."""
    try:
        status = subprocess.run(command, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return [], "an unanswered comin status", None
    lines = status.stdout.splitlines()
    if status.returncode != 0 or SEPARATOR not in lines or SWITCH_SEPARATOR not in lines:
        return [], "an unreadable comin status", None
    at, to = lines.index(SEPARATOR), lines.index(SWITCH_SEPARATOR)
    return running_watchers(lines[:at]), comin_work("\n".join(lines[at + 1:to]).strip()), running_switch(lines[to + 1:])


def ending(host, watchers):
    """The command that ends the running watchers, and what follows. The
    watcher takes either command's SIGTERM as its end: it closes its verdict
    and does not start a return, but a return it has begun is cut off."""
    command = f"launchctl bootout {watchers[0]}" if "/" in watchers[0] else f"systemctl stop {' '.join(watchers)}"
    return (f"to end the watcher on purpose, run as root on {host}: {command}; after that nothing returns {host} "
            "to its previous system, and a return already under way may stop partway")


def reason(host, watchers, work, switch, ended):
    """What keeps the host busy, in the past tense once the wait has ended."""
    parts = []
    if watchers is None:
        parts.append(f"the state of the rollback watcher on {host} could not be read")
    elif watchers:
        parts.append(f"the rollback watcher {', '.join(w.split('/')[-1] for w in watchers)} {'ran' if ended else 'runs'} on {host}")
    if work is not None:
        parts.append(f"comin on {host} {'had' if ended else 'has'} {work} in progress")
    if switch == "unreadable":
        parts.append(f"whether a switch-to-configuration runs on {host} could not be read")
    elif switch is not None:
        parts.append(f"a switch-to-configuration (process {switch}) {'ran' if ended else 'runs'} on {host}")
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
        if found == ([], None, None):
            return 0
        left = deadline - time.monotonic()
        if left <= 0:
            watchers, switch = found[0], found[2]
            message = f"{reason(host, *found, ended=True)} for {wait} s"
            if watchers:
                message += f"; {ending(host, watchers)}"
            if switch is not None and switch != "unreadable":
                message += f"; to see what the switch waits for, run as root on {host}: systemctl status {switch}"
            print(message)
            return BUSY
        if found != last:
            print(f"{prefix}{reason(host, *found, ended=False)}; waiting", file=sys.stderr, flush=True)
            last = found
        time.sleep(min(POLL, left))


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
