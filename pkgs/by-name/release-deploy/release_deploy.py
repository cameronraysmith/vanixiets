"""release-deploy: release a proposed main commit to the converging hosts,
with a steering key.

Usage:
  release-deploy --remote URL --allowed-signers FILE [--updates-by EMAIL]...
                 [--server NAME]... [--all] [--key HANDLE] [COMMIT]

Run by a person at a workstation. It takes COMMIT, or the newest main commit
`deploy-proposed` names, prints it with what it adds to the current release,
and asks for `yes`. What it adds is listed by commit, newest landing first,
without the merge commits, whose number it gives; commits whose author has an
--updates-by address come last and are cut short. It then makes the release commit (that commit's tree and,
as parents, the `deploy` head and the commit, or the commit alone for the
first release), signs it, verifies it against FILE, and pushes it to
`deploy-signed`. advance-deploy starts on that push and moves `deploy` there.

Without --all the servers, each --server in the order of the waves, take the
release one after another. With it the release carries one more trailer, and
every server takes it as soon as it can. A release already handed in for the
same commit in the other way is replaced; one that `deploy` holds already is
the current release, and --all changes nothing about it.

Refused, with nothing signed: a commit that was not proposed, one that is not
on main, one that does not descend from the released main commit, and a key
that is not in FILE.

The signature is made by ssh-keygen, which asks for the PIN on the terminal
and waits for the touch. Without --key the key's handle is read from the
plugged-in security key into a private directory first (`ssh-keygen -K`),
which asks for the PIN once more; with --key it is the handle file given. The
ssh agent is never asked. Only a key whose public half is in FILE signs.

`deploy-signed` is replaced whatever it holds, but only if it still holds what
it did when the release was printed, and only while `deploy` is where it was.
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
    SIGNED,
    Refusal,
    clone,
    deploy_commit,
    fetch_branch,
    git,
    out,
    proposed_mains,
    released_main,
    remote_head,
    require_releasable,
    require_release,
    require_signer,
    require_verified,
)

COMMIT = re.compile(r"^[0-9a-f]{7,40}$")
UPDATES_SHOWN = 15
# What holds the hosts' keys, and what decides whose release they take.
KEYS = ("sops/", "vars/", "modules/lib/fleet-convergence.nix", "modules/lib/_fleet-source.nix", "modules/home/users/*/meta.nix")
WHY = """ssh-keygen's line above gives the reason:
  incorrect passphrase   a wrong PIN; it used up one of the security key's tries
  device not found       no security key, or not the one that holds this key
  anything else          most often no touch before the security key stopped waiting"""


class Unsettled(Exception):
    """The push ended without saying whether deploy-signed holds the release."""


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


def verifies(commit, allowed_signers):
    try:
        require_verified(commit, allowed_signers, "")
    except Refusal:
        return False
    return True


def way(at_once):
    return "to all servers at once" if at_once else "to one server after another"


def waiting(signed, head, allowed_signers):
    """What deploy-signed holds: require_release's answer for a release deploy
    has not taken yet, or None, and a line that says so."""
    if signed is None:
        return None, "nothing"
    if signed == head:
        return None, "the current release"
    try:
        main, at_once = require_release(signed, head, allowed_signers)
    except Refusal as e:
        return None, f"{signed}, which cannot be released ({' '.join(str(e).split())}); this release replaces it"
    return (main, at_once), f"{signed}, a release of main {main[:12]} {way(at_once)} that {DEPLOY} has not taken yet; this release replaces it on the branch, but its signature stays good: whoever can push may hand it in again until {DEPLOY} moves"


def steering_key(given, allowed_signers, private):
    """The handle file to sign with and its name among the signers."""
    if given is None:
        handles = os.path.join(private, "handles")
        os.mkdir(handles)
        say("Reading the steering key from the security key: have only the one you sign with plugged in.")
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


def hand_in(new, signed, head):
    """Pushes new to deploy-signed if both branches are where they were."""
    if remote_head(DEPLOY) != head:
        raise Refusal(f"{DEPLOY} moved since this release was printed, so it would not be on the current one; run the command again")
    try:
        pushed = git("push", "--quiet", f"--force-with-lease=refs/heads/{SIGNED}:{signed or ''}", "origin", f"{new}:refs/heads/{SIGNED}", check=False)
        holds = remote_head(SIGNED)
    except (KeyboardInterrupt, Refusal):
        raise Unsettled(f"stopped during the push of {new}; run the command again, which says whether {SIGNED} holds it")
    if holds == new:
        return
    if holds != signed:
        raise Refusal(f"{SIGNED} changed since this release was printed; run the command again to see what it holds")
    raise Refusal(f"the push to {SIGNED} failed: {pushed.stderr.strip()}")


def names(servers, last):
    return f"{', '.join(servers[:-1])} {last} {servers[-1]}" if len(servers) > 1 else servers[0]


def release(remote, allowed_signers, machines, servers, at_once, given, asked, private):
    require_signer(allowed_signers)
    clone(remote, private)
    head, signed, line = fetch_branch(DEPLOY), fetch_branch(SIGNED), fetch_branch(PROPOSED)
    if line is None:
        raise Refusal(f"{PROPOSED} does not exist: no main commit was proposed yet")
    proposed = proposed_mains(line)
    main = choose(asked, proposed)
    current = released_main(head)
    if main == current:
        say(f"release-deploy: main {main[:12]} is the current release; nothing to release{'. --all changes nothing about a release that was taken: deploy it to the servers that wait' if at_once else ''}")
        return 0
    require_releasable(main, current, proposed)
    handed_in, holds = waiting(signed, head, allowed_signers)
    if handed_in == (main, at_once):
        say(f"release-deploy: a release of main {main[:12]} {way(at_once)} is already handed in as {signed[:12]}; {DEPLOY} has not taken it yet")
        return 0

    say(f"Release main {main}")
    say(f"  on main, which is {commits(int(out('rev-list', '--count', '--first-parent', f'{main}..refs/heads/main')))} ahead of it")
    newer = proposed.index(main)
    if newer:
        say(f"  not the newest: {newer} newer proposed commit{'s stay' if newer > 1 else ' stays'} unreleased")
    if current is None:
        say(f"  the first release: it covers everything on main up to this commit, {commits(int(out('rev-list', '--count', '--no-merges', main)))} since the repository's first, the newest being")
        say(changes(main, "--no-merges", "-1")[0][0][1])
    else:
        say(f"  on the current release, main {current[:12]} (deploy {head[:12]})")
        if not verifies(head, allowed_signers):
            say(f"  WARNING: the {DEPLOY} head is signed by none of the steering keys, so no host took it")
        say_added(f"{current[:12]}..{main[:12]}", machines)
    say(f"  {SIGNED} holds {holds}")
    if at_once:
        say(f"  TO ALL AT ONCE: to {names(servers, 'and')} at once; none of them has tried it first.")
        say("    Each takes it as soon as its own rules allow, whether or not another rejects this release or rejected an earlier one.")
        question = "All servers take this commit at once. Type yes to sign it: "
    else:
        say(f"  ONE AFTER ANOTHER: to {', then '.join(servers)}; each only once the one before took it and passed its check.")
        question = "The servers take this commit one after another. Type yes to sign it: "
    try:
        answer = input(question)
    except EOFError:
        answer = ""
        say()
    if answer.strip() != "yes":
        raise Refusal("not confirmed, so nothing was signed")

    key, name = steering_key(given, allowed_signers, private)
    say(f"Signing with {name}: enter the security key's FIDO2 PIN if asked, then touch the key when it blinks.")
    new = signed_copy(deploy_commit(main, head, at_once), key, private)
    require_release(new, head, allowed_signers)
    say(f"The signature verifies. Handing in {new[:12]}.")
    hand_in(new, signed, head)
    say(f"release-deploy: main {main[:12]} is released {way(at_once)} as {new[:12]} on {SIGNED}; advance-deploy starts on this push and moves {DEPLOY}{' and every wave branch' if at_once else ''} to it")
    return 0


def main():
    parser = argparse.ArgumentParser(prog="release-deploy", description="Sign a proposed main commit with a steering key and hand it in as a release.")
    parser.add_argument("--remote", required=True, help="repository to release in")
    parser.add_argument("--allowed-signers", required=True, help="allowed-signers file of the steering keys")
    parser.add_argument("--updates-by", action="append", default=[], metavar="EMAIL", help="author address of a program that merges updates; its commits are listed last")
    parser.add_argument("--server", action="append", required=True, metavar="NAME", help="a server that follows releases, in the order they take one")
    parser.add_argument("--all", action="store_true", help="every server takes the release as soon as it can, instead of one after another")
    parser.add_argument("--key", help="handle file of the steering key; read from the security key when not given")
    parser.add_argument("commit", nargs="?", help="proposed main commit; the newest when not given")
    args = parser.parse_args()
    key = args.key and os.path.abspath(args.key)
    for number in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(number, signal.default_int_handler)
    with tempfile.TemporaryDirectory(prefix="release-deploy.") as private:
        try:
            return release(args.remote, args.allowed_signers, args.updates_by, args.server, args.all, key, args.commit, private)
        except Refusal as e:
            print(f"release-deploy: {e}; nothing was handed in", file=sys.stderr)
            return 1
        except Unsettled as e:
            print(f"\nrelease-deploy: {e}", file=sys.stderr)
            return 1
        except KeyboardInterrupt:
            print("\nrelease-deploy: stopped; nothing was handed in", file=sys.stderr)
            return 130


if __name__ == "__main__":
    sys.exit(main())
