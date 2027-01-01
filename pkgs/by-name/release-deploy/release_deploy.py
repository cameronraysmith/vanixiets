"""release-deploy: release a proposed main commit to the converging hosts,
with a steering key.

Usage:
  release-deploy --remote URL --allowed-signers FILE [--updates-by EMAIL]...
                 [--server NAME]... [--key HANDLE] [--main COMMIT] [COMMIT]

Run by a person at a workstation. It takes COMMIT, or the newest main commit
`deploy-proposed` names, prints it with what it adds to the current release,
and asks for `yes`. What it adds is listed by commit, newest landing first,
without the merge commits, whose number it gives; commits whose author has an
--updates-by address come last and are cut short. It then makes the release
commit, signs it, verifies it against FILE, and pushes it to `deploy`, with
the credentials git has for URL. The release commit has the tree of the main
commit it releases and, as parents, the `deploy` head and that main commit, or
that main commit alone for the first release.
Commits on `deploy` that are no releases are listed and passed by: the new
release goes on top of them, and may then release the current commit again.

Every server that follows releases, each a --server, takes the release as
soon as its own rules allow, and none waits for another.

Refused, with nothing signed: a commit that was not proposed, one that is not
on main, one that does not descend from the released main commit, and a key
that is not in FILE.

--main names the newest commit on main that the caller vouches for. What
`deploy-proposed` names outside that commit's history is passed by, so a
commit that someone else wrote to both branches is neither listed nor offered.
main may be older than that commit or hold more above it, which is not
offered; a main beside it is refused.

The signature is made by ssh-keygen, which asks for the PIN on the terminal
and waits for the touch. Without --key the key's handle is read from the
plugged-in security key into a private directory first (`ssh-keygen -K`),
which asks for the PIN once more; with --key it is the handle file given. The
ssh agent is never asked. Only a key whose public half is in FILE signs.

`deploy` moves only forward: the push uses no force, and there is none unless
the release stands on the branch as it is then.
Stopping the program before the push leaves nothing behind.
"""

import argparse
import os
import re
import shlex
import signal
import subprocess
import sys
import tempfile

from deploy_branch import (
    DEPLOY,
    PROPOSED,
    SHA,
    Refusal,
    clone,
    deploy_commit,
    fetch_branch,
    git,
    is_ancestor,
    out,
    proposed_mains,
    released,
    remote_head,
    require_releasable,
    require_signer,
    require_verified,
)

COMMIT = re.compile(r"^[0-9a-f]{7,40}$")
UPDATES_SHOWN = 15
# What holds the hosts' keys, and what decides whose release they take.
KEYS = ("sops/", "vars/", "modules/lib/fleet-convergence.nix", "modules/home/users/*/meta.nix")
WHY = """ssh-keygen's line above gives the reason:
  incorrect passphrase   a wrong PIN; it used up one of the security key's tries
  device not found       no security key, or not the one that holds this key
  anything else          most often no touch before the security key stopped waiting"""


class Unsettled(Exception):
    """The push ended without saying whether deploy holds the release."""


def say(text=""):
    print(text, flush=True)


def ssh_keygen(*args, **options):
    """ssh-keygen on this terminal, without an agent or a graphical prompt."""
    env = {**os.environ, "SSH_ASKPASS_REQUIRE": "never"}
    env.pop("SSH_AUTH_SOCK", None)
    return subprocess.run(["ssh-keygen", *args], env=env, text=True, **options)


def commits(count):
    return f"{count} commit{'' if count == 1 else 's'}"


def changes(revisions, *limits):
    """(author address, line) of each commit that is no merge, the newest
    landing on main first, and the number of merges; a control character in a
    subject prints as `?`."""
    found, merges = [], 0
    for entry in filter(None, git("log", "-z", "--topo-order", "--format=%P%x09%ae%x09%h %cs %s", *limits, revisions).stdout.split("\0")):
        parents, email, text = entry.split("\t", 2)
        if " " in parents:
            merges += 1
        else:
            found.append((email, "    " + "".join(c if c.isprintable() else "?" for c in text)))
    return found, merges


def key_paths(revisions):
    """Which of KEYS the landings on main changed, compared as wholes so that
    what a merge commit itself holds counts."""
    touched = out("log", "-z", "--first-parent", "--diff-merges=first-parent", "--format=", "--name-only", "--no-renames", revisions, "--", *KEYS)
    paths = {path.strip("\n") for path in touched.split("\0")} - {""}
    return sorted({next((k for k in KEYS if k.endswith("/") and path.startswith(k)), path) for path in paths})


def say_added(revisions, machines):
    found, merges = changes(revisions)
    say(f"  adds {commits(len(found))}{f' in {merges} merge' + 's' * (merges > 1) if merges else ''}, newest first:")
    for email, text in found:
        if email not in machines:
            say(text)
    updates = [text for email, text in found if email in machines]
    if updates:
        say(f"    updates, merged by machine: {len(updates)}")
        for text in updates[:UPDATES_SHOWN]:
            say(f"  {text}")
        if len(updates) > UPDATES_SHOWN:
            by = shlex.join(f"--author={email}" for email in machines)
            say(f"      and {len(updates) - UPDATES_SHOWN} more; all {len(updates)}: git log --oneline --no-merges -F {by} {revisions}")
    keys = key_paths(revisions)
    if keys:
        say(f"  CHANGES KEYS OR WHO MAY RELEASE: {', '.join(keys)}")


