"""comin-idle-wait: wait until comin on a host has nothing in progress.

    comin-idle-wait [--sudo] [--prefix <text>] <host> <wait> <probe-timeout> <command>...

<command> runs one shell command on the host, as `ssh <target>` does; the
program appends the status read as its last argument, prefixed with `sudo`
under --sudo, so it runs as root. Exit 0 once comin is idle; exit 4 when it
is still busy after <wait> seconds, with the reason on stdout. Each change in
what comin has in progress is reported on stderr, each line led by <text>.
"""

import json
import shlex
import subprocess
import sys
import time

COMIN = "/run/current-system/sw/bin/comin"
# comin's state as JSON, `absent` on a host without comin, `not-running` when
# its daemon does not answer.
COMIN_STATUS = f"if [ -x {COMIN} ]; then {COMIN} status --json || echo not-running; else echo absent; fi"
POLL = 5
# How long a status read may take beyond the connection's own timeout.
MARGIN = 30
BUSY = 4
USAGE = "usage: comin-idle-wait [--sudo] [--prefix <text>] <host> <wait> <probe-timeout> <command>..."


def busy(command, timeout):
    """What comin has in progress, or None when it is idle, not running or
    not installed. A read that does not answer in time or cannot be read is
    busy."""
    try:
        status = subprocess.run(command, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return "an unanswered comin status"
    text = status.stdout.strip()
    if status.returncode != 0:
        return "an unreadable comin status"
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
    command = [*command, ("sudo " if sudo else "") + f"sh -c {shlex.quote(COMIN_STATUS)}"]
    deadline = time.monotonic() + wait
    last = None
    while True:
        # No read outlasts the wait by more than the connection's timeout.
        left = max(0, deadline - time.monotonic())
        found = busy(command, probe_timeout + min(MARGIN, left))
        if found is None:
            return 0
        left = deadline - time.monotonic()
        if left <= 0:
            print(f"comin on {host} had {found} in progress for {wait} s")
            return BUSY
        if found != last:
            print(f"{prefix}comin on {host} has {found} in progress; waiting", file=sys.stderr, flush=True)
            last = found
        time.sleep(min(POLL, left))


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
