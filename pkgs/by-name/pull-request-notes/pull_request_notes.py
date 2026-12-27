"""Record in git notes the pull request that landed each commit on main.

Each commit a merged pull request landed on the base branch gets a note under
refs/notes/pull-requests with one line per pull request:

    Pull-Request: https://github.com/<owner>/<repo>/pull/<number>

The pull requests come from GitHub's associatedPullRequests, which also
resolves commits a rebase or squash merge rewrote; only merged pull requests
whose base is --base count. Notes are only ever added or appended to: a line
already in a commit's note is never written again, so a rerun over the same
commits adds nothing, and pushes nothing unless the local ref holds notes the
remote lacks.

Given a rev-list range, the commits examined are that range. Otherwise they
are the commits of --rev that no noted commit reaches. After the first full
run those are the commits of the pushes since the last run that recorded
anything, so a run that failed is caught up by the next.

The run fetches the remote's notes ref, writes every new note in one notes
commit through git fast-import, and pushes the ref without force whenever it
is ahead of the remote's. With --no-push the run stops before the push, leaving
the notes for review in the local ref, which a later run pushes. A rejected
push is followed by one fetch, a `git notes merge -s cat_sort_uniq` of the
remote's notes, and one more push; a second rejection ends the run with
status 1. The API token is read from GITHUB_TOKEN.
"""

import argparse
import concurrent.futures
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request

NOTES_REF = "refs/notes/pull-requests"
# The remote's notes, fetched for the duration of a run. Under refs/notes/,
# since `git notes merge` names its argument relative to it.
FETCHED_REF = "refs/notes/pull-requests-fetched"
PREFIX = "Pull-Request: "


def fail(message):
    print(f"pull-request-notes: {message}", file=sys.stderr)
    sys.exit(1)


def git(*args, stdin=None, check=True):
    result = subprocess.run(
        ["git", *args], input=stdin, capture_output=True, text=True
    )
    if check and result.returncode != 0:
        fail(f"git {' '.join(args)}: {result.stderr.strip()}")
    return result


def resolve(ref):
    result = git("rev-parse", "--verify", "--quiet", ref, check=False)
    return result.stdout.strip() or None


def is_ancestor(a, b):
    return git("merge-base", "--is-ancestor", a, b, check=False).returncode == 0


def fetch_notes(remote):
    """Fetches the remote's notes ref into FETCHED_REF; False if it has none."""
    listed = git("ls-remote", "--refs", remote, NOTES_REF).stdout
    if not listed.strip():
        git("update-ref", "-d", FETCHED_REF, check=False)
        return False
    # --no-filter: in a partial clone the notes' trees and blobs would
    # otherwise each be fetched on demand.
    git("fetch", "--quiet", "--no-tags", "--no-filter", remote,
        f"+{NOTES_REF}:{FETCHED_REF}")
    return True


def take_fetched():
    """Brings the local notes ref up to FETCHED_REF: moves it forward when
    one contains the other, else merges, keeping every line of both."""
    fetched = resolve(FETCHED_REF)
    if fetched is None:
        return
    local = resolve(NOTES_REF)
    if local is None or is_ancestor(local, fetched):
        git("update-ref", NOTES_REF, fetched)
    elif not is_ancestor(fetched, local):
        git("notes", f"--ref={NOTES_REF}", "merge", "--quiet",
            "--strategy=cat_sort_uniq", FETCHED_REF)


def existing_notes(ref):
    """Maps each commit noted in `ref` to its note's text."""
    if resolve(ref) is None:
        return {}
    listing = git("notes", f"--ref={ref}", "list").stdout.split()
    blobs, commits = listing[0::2], listing[1::2]
    if not blobs:
        return {}
    out = git("cat-file", "--batch", stdin="".join(b + "\n" for b in blobs)).stdout
    texts, pos = [], 0
    for _ in blobs:
        header_end = out.index("\n", pos)
        size = int(out[pos:header_end].split()[2])
        # cat-file sizes are bytes; notes written here are ASCII.
        texts.append(out[header_end + 1:header_end + 1 + size])
        pos = header_end + 1 + size + 1
    return dict(zip(commits, texts))


def commits_to_examine(rev, rev_range, noted):
    if rev_range is not None:
        stdin = rev_range + "\n"
    else:
        stdin = rev + "\n" + "".join(f"^{c}\n" for c in noted)
    return git("rev-list", "--reverse", "--stdin", stdin=stdin).stdout.split()


class Api:
    def __init__(self, url, token, owner, name, base):
        self.url, self.token = url, token
        self.owner, self.name, self.base = owner, name, base

    def query(self, oids):
        aliases = "\n".join(
            f'c{i}: object(oid: "{oid}") {{ ... on Commit {{ '
            "associatedPullRequests(first: 20) { nodes { number url state baseRefName } } } }"
            for i, oid in enumerate(oids)
        )
        body = json.dumps({
            "query": f"query {{ repository(owner: {json.dumps(self.owner)}, "
                     f"name: {json.dumps(self.name)}) {{\n{aliases}\n}} }}"
        }).encode()
        request = urllib.request.Request(self.url, data=body, method="POST", headers={
            "Authorization": f"Bearer {self.token}",
            "Content-Type": "application/json",
            "User-Agent": "pull-request-notes",
        })
        with urllib.request.urlopen(request, timeout=120) as response:
            reply = json.load(response)
        if reply.get("errors"):
            raise RuntimeError(json.dumps(reply["errors"])[:500])
        repository = (reply.get("data") or {}).get("repository")
        if repository is None:
            raise RuntimeError(f"no repository {self.owner}/{self.name} in the reply")
        result = {}
        for i, oid in enumerate(oids):
            node = repository.get(f"c{i}")
            if node is None:
                raise RuntimeError(f"GitHub has no commit {oid}")
            prs = [
                pr for pr in node["associatedPullRequests"]["nodes"]
                if pr["state"] == "MERGED" and pr["baseRefName"] == self.base
            ]
            result[oid] = [pr["url"] for pr in sorted(prs, key=lambda pr: pr["number"])]
        return result

    def batch(self, oids):
        """One query, tried three times when the API or the network fails."""
        for attempt in range(3):
            try:
                return self.query(oids)
            except (urllib.error.URLError, TimeoutError, RuntimeError) as error:
                last = error
                if isinstance(error, urllib.error.HTTPError) and error.code < 500:
                    break
                time.sleep(2 ** attempt)
        raise RuntimeError(f"pull requests of {oids[0][:12]} and {len(oids) - 1} more: {last}")