def choose(asked, proposed):
    if asked is None:
        return proposed[0]
    if not COMMIT.match(asked):
        raise Refusal(f"{asked!r} is not a commit id")
    found = git("rev-parse", "--verify", "--quiet", f"{asked}^{{commit}}", check=False)
    if found.returncode != 0:
        raise Refusal(f"{asked} names no known commit")
    return found.stdout.strip()


def in_history(expected, proposed):
    """The commits of proposed in the history of expected, the newest commit
    the caller vouches for; raises Refusal when main lies beside it."""
    if not SHA.match(expected):
        raise Refusal(f"--main {expected!r} is not a full commit id")
    git("fetch", "--quiet", "--no-tags", "--filter=blob:none", "origin", expected, check=False)
    if git("cat-file", "-e", f"{expected}^{{commit}}", check=False).returncode != 0:
        raise Refusal(f"the repository has no commit {expected[:12]}, which --main names as the newest trusted commit; it may not be published yet")
    if not is_ancestor("refs/heads/main", expected) and not is_ancestor(expected, "refs/heads/main"):
        raise Refusal(f"main is at {out('rev-parse', 'refs/heads/main')[:12]}, which has diverged from {expected[:12]}, the newest commit trusted by --main; find out who pushed it")
    history = set(out("rev-list", expected).split())
    found = [main for main in proposed if main in history]
    if len(found) < len(proposed):
        say(f"WARNING: ignoring {commits(len(proposed) - len(found))} on {PROPOSED} outside the history of {expected[:12]}, the newest commit trusted by --main. Find out who proposed them.")
    if not found:
        raise Refusal(f"no commit in the history of {expected[:12]} was proposed")
    return found


def steering_key(given, allowed_signers, private):
    """The handle file to sign with and its name among the signers."""
    if given is None:
        handles = os.path.join(private, "handles")
        os.mkdir(handles)
        say("Reading the release key from the security key: have only the one you sign with plugged in.")
        say("The PIN it asks for is the security key's FIDO2 PIN, not its PIV or OpenPGP one.")
        if ssh_keygen("-q", "-K", "-N", "", cwd=handles).returncode != 0:
            raise Refusal(f"no key was read from a security key.\n{WHY}\nNothing was signed")
        candidates = sorted(os.path.join(handles, f) for f in os.listdir(handles) if not f.endswith(".pub"))
    else:
        candidates = [given]
    with open(allowed_signers) as f:
        signers = [line.split() for line in f]
    keys = []
    for path in candidates:
        shown = ssh_keygen("-y", "-f", path, stdout=subprocess.PIPE)
        blob = shown.stdout.split()[1] if shown.returncode == 0 else None
        keys += [(path, " ".join(fields[fields.index(blob) + 1:]) or blob) for fields in signers if blob in fields]
    if not keys:
        raise Refusal(f"{'the security key holds no key that is' if given is None else f'{given} is not'} among the signers in {allowed_signers}")
    if len(keys) > 1:
        raise Refusal("the security key holds more than one of the signers' keys; name the one to use with --key")
    return keys[0]


def signed_copy(commit, key, private):
    """commit with an SSH signature by key in namespace git, as git makes it.
    ssh-keygen runs on the terminal, because git would hide its request for
    the touch."""
    payload = git("cat-file", "commit", commit).stdout
    path = os.path.join(private, "commit")
    with open(path, "w") as f:
        f.write(payload)
    if ssh_keygen("-q", "-Y", "sign", "-n", "git", "-f", key, path).returncode != 0:
        raise Refusal(f"no signature was made.\n{WHY}\nNothing was signed")
    with open(path + ".sig") as f:
        signature = f.read().strip().replace("\n", "\n ")
    headers, _, message = payload.partition("\n\n")
    return git("hash-object", "-t", "commit", "-w", "--stdin", stdin=f"{headers}\ngpgsig {signature}\n\n{message}").stdout.strip()


def publish(new):
    """Pushes new to deploy without any force."""
    at = fetch_branch(DEPLOY)
    if at is not None and not is_ancestor(at, new):
        raise Refusal(f"{DEPLOY} moved to {at[:12]} after this release was prepared, so the release is no longer based on its head; run the command again")
    try:
        pushed = git("push", "--quiet", "origin", f"{new}:refs/heads/{DEPLOY}", check=False)
        holds = remote_head(DEPLOY)
    except (KeyboardInterrupt, Refusal):
        raise Unsettled(f"stopped during the push of {new}; run the command again, which says whether {DEPLOY} holds it")
    if holds != new:
        raise Refusal(f"the push to {DEPLOY} failed: {pushed.stderr.strip()}")


