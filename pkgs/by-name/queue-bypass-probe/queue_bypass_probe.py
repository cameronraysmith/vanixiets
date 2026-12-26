"""queue-bypass-probe <repositories.json> <state.json> <out.prom> [<owner/name>...]

Compares the pushes to main that GitHub reported to nixbot with the commits
gitea-mq landed, both read from this host's journal; journalctl comes from the
caller's PATH. repositories.json maps GitHub's repository id to owner/name.
Of the repositories named after the files it also reports every pushed tag.

A repository counts from the first landing on: before it, every push to its
main is an ordinary one; its tags count from the first run on. A line that
cannot be read is passed over, printed and counted in
vanixiets_queue_bypass_unread_lines, for this run alone.
"""

import datetime
import json
import os
import re
import subprocess
import sys
import time

FIRST_LOOK = 7 * 86400
# gitea-mq logs an ordinary landing within seconds of its push, but that of a
# native stack only once GitHub has merged each of its pull requests.
SETTLE = 300
# How much older than a push its landing may be, as when GitHub reports late.
LANDED_BEFORE = 3600
LANDED = re.compile(r'^time=(\S+) .*msg="batch landed".* sha=([0-9a-f]{40})( |$)')
# GitHub merges a native stack itself, into commits the queue never names.
STACK = ' via="stack merge"'
TAG_KEPT = 2 * 86400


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


def seconds(timestamp):
    return datetime.datetime.fromisoformat(timestamp).timestamp()


def write(path, text):
    with open(f"{path}.tmp", "w") as out:
        out.write(text)
    os.replace(f"{path}.tmp", path)


def main():
    repositories_file, state_file, prom, *tagged = sys.argv[1:]
    with open(repositories_file) as f:
        repositories = json.load(f)
    now = time.time()
    try:
        with open(state_file) as f:
            state = json.load(f)
    except FileNotFoundError:
        state = {"until": now - FIRST_LOOK, "served": [], "outside": {}}
    until = now - SETTLE
    # A state written before tags were reported has none.
    tags = {tuple(key): at for *key, at in state.get("tags", []) if at > now - TAG_KEPT}

    unread = []
    landed, stacks = set(), []
    for line in journal("gitea-mq.service", state["until"] - LANDED_BEFORE, 'msg="batch landed"'):
        try:
            at, sha, _ = LANDED.search(line).groups()
            if STACK in line:
                stacks.append(seconds(at))
            landed.add(sha)
        except (AttributeError, ValueError):
            unread.append(line)
    pushes = []
    for line in journal("nixbot.service", state["until"], '"event": "ChangeRequest"'):
        try:
            event = json.loads(line)
            repository = repositories.get(event["repo_id"])
            at = seconds(event["ts"])
            # `branch` holds a pushed tag's name too, which may be "main".
            tag = event.get("tag")
            if repository and event["pr"] is None and state["until"] < at <= until:
                if tag is not None and repository in tagged:
                    tags[repository, tag, event["sha"]] = at
                if tag is None and event["branch"] == "main":
                    pushes.append((at, repository, event["sha"]))
        except (AttributeError, KeyError, TypeError, ValueError):
            unread.append(line)
    for line in unread:
        print(f"queue-bypass-probe: cannot read {line!r}", file=sys.stderr)
    for at, repository, sha in sorted(pushes):
        if sha in landed or any(done - SETTLE <= at <= done + SETTLE for done in stacks):
            if repository not in state["served"]:
                state["served"].append(repository)
        elif repository in state["served"]:
            state["outside"][repository] = {"commit": sha, "time": at}
    state["until"] = until
    state["tags"] = [[*key, at] for key, at in tags.items()]

    name = "vanixiets_queue_outside_push_timestamp_seconds"
    series = [
        f'{name}{{repository="{repository}",commit="{last["commit"]}"}} {last["time"]:.0f}\n'
        for repository, last in sorted(state["outside"].items())
    ]
    unread_name = "vanixiets_queue_bypass_unread_lines"
    series.append(f"# HELP {unread_name} Journal lines the last run could not read.\n# TYPE {unread_name} gauge\n{unread_name} {len(unread)}\n")
    tag_name = "vanixiets_tag_push_timestamp_seconds"
    series.append(f"# HELP {tag_name} When a tag was pushed to a repository whose tags are reported.\n# TYPE {tag_name} gauge\n")
    for (repository, tag, sha), at in sorted(tags.items()):
        # git allows a quote in a tag's name, but no backslash or newline.
        quoted = tag.replace('"', '\\"')
        series.append(f'{tag_name}{{repository="{repository}",tag="{quoted}",commit="{sha}"}} {at:.0f}\n')
    write(prom, f"# HELP {name} When main last moved to a commit the merge queue did not land.\n# TYPE {name} gauge\n" + "".join(series))
    write(state_file, json.dumps(state))


if __name__ == "__main__":
    main()
