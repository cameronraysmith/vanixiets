"""The git steps advance-deploy, release-deploy and advance-waves share: a
partial bare clone of main, reading and fetching a branch of the remote, the
Main: trailer of a deploy commit, making a deploy commit, what makes a commit
a release, how far a branch is behind one, the signature check comin makes, and a push without force. Each
step raises Refusal on failure, and git runs with GIT_DIR set by clone.
"""

import os
import re
import subprocess

SHA = re.compile(r"^[0-9a-f]{40}$")
TRAILER = re.compile(r"^([A-Za-z-]+):[ \t]*(.*?)[ \t]*$")

DEPLOY = "deploy"
PROPOSED = "deploy-proposed"
SIGNED = "deploy-signed"
# The trailer of a release that every server takes as soon as it can. Without
# it the servers take the release one after another. It is part of the signed
# message, so nobody can add or remove it afterwards.
ALL_AT_ONCE = "Servers: all at once"


class Refusal(Exception):
    pass


def git(*args, stdin=None, check=True):
    done = subprocess.run(["git", *args], input=stdin, capture_output=True, text=True)
    if check and done.returncode != 0:
        raise Refusal(f"git {' '.join(args)} failed: {done.stderr.strip()}")
    return done


def out(*args):
    return git(*args).stdout.strip()


def is_ancestor(a, b):
    return git("merge-base", "--is-ancestor", a, b, check=False).returncode == 0


def trailers(message):
    """The trailer block of a commit message: lower-case name -> values."""
    paragraphs = [p for p in message.strip().split("\n\n") if p.strip()]
    found = {}
    if len(paragraphs) < 2:
        return found
    for text in paragraphs[-1].splitlines():
        m = TRAILER.match(text)
        if m:
            found.setdefault(m.group(1).lower(), []).append(m.group(2))
    return found


def named_main(message):
    """The one Main: commit a deploy commit's message names, or None."""
    mains = trailers(message).get("main", [])
    return mains[0] if len(mains) == 1 and SHA.match(mains[0]) else None


def main_of(commit):
    return named_main(out("log", "-1", "--format=%B", commit))


def message_of(main, at_once=False):
    return f"deploy: main {main}\n\nMain: {main}" + (f"\n{ALL_AT_ONCE}" if at_once else "")


def deploy_commit(main, head, at_once=False):
    """An unsigned deploy commit of main's tree on head, or the first one
    when head is None."""
    args = ["commit-tree", f"{main}^{{tree}}"]
    for parent in [main] if head is None else [head, main]:
        args += ["-p", parent]
    return out(*args, "-m", message_of(main, at_once))


def proposed_mains(head):
    """The Main: commits deploy-proposed names, newest first: its first-parent
    line from head to the first proposal, whose only parent is its Main:."""
    mains = []
    for entry in git("log", "--first-parent", "-z", "--format=%P%n%B", head).stdout.split("\0"):
        parents, _, message = entry.partition("\n")
        main = named_main(message)
        if main is None:
            break
        mains.append(main)
        if parents == main:
            return mains
    raise Refusal(f"{PROPOSED} {head[:12]} is not a line of proposals down to a first one")


def released_main(head):
    """The Main: commit deploy's head releases, None while there is no head;
    raises Refusal for a head that names none."""
    if head is None:
        return None
    released = main_of(head)
    if released is None:
        raise Refusal(f"the {DEPLOY} head {head[:12]} names no single Main: commit; a person must look at it")
    return released


def require_releasable(main, current, proposed):
    """Raises Refusal unless main was proposed, is on the cloned main, whatever
    deploy-proposed says, and descends from current, the released Main:
    commit, None before the first release."""
    if main not in proposed:
        raise Refusal(f"main {main[:12]} was not proposed: {PROPOSED} does not name it")
    if not is_ancestor(main, "refs/heads/main"):
        raise Refusal(f"{main[:12]} is not on main, though {PROPOSED} names it")
    if current is not None and not is_ancestor(current, main):
        raise Refusal(f"main {main[:12]} does not descend from the released main {current[:12]}; a release moves only forward")


