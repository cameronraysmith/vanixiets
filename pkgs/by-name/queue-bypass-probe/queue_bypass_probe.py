"""queue-bypass-probe <repositories.json> <state.json> <out.prom>

Compares the pushes to main that GitHub reported to nixbot with the commits
gitea-mq landed, both read from this host's journal; journalctl comes from the
caller's PATH. repositories.json maps GitHub's repository id to owner/name.

A repository counts from the first landing on: before it, every push to its
main is an ordinary one.
"""

import datetime
import json
import os
import re
import subprocess
import sys
import time

FIRST_LOOK = 7 * 86400
# gitea-mq logs a landing within seconds of its push.
SETTLE = 120
# How much older than a push its landing may be, as when GitHub reports late.
LANDED_BEFORE = 3600
LANDED = re.compile(r'msg="batch landed".* sha=([0-9a-f]{40})( |$)')


def journal(unit, since, pattern):
    """The unit's lines since then that match the pattern."""
    run = subprocess.run(
        ["journalctl", "--quiet", "--no-pager", "--output=cat", f"--unit={unit}", f"--since=@{int(since)}", f"--grep={pattern}"],
        capture_output=True, text=True,
    )
    # journalctl exits 1 both without a match and when it cannot read the
    # journal, and only then says why.
    if run.returncode not in (0, 1) or run.stderr:
        sys.exit(f"queue-bypass-probe: journalctl exited {run.returncode}: {run.stderr}")
    return run.stdout.splitlines()


def write(path, text):
    with open(f"{path}.tmp", "w") as out:
        out.write(text)
    os.replace(f"{path}.tmp", path)


def main():
    repositories_file, state_file, prom = sys.argv[1:]
    with open(repositories_file) as f:
        repositories = json.load(f)
    now = time.time()
    try:
        with open(state_file) as f:
            state = json.load(f)
    except FileNotFoundError:
        state = {"until": now - FIRST_LOOK, "served": [], "outside": {}}
    until = now - SETTLE

    landed = {
        m[1]
        for m in map(LANDED.search, journal("gitea-mq.service", state["until"] - LANDED_BEFORE, 'msg="batch landed"'))
        if m
    }
    pushes = []
    for line in journal("nixbot.service", state["until"], '"event": "ChangeRequest"'):
        event = json.loads(line)
        repository = repositories.get(event["repo_id"])
        at = datetime.datetime.fromisoformat(event["ts"]).timestamp()
        if repository and event["pr"] is None and event["branch"] == "main" and state["until"] < at <= until:
            pushes.append((at, repository, event["sha"]))
    for at, repository, sha in sorted(pushes):
        if sha in landed:
            if repository not in state["served"]:
                state["served"].append(repository)
        elif repository in state["served"]:
            state["outside"][repository] = {"commit": sha, "time": at}
    state["until"] = until

    name = "vanixiets_queue_outside_push_timestamp_seconds"
    series = [
        f'{name}{{repository="{repository}",commit="{last["commit"]}"}} {last["time"]:.0f}\n'
        for repository, last in sorted(state["outside"].items())
    ]
    write(prom, f"# HELP {name} When main last moved to a commit the merge queue did not land.\n# TYPE {name} gauge\n" + "".join(series))
    write(state_file, json.dumps(state))


if __name__ == "__main__":
    main()
