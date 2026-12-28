"""tag-push-probe <repositories.json> <state.json> <out.prom>

Writes when a tag was pushed to a repository, read from the pushes nixbot
logs in this host's journal; journalctl comes from the caller's PATH.
repositories.json maps GitHub's repository id to owner/name, for the
repositories whose tags are reported.

A line that cannot be read is passed over, printed and counted in
vanixiets_tag_push_unread_lines, for this run alone.
"""

import datetime
import json
import os
import subprocess
import sys
import time

FIRST_LOOK = 2 * 86400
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
        sys.exit(f"tag-push-probe: journalctl exited {run.returncode}: {run.stderr}")
    return run.stdout.splitlines()


def seconds(timestamp):
    return datetime.datetime.fromisoformat(timestamp).timestamp()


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
        state = {"until": now - FIRST_LOOK, "tags": []}
    tags = {tuple(key): at for *key, at in state["tags"] if at > now - TAG_KEPT}

    unread = []
    # A second read of the last minute finds a line that reached the journal late.
    for line in journal("nixbot.service", state["until"] - 60, '"event": "ChangeRequest"'):
        try:
            event = json.loads(line)
            repository = repositories.get(event["repo_id"])
            at = seconds(event["ts"])
            tag = event.get("tag")
            if repository and tag is not None:
                tags[repository, tag, event["sha"]] = at
        except (AttributeError, KeyError, TypeError, ValueError):
            unread.append(line)
    for line in unread:
        print(f"tag-push-probe: cannot read {line!r}", file=sys.stderr)

    unread_name = "vanixiets_tag_push_unread_lines"
    name = "vanixiets_tag_push_timestamp_seconds"
    text = f"# HELP {unread_name} Journal lines the last run could not read.\n# TYPE {unread_name} gauge\n{unread_name} {len(unread)}\n"
    text += f"# HELP {name} When a tag was pushed to a repository whose tags are reported.\n# TYPE {name} gauge\n"
    for (repository, tag, sha), at in sorted(tags.items()):
        # git allows a quote in a tag's name, but no backslash or newline.
        quoted = tag.replace('"', '\\"')
        text += f'{name}{{repository="{repository}",tag="{quoted}",commit="{sha}"}} {at:.0f}\n'
    write(prom, text)
    write(state_file, json.dumps({"until": now, "tags": [[*key, at] for key, at in tags.items()]}))


if __name__ == "__main__":
    main()
