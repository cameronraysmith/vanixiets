"""advance-deploy: propose built main commits, and carry signed releases to
`deploy`.

Usage:
  advance-deploy propose --remote URL --rev COMMIT
  advance-deploy move --remote URL --allowed-signers FILE [--wave-branch BRANCH]...

Both clone main from URL (trees, no blobs), `move` only when there is a
release to judge. Neither signs anything nor reads a private key, neither
evaluates a host, and each pushes once, without force. The wave
branches, each a --wave-branch, are advance-waves' to move, but for a release
that every server takes at once.

`propose`, run for the pushed main commit C, records C on `deploy-proposed`,
which no host follows, and leaves `deploy` alone:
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

`move` moves `deploy` to the head S of `deploy-signed`, which release-deploy
writes, when S
  - verifies against FILE, the allowed-signers file comin reads;
  - carries `Main: <C>`, at most `Servers: all at once` beside it, C's tree, and as parents the current `deploy`
    head and C, or C alone while no `deploy` branch exists;
  - names a C that `deploy-proposed` names, that is on main, and that
    descends from the Main: commit of the current `deploy` head, which must
    name one.
When S carries `Servers: all at once`, the same atomic push moves every wave
branch to S too, creating one that does not exist; a wave branch that is not
behind S on its line is refused, and then `deploy` stays as well. So `deploy`
is at such a release without the wave branches only if a person moved one or
the plan gained a wave, and advance-waves then moves them one after another.
It ends with exit 0 when there is no `deploy-signed` or `deploy` is already
at S. A refusal says which rule S breaks, exits 1 and moves nothing.
"""

import argparse
import sys
import tempfile

from deploy_branch import (
    DEPLOY,
    PROPOSED,
    SHA,
    SIGNED,
    Refusal,
    candidates,
    clone,
    deploy_commit,
    deploy_line,
    fetch_branch,
    git,
    is_ancestor,
    main_of,
    proposed_mains,
    push,
    released_main,
    remote_heads,
    require_releasable,
    require_release,
    require_signer,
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
        raise Refusal(f"the {PROPOSED} head {head[:12]} names no single Main: commit")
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


def propose(remote, commit, private):
    if not SHA.match(commit):
        raise Refusal(f"--rev {commit!r} is not a full commit id")
    clone(remote, private)
    for last in (False, True):
        head = fetch_branch(PROPOSED)
        notice = superseded(commit, head)
        if notice is not None:
            print(f"advance-deploy: {notice}")
            return
        new = deploy_commit(commit, head)
        try:
            push({PROPOSED: new})
        except Refusal:
            if last:
                raise
            continue
        print(f"{moved(PROPOSED, head, new)} for main {commit[:12]}")
        return


def settled(signed, head):
    """The notice that there is no release to judge, or None."""
    if signed is None:
        return f"{SIGNED} does not exist; no release was handed in"
    if signed == head:
        return f"{DEPLOY} is at the newest release {head[:12]}; nothing to move"
    return None


def move(remote, allowed_signers, wave_branches, private):
    require_signer(allowed_signers)
    heads = remote_heads(remote, SIGNED, DEPLOY)
    notice = settled(heads[SIGNED], heads[DEPLOY])
    if notice is None:
        clone(remote, private)
        signed, head = fetch_branch(SIGNED), fetch_branch(DEPLOY)
        notice = settled(signed, head)
    if notice is not None:
        print(f"advance-deploy: {notice}")
        return
    main, at_once = require_release(signed, head, allowed_signers)
    proposed = fetch_branch(PROPOSED)
    if proposed is None:
        raise Refusal(f"{PROPOSED} does not exist, so main {main[:12]} was not proposed")
    require_releasable(main, released_main(head), proposed_mains(proposed))
    heads = {DEPLOY: head}
    if at_once:
        line, end = deploy_line(signed)
        for branch in wave_branches:
            heads[branch] = fetch_branch(branch)
            candidates(line, end, heads[branch], branch, f"the release {signed[:12]}")
    push(dict.fromkeys(heads, signed))
    for branch, before in heads.items():
        print(f"{moved(branch, before, signed)}, the release of main {main[:12]}{' to all servers at once' if at_once else ''}")


def main():
    parser = argparse.ArgumentParser(prog="advance-deploy")
    runs = parser.add_subparsers(dest="run", required=True)
    proposing = runs.add_parser("propose")
    proposing.add_argument("--remote", required=True)
    proposing.add_argument("--rev", required=True)
    moving = runs.add_parser("move")
    moving.add_argument("--remote", required=True)
    moving.add_argument("--allowed-signers", required=True)
    moving.add_argument("--wave-branch", action="append", default=[])
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="advance-deploy.") as private:
        try:
            if args.run == "propose":
                propose(args.remote, args.rev, private)
            else:
                move(args.remote, args.allowed_signers, args.wave_branch, private)
        except Refusal as e:
            print(f"advance-deploy: {e}; {PROPOSED if args.run == 'propose' else DEPLOY} not moved", file=sys.stderr)
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
