"""The git steps the programs around `deploy` share: a partial bare clone of
main, reading and fetching a branch of the remote, the Main: trailer of a
deploy commit, making a deploy commit, what makes a commit a release, the
signature check comin makes, and a push without force. Each step raises
Refusal on failure, and git runs with GIT_DIR set by clone.
"""

import os
import re
import subprocess

SHA = re.compile(r"^[0-9a-f]{40}$")
TRAILER = re.compile(r"^([A-Za-z-]+):[ \t]*(.*?)[ \t]*$")

DEPLOY = "deploy"
PROPOSED = "deploy-proposed"
SIGNED = "deploy-signed"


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


def message_of(main):
    return f"deploy: main {main}\n\nMain: {main}"


def deploy_commit(main, head):
    """An unsigned deploy commit of main's tree on head, or the first one
    when head is None."""
    args = ["commit-tree", f"{main}^{{tree}}"]
    for parent in [main] if head is None else [head, main]:
        args += ["-p", parent]
    return out(*args, "-m", message_of(main))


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


def newest_releases(head, allowed_signers):
    """The commits on deploy's line, main left out, that verify and name one
    Main: commit, without those another of them stands on: one, unless a
    stray commit joined two. A commit that is no release is passed by,
    whatever it names and whichever of its parents comes first."""
    found = []
    while True:
        for commit in out("rev-list", "--topo-order", head, "--not", "refs/heads/main", *found).splitlines():
            try:
                require_verified(commit, allowed_signers, "")
            except Refusal:
                continue
            if main_of(commit) is not None:
                found.append(commit)
                break
        else:
            return found


def released(head, allowed_signers):
    """The Main: commit of deploy's newest release, None while it holds none
    of a listed key, and the commits above it that are no releases. head is
    deploy's, or None while there is no such branch."""
    if head is None:
        return None, []
    releases = newest_releases(head, allowed_signers)
    newest = None
    for main in map(main_of, releases):
        if newest is None or is_ancestor(newest, main):
            newest = main
    return newest, out("rev-list", head, "--not", "refs/heads/main", *releases).splitlines()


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
    before the first release); raises Refusal naming the rule it breaks. Its
    message is message_of's to the letter."""
    require_verified(commit, allowed_signers, f"{commit[:12]} does not verify against {allowed_signers}")
    main = main_of(commit)
    if main is None or out("log", "-1", "--format=%B", commit) != message_of(main):
        raise Refusal(f"{commit[:12]} does not carry a release's message, whose only trailer is one Main:")
    parents = out("log", "-1", "--format=%P", commit).split()
    if head is not None and parents[:1] != [head]:
        raise Refusal(f"{commit[:12]} is not on the deploy head {head[:12]}, which must be its first parent")
    if parents != ([main] if head is None else [head, main]):
        raise Refusal(f"{commit[:12]} has other parents than {'its Main: commit alone' if head is None else 'the deploy head and its Main: commit'}")
    if out("rev-parse", f"{commit}^{{tree}}") != out("rev-parse", f"{main}^{{tree}}"):
        raise Refusal(f"{commit[:12]} carries another tree than its Main: commit {main[:12]}")
    return main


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


def push(branch, commit):
    """Sets branch to commit on the remote without force, so a branch that
    moved meanwhile refuses it. Two runs can overlap, since nixbot applies no
    lock to scheduled ones; the one that comes second loses here."""
    git("push", "--quiet", "origin", f"{commit}:refs/heads/{branch}")