def lookup(api, commits, batch_size, jobs):
    batches = [commits[i:i + batch_size] for i in range(0, len(commits), batch_size)]
    found = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as pool:
        for done, result in enumerate(pool.map(api.batch, batches), 1):
            found.update(result)
            if len(batches) > 1:
                print(f"pull-request-notes: looked up {min(done * batch_size, len(commits))}"
                      f"/{len(commits)} commits", file=sys.stderr)
    return found


def additions(found, notes):
    """Maps each commit to the note text it should have, for the commits
    whose note lacks a line."""
    out = {}
    for commit, urls in found.items():
        text = notes.get(commit, "")
        have = set(text.splitlines())
        missing = [PREFIX + url for url in urls if PREFIX + url not in have]
        if missing:
            kept = text.rstrip("\n")
            out[commit] = (kept + "\n" if kept else "") + "".join(line + "\n" for line in missing)
    return out


def write_notes(changes):
    """Writes every change as one commit on NOTES_REF."""
    ident = git("var", "GIT_COMMITTER_IDENT").stdout.strip()
    message = f"Record the pull requests of {len(changes)} commits\n"
    parent = resolve(NOTES_REF)
    stream = [f"commit {NOTES_REF}", f"committer {ident}",
              f"data {len(message.encode())}", message.rstrip("\n")]
    if parent is not None:
        stream.append(f"from {parent}")
    for commit, text in changes.items():
        stream += ["N inline " + commit, f"data {len(text.encode())}", text.rstrip("\n")]
    git("fast-import", "--quiet", stdin="\n".join(stream) + "\n")


def push(remote):
    return git("push", "--quiet", remote, f"{NOTES_REF}:{NOTES_REF}", check=False)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("range", nargs="?", help="rev-list range, e.g. A..B")
    parser.add_argument("--rev", default="HEAD", help="tip whose unnoted commits are examined without a range")
    parser.add_argument("--remote", default="origin")
    parser.add_argument("--repository", required=True, help="OWNER/NAME on GitHub")
    parser.add_argument("--graphql-url", default="https://api.github.com/graphql")
    parser.add_argument("--base", default="main", help="base branch of the pull requests that count")
    parser.add_argument("--batch-size", type=int, default=50)
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--dry-run", action="store_true", help="print the notes it would add and change nothing")
    parser.add_argument("--no-push", action="store_true", help="write the notes to the local ref only")
    args = parser.parse_args()

    owner, _, name = args.repository.partition("/")
    token = os.environ.get("GITHUB_TOKEN") or fail("GITHUB_TOKEN is not set")

    try:
        fetch_notes(args.remote)
        if not args.dry_run:
            take_fetched()
        notes = existing_notes(NOTES_REF)
        if args.dry_run:
            # A dry run leaves the local ref alone, so it reads the remote's
            # notes beside it.
            for commit, text in existing_notes(FETCHED_REF).items():
                notes[commit] = notes.get(commit, "") + text
        commits = commits_to_examine(args.rev, args.range, notes)
        print(f"pull-request-notes: examining {len(commits)} commits", file=sys.stderr)
        try:
            found = lookup(Api(args.graphql_url, token, owner, name, args.base),
                           commits, args.batch_size, args.jobs)
        except RuntimeError as error:
            fail(f"looking up pull requests failed, nothing written: {error}")
        changes = additions(found, notes)
        without = [c for c in commits if not found[c]]
        for commit in without:
            print(f"no pull request: {commit}")
        if args.dry_run:
            for commit, text in changes.items():
                print(f"{commit}\n" + "".join("    " + line + "\n" for line in text.splitlines()), end="")
        print(f"pull-request-notes: {len(commits)} commits examined, "
              f"{len(commits) - len(without)} with a pull request, {len(without)} without, "
              f"{len(changes)} notes {'to add' if args.dry_run else 'added'}", file=sys.stderr)
        if args.dry_run:
            return
        if changes:
            write_notes(changes)
        local = resolve(NOTES_REF)
        if local is None or local == resolve(FETCHED_REF):
            return
        if args.no_push:
            print(f"pull-request-notes: {NOTES_REF} is ahead of {args.remote}'s, not pushed",
                  file=sys.stderr)
            return
        if push(args.remote).returncode == 0:
            return
        print("pull-request-notes: push rejected; merging the remote's notes and retrying once",
              file=sys.stderr)
        fetch_notes(args.remote)
        take_fetched()
        result = push(args.remote)
        if result.returncode != 0:
            fail(f"the push of {NOTES_REF} was rejected again after merging the remote's notes; "
                 f"the notes are in the local ref, not on {args.remote}: {result.stderr.strip()}")
    finally:
        git("update-ref", "-d", FETCHED_REF, check=False)


if __name__ == "__main__":
    main()