def names(servers):
    return f"{', '.join(servers[:-1])} and {servers[-1]}" if len(servers) > 1 else servers[0]


def release(remote, allowed_signers, machines, servers, given, expected, asked, private):
    require_signer(allowed_signers)
    clone(remote, private)
    head, line = fetch_branch(DEPLOY), fetch_branch(PROPOSED)
    if line is None:
        raise Refusal(f"{PROPOSED} does not exist: no main commit was proposed yet")
    proposed = proposed_mains(line)
    if expected is not None:
        proposed = in_history(expected, proposed)
    main = choose(asked, proposed)
    # The same count as `position` in release-record, by which releases are named.
    number = 1
    if head:
        own = int(out("rev-list", "--count", head, "--not", "refs/heads/main"))
        number += own
        say(f"Looking for the newest release on {DEPLOY}, which holds {commits(own)} of its own; each signature is checked until it is found.")
    current, strays = released(head, allowed_signers)
    if main == current and not strays:
        say(f"release-deploy: main {main[:12]} is the current release; nothing to release")
        return 0
    require_releasable(main, current, proposed)

    say(f"Release {number}, main {main}")
    say(f"  on main, which is {commits(int(out('rev-list', '--count', '--first-parent', f'{main}..refs/heads/main')))} ahead of it")
    newer = proposed.index(main)
    if newer:
        say(f"  not the newest: {newer} newer proposed commit{'s stay' if newer > 1 else ' stays'} unreleased")
    if current is None:
        if head:
            say(f"  WARNING: no commit on {DEPLOY} is signed by a listed release key, so this program sees no release and cannot say whether this commit is older than what the servers run. That is expected right after a release key was replaced. If you replaced none, stop here and ask.")
        say(f"  {'what it adds cannot be listed' if head else 'the first release'}: it covers everything on main up to this commit, {commits(int(out('rev-list', '--count', '--no-merges', main)))} since the repository's first, the newest being")
        say(changes(main, "--no-merges", "-1")[0][0][1])
    else:
        say(f"  on the current release, main {current[:12]} (deploy {head[:12]})")
        say_added(f"{current[:12]}..{main[:12]}", machines)
    if current and strays:
        say(f"  WARNING: {commits(len(strays))} on {DEPLOY} above the newest release, without a release key's signature or without exactly one Main: commit. Servers refuse them; this release goes on top and includes none of their files:")
        for commit in strays[:UPDATES_SHOWN]:
            say("    " + "".join(c if c.isprintable() else "?" for c in out("log", "-1", "--format=%h %cs %an: %s", commit)))
    say(f"  TO {names(servers)}: each takes it as soon as its own rules allow, whether or not another rejects it.")
    try:
        answer = input("Type yes to sign it: ")
    except EOFError:
        answer = ""
        say()
    if answer.strip() != "yes":
        raise Refusal("not confirmed, so nothing was signed")

    key, name = steering_key(given, allowed_signers, private)
    say(f"Signing with {name}: enter the security key's FIDO2 PIN if asked, then touch the key when it blinks.")
    new = signed_copy(deploy_commit(main, head), key, private)
    require_verified(new, allowed_signers, f"{new[:12]} does not verify against {allowed_signers}")
    say(f"The signature verifies. Pushing {new[:12]}.")
    publish(new)
    say(f"release-deploy: release {number}, main {main[:12]}, is on {DEPLOY} as {new[:12]}")
    return 0


def main():
    parser = argparse.ArgumentParser(prog="release-deploy", allow_abbrev=False, description="Sign a proposed main commit with a release key and push it as a release.")
    parser.add_argument("--remote", required=True, help="repository to release in")
    parser.add_argument("--allowed-signers", required=True, help="allowed-signers file of the release keys")
    parser.add_argument("--updates-by", action="append", default=[], metavar="EMAIL", help="author address of a program that merges updates; its commits are listed last")
    parser.add_argument("--server", action="append", required=True, metavar="NAME", help="a server that follows releases")
    parser.add_argument("--key", help="handle file of the release key; read from the security key when not given")
    parser.add_argument("--main", metavar="COMMIT", help="the newest commit on main that the caller trusts; commits outside its history are ignored")
    parser.add_argument("commit", nargs="?", help="proposed main commit; the newest when not given")
    args = parser.parse_args()
    key = args.key and os.path.abspath(args.key)
    for number in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(number, signal.default_int_handler)
    with tempfile.TemporaryDirectory(prefix="release-deploy.") as private:
        try:
            return release(args.remote, args.allowed_signers, args.updates_by, args.server, key, args.main, args.commit, private)
        except Refusal as e:
            print(f"release-deploy: {e}; nothing was released", file=sys.stderr)
            return 1
        except Unsettled as e:
            print(f"\nrelease-deploy: {e}", file=sys.stderr)
            return 1
        except KeyboardInterrupt:
            print("\nrelease-deploy: stopped; nothing was released", file=sys.stderr)
            return 130


if __name__ == "__main__":
    sys.exit(main())
