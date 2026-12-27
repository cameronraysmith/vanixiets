"""release-record: append main's head and what the branch `deploy` holds to three record files.

Usage:
  release-record --remote URL --allowed-signers FILE --state DIR --releases FILE --heads FILE --project OWNER/NAME --mains FILE

Every run that reads the remote appends main's head to the mains file, as
  {"project", "commit_sha", "skip_ci", "ts"}
with this host's time. `skip_ci` is whether the commit's message asks nixbot
not to build it, by the marks nixbot itself looks for.

The releases on `deploy` are the commits it holds that are not on main, verify
against FILE and name one Main: commit. Each is appended to
the releases file once, as
  {"release", "commit", "position", "ts"}
where `commit` is its Main: commit, `position` the number of
`deploy`'s own commits it holds, itself included, and `ts` the commit time its signer's machine set.
`position` orders releases, because a signer's clock can be wrong, and counts
along every parent, because a commit that is no release can have an older
release as its first. Every run
that finds the branch also appends its head to the heads file, as
  {"head", "unreleased", "unreleased_since", "ts"}
with this host's time, after the releases, so a head that is a release is never
recorded before its release. `unreleased` counts the commits main's
first-parent line has beyond the newest release's Main: commit, and
`unreleased_since` is the commit time of the oldest of them; both are absent
before the first release, and the time when the count is 0.

A commit on `deploy` that is no release is judged again on every run, because
a signer can be added, and printed only the first time; DIR/refused remembers
the printed ones.

Without a `deploy` branch a run appends main's head alone. It reads the
remote anonymously and keeps a clone without files in DIR, which can be
deleted: the next run makes it again. A run that cannot read the remote says
so and exits 0 until an hour has passed since the last run that could, so a
short outage of the forge is no failure.
"""

import argparse
import json
import os
import pathlib
import re
import shutil
import sys
import time
from datetime import datetime, timezone

from deploy_branch import DEPLOY, Refusal, fetch_branch, git, main_of, out, require_verified

TOLERATED_SECONDS = 3600
SKIP_CI = re.compile(r"\[(?:skip ci|ci skip)\]", re.IGNORECASE)


def utc(seconds):
    return datetime.fromtimestamp(seconds, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")


def append(path, **fields):
    with open(path, "a") as f:
        f.write(json.dumps(fields) + "\n")


def open_clone(remote, state):
    """The kept clone of remote's main, commits only, as the git directory."""
    repository = os.path.join(state, "repository")
    if not os.path.isdir(repository):
        partial = f"{repository}.partial"
        shutil.rmtree(partial, ignore_errors=True)
        # A detached gc would be killed when the unit ends.
        git("clone", "--quiet", "--bare", "--filter=tree:0", "--no-tags", "--single-branch", "--branch", "main", "-c", "gc.autoDetach=false", remote, partial)
        os.rename(partial, repository)
    os.environ["GIT_DIR"] = repository
    # The clone outlives a change of the remote's address.
    git("config", "remote.origin.url", remote)


def print_once(refused, commit, why):
    """Print why commit is no release unless an earlier run did."""
    if refused.exists() and commit in refused.read_text().split():
        return
    print(f"release-record: {commit} is no release: {why}")
    with refused.open("a") as f:
        f.write(f"{commit}\n")


def unreleased(released):
    """The heads file's fields on main's commits beyond the released one."""
    beyond = out("log", "--first-parent", "--reverse", "--format=%ct", "refs/heads/main", "--not", released).split()
    since = {"unreleased_since": utc(int(beyond[0]))} if beyond else {}
    return {"unreleased": len(beyond), **since}


def record(remote, allowed_signers, state, releases, heads, project, mains):
    open_clone(remote, state)
    head = fetch_branch(DEPLOY)
    # After `deploy`, so every Main: commit on it is on this main.
    main_head = fetch_branch("main")
    skip_ci = bool(SKIP_CI.search(out("log", "-1", "--format=%B", main_head)))
    append(mains, project=project, commit_sha=main_head, skip_ci=skip_ci, ts=utc(time.time()))
    if head is None:
        print(f"release-record: {remote} has no {DEPLOY} branch; nothing was released yet")
        return
    known = pathlib.Path(releases).read_text() if os.path.exists(releases) else ""
    refused = pathlib.Path(state, "refused")
    released = None
    line = out("rev-list", "--topo-order", "--reverse", head, "--not", "refs/heads/main").split()
    for commit in line:
        if f'"{commit}"' in known:
            released = main_of(commit)
            continue
        try:
            require_verified(commit, allowed_signers, "it does not verify")
        except Refusal as e:
            print_once(refused, commit, e)
            continue
        main = main_of(commit)
        if main is None:
            print_once(refused, commit, "it names no single Main: commit")
            continue
        released = main
        position = int(out("rev-list", "--count", commit, "--not", "refs/heads/main"))
        append(releases, release=commit, commit=main, position=position, ts=utc(int(out("log", "-1", "--format=%ct", commit))))
        print(f"release-record: recorded release {commit} of main {main}")
    append(heads, head=head, **(unreleased(released) if released else {}), ts=utc(time.time()))


def main():
    parser = argparse.ArgumentParser(prog="release-record", description="Append main's head, the releases on `deploy` and its head to three record files.")
    parser.add_argument("--remote", required=True, help="repository to read")
    parser.add_argument("--allowed-signers", required=True, help="allowed-signers file a release verifies against")
    parser.add_argument("--state", required=True, help="directory of the kept clone")
    parser.add_argument("--releases", required=True, help="JSON-lines file of the releases")
    parser.add_argument("--heads", required=True, help="JSON-lines file of the branch's heads")
    parser.add_argument("--project", required=True, help="the repository's name in the mains file")
    parser.add_argument("--mains", required=True, help="JSON-lines file of main's heads")
    args = parser.parse_args()
    last_read = pathlib.Path(args.state, "last-read")
    try:
        record(args.remote, args.allowed_signers, args.state, args.releases, args.heads, args.project, args.mains)
    except Refusal as e:
        print(f"release-record: {e}", file=sys.stderr)
        if last_read.exists() and time.time() - last_read.stat().st_mtime < TOLERATED_SECONDS:
            return 0
        print("release-record: the remote was not read in the last hour", file=sys.stderr)
        return 1
    last_read.touch()
    return 0


if __name__ == "__main__":
    sys.exit(main())
