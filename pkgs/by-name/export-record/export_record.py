"""export-record: record which public commit each push to a monorepo's main became.

  export-record --repository OWNER/NAME --member NAME --path DIRECTORY --logs DIRECTORY --clone DIRECTORY --out FILE

A monorepo publishes the directory of a member as the history of a repository of
its own. After each push to main that nixbot built, its effect `publish-<member>`
does this and prints
  PUBLISHED member=<member> here=<commit of the monorepo> there=<public commit> state=...
The state is `pushed`, or `same` or `behind-<n>` when the public repository
held that export already. With any other state, or without the line, the effect
published nothing. Each push gets one line in the file of --out once an effect
has published it:
  {"project", "source_commit", "public_commit", "changed", "ts"}
where `source_commit` is main after the push, `public_commit` the commit of the
public repository that the effect names, `changed` whether a commit of the push
touched the member's directory, and `ts` when the effect ended. A push whose own
effect published nothing gets the public commit of the next one that did, so
several pushes can share a public commit.

The pushes and the effects come from nixbot's database, which psql finds through
its environment; the printed lines from nixbot's logs, one `<id>.zst` for each
effect; the order of the commits from nixbot's bare clone. All three are only
read. A run writes whatever the file lacks and nixbot still holds, so a missed
run loses nothing. The first push that nixbot knows has no line, because nothing
says where it began.
"""

import argparse
import json
import os
import pathlib
import re
import subprocess
import sys

import zstandard

QUERY = """
SET default_transaction_read_only = on;
SET timezone = 'UTC';
WITH project AS (
  SELECT id, forge, forge_repo_id, default_branch FROM projects
  WHERE owner || '/' || name = :'repository'
), push AS (
  SELECT w.payload ->> 'commit_sha' AS commit, min(w.created_at) AS pushed_at
  FROM work_queue w JOIN project p
    ON w.payload ->> 'forge' = p.forge AND w.payload ->> 'forge_repo_id' = p.forge_repo_id
    AND w.payload ->> 'branch' = p.default_branch
  WHERE w.kind = 'change' AND w.payload ->> 'pr_number' IS NULL AND w.payload ->> 'tag' IS NULL
  GROUP BY 1
), effect AS (
  SELECT e.id, e.finished_at
  FROM effect_runs e JOIN project p ON p.id = e.project_id
  WHERE e.kind = 'push' AND e.status = 'succeeded'
    AND regexp_replace(e.name, '^.*[.]', '') = 'publish-' || :'member'
)
SELECT json_build_object(
  'pushes', (SELECT coalesce(json_agg(json_build_object('commit', commit, 'at', to_char(pushed_at, :'form')) ORDER BY pushed_at, commit), '[]') FROM push),
  'effects', (SELECT coalesce(json_agg(json_build_object('id', id, 'at', to_char(finished_at, :'form')) ORDER BY finished_at, id), '[]') FROM effect));
"""
# Fixed width, so the texts sort as the times do.
FORM = 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'


def ask(repository, member):
    variables = {"repository": repository, "member": member, "form": FORM}
    command = ["psql", "-XAtq", "-v", "ON_ERROR_STOP=1", *(f"--set={name}={value}" for name, value in variables.items())]
    return json.loads(subprocess.run(command, input=QUERY, stdout=subprocess.PIPE, text=True, check=True).stdout)


def git(clone, *args):
    # The clone lacks files' contents; without them nothing here is fetched.
    environment = os.environ | {"GIT_NO_LAZY_FETCH": "1"}
    return subprocess.run(["git", f"--git-dir={clone}", *args], env=environment, stdout=subprocess.PIPE, text=True, check=True).stdout.split()


def exported(log, member):
    """The monorepo's commit and the public one that the effect's log names, or None."""
    try:
        f = open(log, "rb")
    except FileNotFoundError:
        return None
    with f:
        text = zstandard.ZstdDecompressor().stream_reader(f, read_across_frames=True).read().decode(errors="replace")
    line = re.compile(rf"^PUBLISHED member={re.escape(member)} here=([0-9a-f]{{40}}) there=([0-9a-f]{{40}}) state=(?:pushed|same|behind-[0-9]+)\b", re.M)
    found = line.findall(text)
    return found[-1] if found else None


def recorded(path):
    """The pushes that the file holds; a line that was cut off holds none."""
    commits = set()
    if os.path.isfile(path):
        for line in pathlib.Path(path).read_text().splitlines():
            try:
                commits.add(json.loads(line)["source_commit"])
            except ValueError:
                continue
    return commits


def append(path, rows):
    """All lines in one write, on a line of their own after one that was cut off."""
    lines = "".join(json.dumps(row) + "\n" for row in rows)
    if os.path.isfile(path) and pathlib.Path(path).read_text()[-1:] not in ("", "\n"):
        lines = "\n" + lines
    with open(path, "a") as f:
        f.write(lines)


def rows(args, known):
    """The new lines, and the commits of the pushes that no effect has published."""
    nixbot = ask(args.repository, args.member)
    pushes = nixbot["pushes"]
    waiting = [(before["commit"], push) for before, push in zip(pushes, pushes[1:]) if push["commit"] not in known]
    if not waiting:
        return [], []
    exports = []
    for effect in nixbot["effects"]:
        # No effect that ended before a push can have exported it.
        if effect["at"] >= waiting[0][1]["at"]:
            commits = exported(os.path.join(args.logs, f"{effect['id']}.zst"), args.member)
            if commits:
                exports.append((*commits, effect["at"]))
    place = {commit: n for n, commit in enumerate(git(args.clone, "rev-list", "--first-parent", "--reverse", "refs/heads/main"))}

    def holds(here, commit):
        # A commit that main no longer has is exported by its own effect alone.
        return here == commit or (commit in place and place.get(here, -1) > place[commit])

    new, left = [], []
    for before, push in waiting:
        commit = push["commit"]
        export = next((e for e in exports if holds(e[0], commit)), None)
        if export is None:
            left.append(commit)
            continue
        touched = git(args.clone, "rev-list", "--max-count=1", "--full-history", f"{before}..{commit}", "--", args.path)
        new.append({"project": args.member, "source_commit": commit, "public_commit": export[1], "changed": bool(touched), "ts": export[2]})
    return new, left


def main():
    parser = argparse.ArgumentParser(prog="export-record", description="Record which public commit each push to a monorepo's main became.")
    parser.add_argument("--repository", required=True, help="the monorepo, as nixbot names it")
    parser.add_argument("--member", required=True, help="the member whose exports are recorded")
    parser.add_argument("--path", required=True, help="the member's directory in the monorepo")
    parser.add_argument("--logs", required=True, help="nixbot's directory of the effects' logs")
    parser.add_argument("--clone", required=True, help="nixbot's bare clone of the monorepo")
    parser.add_argument("--out", required=True, help="JSON-lines file of the exports")
    args = parser.parse_args()
    new, left = rows(args, recorded(args.out))
    if new:
        append(args.out, new)
        print(f"export-record: {len(new)} pushes recorded, {len(left)} not published{': ' if left else ''}{' '.join(left)}", file=sys.stderr)


if __name__ == "__main__":
    main()
