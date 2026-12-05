"""advance-deploy: move the signed `deploy` branch forward after a push to main.

Usage:
  advance-deploy --remote URL --allowed-signers FILE --rev COMMIT

Run for the pushed main commit C, with the deploy signing key's private half
in DEPLOY_SIGNING_KEY. It clones main from URL (trees, no blobs) and reads
`deploy` there:
  - no `deploy` branch: the new head is one commit with C's tree and C as its
    only parent;
  - a `deploy` head whose Main: trailer names C, or a commit C precedes:
    nothing to do, exit 0; a run for a newer commit went first;
  - one whose Main: commit M is an ancestor of C: the new head has C's tree,
    the current head as first parent and C as second;
  - otherwise (C beside M): refused.
C must be on main. Every head carries `Main: <C>` and, after the first, one
`Needs-Push: <host>` trailer for each host with a path in the push-only list
(modules/lib/fleet-convergence-push-paths.json, read from C's tree) that
`git diff --name-only --no-renames M C` reports changed, so a file moved out
of a listed path names its host. The first head names no host,
since there is no earlier vetted commit to compare with. It evaluates no
host.

The head is signed with DEPLOY_SIGNING_KEY as an SSH signature in namespace
`git` and pushed to `deploy` without force only after `git verify-commit`
accepts it against FILE, the allowed-signers file comin reads. A refusal, a
missing key, a key that is not the committed signer or a failed signature
exits non-zero and pushes nothing. The program touches no other branch: the
wave branches `deploy-wave-<k>` are advance-waves'.
"""

import argparse
import json
import os
import sys
import tempfile

from deploy_branch import (
    SHA,
    Refusal,
    clone,
    fetch_branch,
    git,
    is_ancestor,
    main_of,
    out,
    push,
    require_signer,
    require_verified,
    trailers,
)

BRANCH = "deploy"
PUSH_PATHS = "modules/lib/fleet-convergence-push-paths.json"


def message_of(commit, needs_push):
    return f"deploy: main {commit}\n\nMain: {commit}\n" + "".join(f"Needs-Push: {host}\n" for host in needs_push)


def changed_hosts(push_paths, changed):
    """The hosts with a listed path equal to, or a directory above, a changed file."""
    return sorted(
        host
        for host, paths in push_paths.items()
        if any(f == p or f.startswith(p.rstrip("/") + "/") for p in paths for f in changed)
    )


def needs_push(previous, commit):
    try:
        push_paths = json.loads(out("show", f"{commit}:{PUSH_PATHS}"))
    except json.JSONDecodeError as e:
        raise Refusal(f"{PUSH_PATHS} at {commit[:12]} is not JSON: {e}")
    changed = git("diff", "--name-only", "--no-renames", "-z", previous, commit).stdout.split("\0")
    return changed_hosts(push_paths, [f for f in changed if f])


def plan(commit, head):
    """The parents and message of the new deploy head, or the notice that
    deploy stays where it is; raises Refusal when deploy may not move to it."""
    if git("cat-file", "-e", f"{commit}^{{commit}}", check=False).returncode != 0 or not is_ancestor(commit, "refs/heads/main"):
        raise Refusal(f"{commit} is not on main")
    if head is None:
        return [commit], message_of(commit, [])
    previous = main_of(head)
    if previous is None:
        raise Refusal(f"the deploy head {head[:12]} names no single Main: commit")
    if previous == commit:
        return f"deploy {head[:12]} already names main {commit[:12]}; nothing to push"
    if git("cat-file", "-e", f"{previous}^{{commit}}", check=False).returncode != 0:
        raise Refusal(f"the deploy head's Main: commit {previous[:12]} is not on main")
    if is_ancestor(commit, previous):
        return f"{commit[:12]} is superseded by deploy's main {previous}; deploy not moved"
    if not is_ancestor(previous, commit):
        raise Refusal(f"{commit[:12]} does not descend from deploy's main {previous[:12]}; deploy moves only forward")
    return [head, commit], message_of(commit, needs_push(previous, commit))


def sign(commit, parents, message, key, private):
    """A commit of commit's tree with parents and message, signed with key."""
    path = os.path.join(private, "key")
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(key if key.endswith("\n") else key + "\n")
    try:
        args = ["-c", "gpg.format=ssh", "-c", f"user.signingkey={path}", "commit-tree", "-S", f"{commit}^{{tree}}"]
        for parent in parents:
            args += ["-p", parent]
        return git(*args, "-F", "-", stdin=message).stdout.strip()
    finally:
        os.remove(path)


def advance(remote, allowed_signers, commit, key, private):
    if not SHA.match(commit):
        raise Refusal(f"--rev {commit!r} is not a full commit id")
    require_signer(allowed_signers)
    clone(remote, private)
    head = fetch_branch(BRANCH)
    planned = plan(commit, head)
    if isinstance(planned, str):
        print(f"advance-deploy: {planned}")
        return
    parents, message = planned
    new = sign(commit, parents, message, key, private)
    require_verified(new, allowed_signers, f"the signed head does not verify against {allowed_signers}, so DEPLOY_SIGNING_KEY is not the committed signer")
    push({BRANCH: new})
    needs = trailers(message).get("needs-push", [])
    print(
        f"advance-deploy: deploy {'created at' if head is None else 'moved from ' + head[:12] + ' to'} {new[:12]}"
        f" for main {commit[:12]}" + (f", needs a push to {' '.join(needs)}" if needs else "")
    )


def main():
    parser = argparse.ArgumentParser(prog="advance-deploy")
    parser.add_argument("--remote", required=True)
    parser.add_argument("--allowed-signers", required=True)
    parser.add_argument("--rev", required=True)
    args = parser.parse_args()
    key = os.environ.pop("DEPLOY_SIGNING_KEY", "")
    if not key.strip():
        print("advance-deploy: DEPLOY_SIGNING_KEY is not set; deploy not moved", file=sys.stderr)
        return 1
    with tempfile.TemporaryDirectory(prefix="advance-deploy.") as private:
        try:
            advance(args.remote, args.allowed_signers, args.rev, key, private)
        except Refusal as e:
            print(f"advance-deploy: {e}; deploy not moved", file=sys.stderr)
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