def require_release(commit, head, allowed_signers):
    """The Main: commit of commit, a signed release on deploy's head (None
    before the first release), and whether every server takes it at once;
    raises Refusal naming the rule it breaks. Its message is one of
    message_of's two, to the letter."""
    require_verified(commit, allowed_signers, f"{commit[:12]} does not verify against {allowed_signers}")
    main = main_of(commit)
    message = out("log", "-1", "--format=%B", commit)
    at_once = message == message_of(main, True)
    if main is None or not at_once and message != message_of(main):
        raise Refusal(f"{commit[:12]} does not carry a release's message, whose trailers are one Main: and at most `{ALL_AT_ONCE}` after it")
    parents = out("log", "-1", "--format=%P", commit).split()
    if head is not None and parents[:1] != [head]:
        raise Refusal(f"{commit[:12]} is not on the deploy head {head[:12]}, which must be its first parent")
    if parents != ([main] if head is None else [head, main]):
        raise Refusal(f"{commit[:12]} has other parents than {'its Main: commit alone' if head is None else 'the deploy head and its Main: commit'}")
    if out("rev-parse", f"{commit}^{{tree}}") != out("rev-parse", f"{main}^{{tree}}"):
        raise Refusal(f"{commit[:12]} carries another tree than its Main: commit {main[:12]}")
    return main, at_once


def deploy_line(source):
    """The releases on source's first-parent line, newest first, as (commit,
    Main: commit, committer time), and the commit naming no Main: that ends
    the line, or None."""
    releases = []
    for entry in filter(None, git("log", "-z", "--first-parent", "--format=%H %ct%n%B", source).stdout.split("\0")):
        head, _, message = entry.partition("\n")
        commit, made = head.split()
        main = named_main(message)
        if main is None:
            return releases, commit
        releases.append((commit, main, int(made)))
    return releases, None


def candidates(line, end, target, branch, source_branch):
    """The releases of the line ahead of target, newest first. A target that
    is neither on the line nor its end is refused."""
    found = []
    for release in line:
        if release[0] == target:
            return found
        found.append(release)
    if target not in (None, end):
        raise Refusal(f"{branch} {target[:12]} is not on {source_branch}'s first-parent line; a person must move {branch}")
    return found


def require_signer(allowed_signers):
    with open(allowed_signers) as f:
        if not f.read().strip():
            raise Refusal(f"{allowed_signers} names no signer; no deploy signer is committed")


def clone(remote, private):
    """A bare clone of remote's main without blobs, made the git directory."""
    repository = os.path.join(private, "repository")
    git("clone", "--quiet", "--bare", "--filter=blob:none", "--no-tags", "--single-branch", "--branch", "main", remote, repository)
    os.environ["GIT_DIR"] = repository


def remote_heads(remote, *branches):
    """Each branch's head on remote, None for one it lacks; needs no clone."""
    refs = {f"refs/heads/{branch}": branch for branch in branches}
    heads = dict.fromkeys(branches)
    for line in out("ls-remote", "--heads", remote, *refs).splitlines():
        commit, ref = line.split("\t")
        if ref in refs:
            heads[refs[ref]] = commit
    return heads


def remote_head(branch):
    return remote_heads("origin", branch)[branch]


def fetch_branch(branch):
    """The remote branch's head, fetched to the same local name, or None."""
    if remote_head(branch) is None:
        return None
    git("fetch", "--quiet", "--no-tags", "origin", f"+refs/heads/{branch}:refs/heads/{branch}")
    return out("rev-parse", f"refs/heads/{branch}")


def require_verified(commit, allowed_signers, refusal):
    """Raises Refusal with the caller's text and git's reason unless commit
    verifies against allowed_signers."""
    verified = git("-c", "gpg.ssh.program=ssh-keygen", "-c", f"gpg.ssh.allowedSignersFile={allowed_signers}", "verify-commit", commit, check=False)
    if verified.returncode != 0:
        raise Refusal(f"{refusal}: {verified.stderr.strip()}")


def push(updates):
    """Sets each branch to its commit on the remote in one atomic push
    without force, so a branch that moved meanwhile refuses them all. Two
    runs can overlap, since nixbot applies no lock to scheduled ones; the one
    that comes second loses here."""
    git("push", "--quiet", "--atomic", "origin", *(f"{commit}:refs/heads/{branch}" for branch, commit in updates.items()))
