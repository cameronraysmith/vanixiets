"""The git steps advance-deploy and advance-waves share: a partial bare clone
of main, reading and fetching a branch of the remote, the Main: trailer of a
deploy commit, the signature check comin makes, and a push without force.
Each step raises Refusal on failure, and git runs with GIT_DIR set by clone.
"""

import os
import re
import subprocess

SHA = re.compile(r"^[0-9a-f]{40}$")
TRAILER = re.compile(r"^([A-Za-z-]+):[ \t]*(.*?)[ \t]*$")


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


def main_of(commit):
    """The one Main: commit a deploy commit names, or None."""
    mains = trailers(out("log", "-1", "--format=%B", commit)).get("main", [])
    return mains[0] if len(mains) == 1 and SHA.match(mains[0]) else None


def require_signer(allowed_signers):
    with open(allowed_signers) as f:
        if not f.read().strip():
            raise Refusal(f"{allowed_signers} names no signer; no deploy signer is committed")


def clone(remote, private):
    """A bare clone of remote's main without blobs, made the git directory."""
    repository = os.path.join(private, "repository")
    git("clone", "--quiet", "--bare", "--filter=blob:none", "--no-tags", "--single-branch", "--branch", "main", remote, repository)
    os.environ["GIT_DIR"] = repository


def fetch_branch(branch):
    """The remote branch's head, fetched to the same local name, or None."""
    if not out("ls-remote", "--heads", "origin", f"refs/heads/{branch}"):
        return None
    git("fetch", "--quiet", "--no-tags", "origin", f"+refs/heads/{branch}:refs/heads/{branch}")
    return out("rev-parse", f"refs/heads/{branch}")


def require_verified(commit, allowed_signers, refusal):
    """Raises Refusal with the caller's text and git's reason unless commit
    verifies against allowed_signers."""
    verified = git("-c", f"gpg.ssh.allowedSignersFile={allowed_signers}", "verify-commit", commit, check=False)
    if verified.returncode != 0:
        raise Refusal(f"{refusal}: {verified.stderr.strip()}")


def push(updates):
    """Sets each branch to its commit on the remote in one atomic push
    without force, so a branch that moved meanwhile refuses them all."""
    git("push", "--quiet", "--atomic", "origin", *(f"{commit}:refs/heads/{branch}" for branch, commit in updates.items()))
