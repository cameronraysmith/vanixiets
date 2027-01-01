"""advance-deploy: propose built main commits for a release.

Usage:
  advance-deploy propose --remote URL --rev COMMIT [--built-tree TREE]

It clones main from URL (trees, no blobs), signs nothing, reads no private
key, evaluates no host and pushes once, without force.

Run for the pushed main commit C, it records C on `deploy-proposed`, which no
host follows, and leaves `deploy` alone:
  - no `deploy-proposed` branch: its head becomes one unsigned commit with
    C's tree and C as its only parent;
  - a head whose Main: trailer names C, or a commit C precedes: nothing to
    do, exit 0; a run for a newer commit went first;
  - one whose Main: commit M is an ancestor of C: the new head has C's tree,
    the current head as first parent and C as second;
  - otherwise (C beside M): refused.
C must be on main. `Main: <C>` is the only trailer. A refused push is tried
once more on the head then read, since a run for an older commit may have
come first and no later run would propose C.

With --built-tree, for a main that another program publishes, C must also be
main's newest commit and carry TREE, the files that were built: a main that
moved on, or a commit with other files, is refused.
"""

import argparse
import sys
import tempfile

from deploy_branch import (
    PROPOSED,
    SHA,
    Refusal,
    clone,
    deploy_commit,
    fetch_branch,
    git,
    is_ancestor,
    main_of,
    out,
    push,
)


def superseded(commit, head):
    """The notice that deploy-proposed stays at head, or None when commit goes
    on top of it; raises Refusal when it may not."""
    if git("cat-file", "-e", f"{commit}^{{commit}}", check=False).returncode != 0 or not is_ancestor(commit, "refs/heads/main"):
        raise Refusal(f"{commit} is not on main")
    if head is None:
        return None
    previous = main_of(head)
    if previous is None:
        raise Refusal(f"the {PROPOSED} head {head[:12]} does not have exactly one valid Main: trailer that names a commit")
    if previous == commit:
        return f"{PROPOSED} {head[:12]} already names main {commit[:12]}; nothing to push"
    if git("cat-file", "-e", f"{previous}^{{commit}}", check=False).returncode != 0:
        raise Refusal(f"the {PROPOSED} head's Main: commit {previous[:12]} is not on main")
    if is_ancestor(commit, previous):
        return f"{commit[:12]} is superseded by the proposed main {previous}; {PROPOSED} not moved"
    if not is_ancestor(previous, commit):
        raise Refusal(f"{commit[:12]} does not descend from the proposed main {previous[:12]}; {PROPOSED} moves only forward")
    return None


def moved(branch, head, new):
    return f"advance-deploy: {branch} {'created at' if head is None else 'moved from ' + head[:12] + ' to'} {new[:12]}"


def require_built(commit, tree):
    """Raises Refusal unless commit is the cloned main's head and has tree."""
    head = out("rev-parse", "refs/heads/main")
    if head != commit:
        raise Refusal(f"main is at {head[:12]}, not at the published {commit[:12]}")
    carried = out("rev-parse", f"{commit}^{{tree}}")
    if carried != tree:
        raise Refusal(f"{commit[:12]} carries other files (tree {carried[:12]}) than were built ({tree[:12]})")


def propose(remote, commit, tree, private):
    if not SHA.match(commit):
        raise Refusal(f"--rev {commit!r} is not a full commit id")
    if tree is not None and not SHA.match(tree):
        raise Refusal(f"--built-tree {tree!r} is not a full tree id")
    clone(remote, private)
    if tree is not None:
        require_built(commit, tree)
    for last in (False, True):
        head = fetch_branch(PROPOSED)
        notice = superseded(commit, head)
        if notice is not None:
            print(f"advance-deploy: {notice}")
            return
        new = deploy_commit(commit, head)
        try:
            push(PROPOSED, new)
        except Refusal:
            if last:
                raise
            continue
        print(f"{moved(PROPOSED, head, new)} for main {commit[:12]}")
        return


def main():
    parser = argparse.ArgumentParser(prog="advance-deploy")
    runs = parser.add_subparsers(dest="run", required=True)
    proposing = runs.add_parser("propose")
    proposing.add_argument("--remote", required=True)
    proposing.add_argument("--rev", required=True)
    proposing.add_argument("--built-tree")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="advance-deploy.") as private:
        try:
            propose(args.remote, args.rev, args.built_tree, private)
        except Refusal as e:
            print(f"advance-deploy: {e}; {PROPOSED} not moved", file=sys.stderr)
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
