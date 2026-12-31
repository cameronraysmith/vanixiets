"""Make the new keys the repository stores, write every public half, re-encrypt every file and compare the result.

Usage: with-operator-key replace-keys-and-reencrypt --expect COMMIT [DIR] [--root DIR] [--plan FILE]
       replace-keys-and-reencrypt --make-directory [DIR]
       sudo cat /var/lib/sops-nix/key.txt | replace-keys-and-reencrypt --machine-key NAME --expect COMMIT DIR
           [--root DIR] [--plan FILE] [--installed FILE]
       ssh LOGIN@HOST [sudo -n] cat /var/lib/sops-nix/key.txt | replace-keys-and-reencrypt --machine-key NAME
           --expect COMMIT DIR --install-over-ssh LOGIN@HOST [--root DIR] [--plan FILE] [--installed FILE]

One command for the whole re-encryption, run by a person at a terminal with
one identity in reach that opens every file as it stands, which is what
`with-operator-key` gives it. COMMIT is the commit the workspace was made
at, the prepared change, or at least its first 12 characters. DIR holds two
directories: `public`, the public halves, and `private`, the private
halves of the keys kept outside the repository. Its default is
`.local/state/vanixiets-reencryption` in the account's home as the
password database names it, since `with-operator-key` points HOME
elsewhere; a restart of the machine does not empty it. `--make-directory`
makes it, with no key in reach: DIR, `DIR/public` and `DIR/private` for
this account alone, and on a Mac DIR marked as left out of Time Machine,
which otherwise copies the home, and the private halves in it, every hour.
The plan (default: plan.json beside this program) is the one
`apply-public-halves` follows.
The steps run in this order; each is named before it runs and followed by
`ok <step>`, and the first that fails stops the run:

1. start checks. Nothing is changed unless all of these hold:
   - standard input and standard error are a terminal, since the comparison
     asks for the recovery key there;
   - DIR and `DIR/public` belong to this account, no other account can
     write to them, and `DIR/public` holds only public halves of the plan's
     keys and the two tables;
   - on a Mac, Time Machine leaves DIR out;
   - every key this command does not make has its public half there under
     its final name, and none of them has a `<name>.new`, which the step
     that makes such a key leaves when it stops before the private half is
     stored. This command makes the keys the plan stores in the repository
     (`stored`) and the ones it keeps outside it (`outside`);
   - no scratch file of an interrupted run is left in the tree or in
     `DIR/private`;
   - the commit under the working copy is COMMIT, the prepared change. At
     that commit every place the plan names still holds the recipient the
     plan expects there, and every stored key file still has a reader that is
     not post-quantum;
   - the files the plan lists under `mustLack` lack that leaf, at that
     commit and in the working copy;
   - the working copy differs from that commit only in files this procedure
     writes: `.sops.yaml`, the registry and `key.json` files of the plan and
     the encrypted files;
   - the identity in reach opens every stored key file that is read;
   - sops encrypts a trial value, which is thrown away, to the readers the
     plan lists for the stored keys, so a reader sops cannot encrypt to is
     found before any key is made;
   - every key kept outside the repository whose public half is in
     `DIR/public` still has its private file in `DIR/private`.
   The step also names, without removing them, the private files still in
   `DIR/private` and any directory a killed `with-operator-key` left in
   the temporary directory.
2. new keys stored alone: for each stored key that keeps no earlier
   identity and that no other new key reads, a new post-quantum identity is
   encrypted to the readers the plan lists and replaces the stored file.
3. new keys stored ahead of the earlier key (`keepsEarlier`): the stored
   file is decrypted, and its replacement holds the new identity first and
   the earlier one after it.
4. new keys stored for other new keys to read: as step 2, for a stored key
   whose readers are keys made in steps 2 and 3.
5. new keys kept outside the repository (`outside`): the identity is
   written to `DIR/private/<name>`, a directory only this account can
   enter. Nothing outside this machine is changed by this command: what the
   person does with those files is printed after the comparison, and they
   stay there until the person removes them.
6. public halves: `apply-public-halves`.
7. re-encryption: `reencrypt-all`.
8. leftover files: no scratch file is left in the tree or in `DIR/private`.
9. comparison: `compare-reencrypted`, with the recovery key, and for every
   stored key the public half of the identity the stored file holds first.

A new identity exists only in this program's memory until it is stored. Its
public half is written to `DIR/public` as `<name>.new` before the private
half is stored and renamed to `<name>` after, so a public half under its
final name always has a stored private half.

Whether a step is done is read from the tree and DIR, never from a record
of an earlier run, so the same command resumes after any stop:

- a key whose public half is in `DIR/public` under its final name is done;
- a stored file that has exactly its planned readers holds the new key, and
  is never written again. With a `<name>.new` beside it in `DIR/public`
  the public half is renamed; without one the run stops, since the public
  half of a stored key is lost;
- a `<name>.new` whose stored file still has its earlier readers names a
  key that was never stored; it is removed and the key is made again;
- a key kept outside whose private file exists is never made again: its
  public half is read from that file. One whose public half has its final
  name and whose private file is gone stops the run: this command cannot
  tell a key the person stored and removed from one that was lost;
- the public halves are written when a place in the tree still holds the
  earlier recipient or a table is missing;
- a file whose readers are the table's is not rotated again;
- the comparison runs every time.

The recovery key is asked for when the comparison starts and not before,
at the terminal with echo off. The clipboard is cleared straight after it
is read, also when the prompt is interrupted. It is handed to
`age-keygen -y` on standard input and, as `SOPS_AGE_KEY`, to each sops
process that opens a current file; it is never in this program's
environment or in a file.

Exit 0 only when the comparison has passed, 1 when a step stopped, 2 on
usage. This program runs no jj command, commits nothing and changes nothing
outside the repository and DIR.

With `--machine-key NAME` it replaces one running machine's key, the
plan's entry for NAME, and nothing else. It decrypts with that machine's own
current key, which it reads from standard input before it prints anything.
That input is the machine's installed key file, piped in by `sudo cat`, so
that sudo asks for its password at the terminal. The key is held in memory
and handed only to `age-keygen -y`, on standard input, and to the sops
processes that need it, as `SOPS_AGE_KEY`, in an
environment holding no other identity source and an empty HOME. COMMIT is the
prepared change's commit, which must be the commit under the working copy or
one of its ancestors, as in a working copy whose parent joins several changes.
The files this run writes must be the same at COMMIT as under the working
copy. The current key is the one `sops/machines/NAME/key.json` names at
COMMIT, and the stored file there must not already have the planned readers.
The steps:

1. start checks;
2. the new key stored ahead of the earlier one, which is the piped identity
   of the current key, so the stored file holds the new identity and the
   current one and no other;
3. the public halves;
4. the re-encryption of every file the current key reads;
5. leftover files;
6. the comparison, which opens each rotated file with the new identity alone
   and compares it with its version at COMMIT opened with the current key;
7. the installed key. This step reads FILE (default
   /var/lib/sops-nix/key.txt) through `sudo` and refuses unless FILE holds
   NAME's current key, so that another machine's key file is never replaced.
   It then writes the stored file's contents there with mode 400, as clan's
   upload does, and reads back FILE's public halves.

A run that finds the new key stored by an earlier run takes the new identity
from the stored file with the caller's own identity, as `with-root-key` gives
it, and never makes the key again. Besides the repository and DIR it writes
only FILE.

With `--install-over-ssh LOGIN@HOST` FILE is on HOST, not here: it is read
and written through `ssh LOGIN@HOST`, directly when LOGIN is root and
through `sudo -n` otherwise.
"""

import json
import os
import pwd
import re
import select
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile
import termios
import traceback
from pathlib import Path

import yaml

import apply_public_halves
import compare_reencrypted
import reencrypt_all

ME = "replace-keys-and-reencrypt"
STORING = ".storing"
SCRATCH = re.compile(r"\.(reencrypting|storing|applying|unsetting)(\.|$)")
IDENTITY = compare_reencrypted.IDENTITY
POST_QUANTUM = apply_public_halves.POST_QUANTUM
ATTEMPTS = 3
MAKE = "--make-directory"
USAGE = (
    f"usage: {ME} --expect COMMIT [DIR] [--root DIR] [--plan FILE]\n"
    "  COMMIT: the commit the workspace was made at, or at least its first 12 characters\n"
    f"       {ME} {MAKE} [DIR]\n"
    f"       sudo cat /var/lib/sops-nix/key.txt | {ME} --machine-key NAME --expect COMMIT DIR [--root DIR] [--plan FILE] "
    "[--installed FILE]\n"
    f"       ssh LOGIN@HOST [sudo -n] cat /var/lib/sops-nix/key.txt | {ME} --machine-key NAME --expect COMMIT DIR "
    "--install-over-ssh LOGIN@HOST [--root DIR] [--plan FILE] [--installed FILE]"
)
INSTALLED = "/var/lib/sops-nix/key.txt"
# The wrapper of this program names the path it was called by, for the line that resumes a run.
INVOKED_AS = "READER_REENCRYPTION_INVOKED_AS"
REMOTE = re.compile(r"([a-z_][a-z0-9_-]*)@[A-Za-z0-9][A-Za-z0-9.-]*")


class Stop(Exception):
    """A step cannot go on; the message says what failed and what holds now."""


def say(text):
    print(text, flush=True)


def tool(*command, stdin=None, env=None):
    return subprocess.run(command, input=stdin, env=env, capture_output=True)


def said(result):
    return result.stderr.decode(errors="replace").strip()


def git(root, *args):
    return tool("git", "-C", str(root), *args, env={**os.environ, "GIT_OPTIONAL_LOCKS": "0"})


def as_root(remote, *command):
    """`command` as root where the installed key file is: here through sudo,
    or on `remote` through ssh, directly as root and with `sudo -n` as any
    other login. The remote line holds no single quote of its own, so the
    login's shell, POSIX or fish, reads it alike."""
    if remote is None:
        return ["sudo", *command]
    elevated = list(command) if REMOTE.fullmatch(remote).group(1) == "root" else ["sudo", "-n", *command]
    return ["ssh", remote, shlex.join(elevated)]


def flush_folder(folder):
    handle = os.open(folder, os.O_RDONLY)
    try:
        os.fsync(handle)
    finally:
        os.close(handle)


def write_flushed(path, data, mode):
    handle = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, mode)
    with os.fdopen(handle, "wb") as file:
        file.write(data)
        file.flush()
        os.fsync(file.fileno())


def rename(source, target):
    os.replace(source, target)
    flush_folder(target.parent)


class Run:
    def __init__(self, root, state, plan, resume, expect, make):
        self.root, self.state, self.plan, self.resume, self.expect = root, state, plan, resume, expect
        self.make = make
        self.keys = plan["keys"]
        self.names = [key["name"] for key in self.keys]
        self.pub, self.private = state / "public", state / "private"
        self.notes = {}
        # With --machine-key: the machine, its installed key file and the
        # login that reaches it over ssh, if any, the identities piped in,
        # the commit the comparison reads, the earlier identity kept in the
        # stored file, and what this run stored.
        self.machine, self.installed, self.remote, self.held, self.base = None, None, None, "", "HEAD"
        self.earlier, self.made = None, {}

    def half(self, name):
        return self.pub / name

    def unfinished(self, name):
        return self.pub / f"{name}.new"

    def reader(self, name, of):
        """The recipient of a reader the plan lists for the stored file `of`."""
        try:
            if name in self.names:
                if not self.half(name).is_file():
                    raise Stop(f"{name}, a reader of {of}, has no public half in {self.pub} yet")
                recipient = apply_public_halves.public_half(self.half(name))
            else:
                tree = apply_public_halves.Tree(self.root)
                recipient = apply_public_halves.recipient_of(name, {}, apply_public_halves.anchors(tree), tree)
        except apply_public_halves.Refuse as refusal:
            raise Stop(str(refusal)) from None
        if not recipient.startswith(POST_QUANTUM):
            raise Stop(f"{name}, a reader the plan lists for {of}, is not a post-quantum key")
        return recipient

    def planned(self, key):
        return {self.reader(name, key["stored"]) for name in key["storedReaders"]}

    def is_stored(self, key):
        """Whether the stored file has exactly its planned readers, which it
        has only once this procedure has written it."""
        have = apply_public_halves.header_readers(self.root / key["stored"])
        return len(have) == len(set(have)) and set(have) == self.planned(key)

    def start_over(self, lost=()):
        made = " ".join(shlex.quote(str(self.half(k["name"]))) for k in self.keys if k.get("stored") or k["name"] in lost)
        return (
            "To start over: `jj restore --from @-` in this workspace, which restores every file from the parent "
            f"commit, then `rm -f {made} {shlex.quote(str(self.pub))}/*.new {shlex.quote(str(self.pub))}/table.tsv "
            f"{shlex.quote(str(self.pub))}/replacements.tsv`, then the same command. The keys in {self.private} are kept."
        )


def stored_alone(run):
    return [k for k in run.keys if k.get("stored") and not k.get("keepsEarlier") and not set(k["storedReaders"]) & set(run.names)]


def stored_ahead(run):
    return [k for k in run.keys if k.get("stored") and k.get("keepsEarlier")]


def stored_for_new_keys(run):
    return [k for k in run.keys if k.get("stored") and not k.get("keepsEarlier") and set(k["storedReaders"]) & set(run.names)]


def kept_outside(run):
    return [k for k in run.keys if "outside" in k]


def plan_problems(run):
    names = run.names
    if len(names) != len(set(names)):
        return "it names a key twice"
    for key in run.keys:
        name = key["name"]
        if key.get("stored") and "outside" in key:
            return f"{name} is both stored in the repository and kept outside it"
        if key.get("stored") and not key.get("storedReaders"):
            return f"{name} is stored and lists no reader"
        if key.get("keepsEarlier") and not (key.get("stored") and key.get("old")):
            return f"{name} keeps an earlier identity and names no stored file or no earlier recipient"
        if key.get("keepsEarlier") and set(key["storedReaders"]) & set(names):
            return f"{name} keeps an earlier identity and is read by another new key"
    made_first = {k["name"] for k in stored_alone(run) + stored_ahead(run)}
    for key in stored_for_new_keys(run):
        late = sorted(set(key["storedReaders"]) & set(names) - made_first)
        if any("outside" in k or k.get("stored") for k in run.keys if k["name"] in late):
            return f"{key['name']} has {', '.join(late)} as a reader, which this command does not create before {key['name']}"
    return None


def public_directory(run):
    pub = run.pub
    for folder in (run.state, pub):
        if not folder.is_dir():
            raise Stop(
                f"{folder} is not a directory. The public halves of the keys made before this command belong in {pub}. "
                f"Make the directory, which needs no key: {run.make}"
            )
        owner = folder.stat()
        if owner.st_uid != os.getuid() or owner.st_mode & 0o022:
            raise Stop(
                f"{folder} belongs to another account or another account can write to it, so a public half in it may "
                f"not be the one that was made. Make it writable only by you: chmod go-w {shlex.quote(str(folder))}"
            )
    if sys.platform == "darwin":
        for folder in (run.state, run.private):
            if folder.is_dir() and not excluded_from_backup(folder):
                raise Stop(
                    f"{folder} is not marked as left out of Time Machine, which would copy the private halves kept in "
                    f"{run.private} into every backup. Mark it, which needs no key: {run.make}"
                )
    here = {k["name"] for k in run.keys if k.get("stored") or "outside" in k}
    present = {p.name for p in pub.iterdir()}
    known = set(run.names) | {f"{n}.new" for n in run.names} | set(apply_public_halves.OUTPUTS)
    stray = sorted(present - known)
    if stray:
        raise Stop(f"{pub} holds {', '.join(stray)}, which no key of the plan is named after. Move it away")
    unfinished = sorted(n for n in run.names if n not in here and f"{n}.new" in present)
    if unfinished:
        raise Stop(
            f"{pub} holds a `.new` file for {', '.join(unfinished)}: the step that makes that key stopped before its "
            "private half was stored, so that private half is lost. Run that step again"
        )
    missing = sorted(n for n in run.names if n not in here and n not in present)
    if missing:
        raise Stop(
            f"{pub} has no public half for {', '.join(missing)}. This command does not make those keys: each is made "
            "where it is used, and its public half is brought here first"
        )
    halves = {}
    try:
        for name in run.names:
            if name in present:
                halves[name] = apply_public_halves.public_half(run.half(name))
    except apply_public_halves.Refuse as refusal:
        raise Stop(str(refusal)) from None
    twice = sorted(n for n in halves if list(halves.values()).count(halves[n]) > 1)
    if twice:
        raise Stop(f"{', '.join(twice)} have the same public half in {pub}")


def scratch_files(run):
    """Scratch files an interrupted run of this program or of the three it runs left in the tree."""
    found = set()
    for tree in ("secrets", "sops", "vars"):
        if (run.root / tree).is_dir():
            found |= {p for p in (run.root / tree).rglob(".*") if p.is_file() and SCRATCH.search(p.name)}
    places = {".sops.yaml"} | {k["registry"] for k in run.keys} | {k["keyJson"] for k in run.keys if k.get("keyJson")}
    for place in places:
        found |= {p for p in (run.root / place).parent.glob(".*") if p.is_file() and SCRATCH.search(p.name)}
    return sorted(p.relative_to(run.root).as_posix() for p in found)


def private_scratch_files(run):
    """Scratch files a killed run left where the keys kept outside the repository are written."""
    if not run.private.is_dir():
        return []
    return sorted(str(p) for p in run.private.glob(".*") if p.is_file() and SCRATCH.search(p.name))


def no_scratch_file(run):
    left, private = scratch_files(run), private_scratch_files(run)
    removal = [f"(cd {shlex.quote(str(run.root))} && rm {' '.join(shlex.quote(p) for p in left)})"] * bool(left)
    removal += [f"rm {' '.join(shlex.quote(p) for p in private)}"] * bool(private)
    left += private
    if left:
        raise Stop(
            f"an interrupted run left {', '.join(left)}. Each is a scratch copy: the file beside one in the tree is "
            "unchanged, and the next jj snapshot of the working copy would add the copy as a new file; one among the "
            f"private halves contains a key whose public half was never written. Remove them: {' ; '.join(removal)}"
        )


class Parent(apply_public_halves.Tree):
    """The files of the commit under the working copy, or of `rev`."""

    def __init__(self, root, rev="HEAD"):
        super().__init__(root)
        self.rev = rev

    def text(self, file):
        if file not in self.texts:
            shown = git(self.root, "show", f"{self.rev}:./{file}")
            if shown.returncode != 0:
                raise apply_public_halves.Refuse(f"{file} does not exist there")
            self.texts[file] = shown.stdout.decode(errors="replace")
        return self.texts[file]


def parent_is_prepared(run):
    head = git(run.root, "rev-parse", "--verify", "--quiet", "HEAD^{commit}")
    if head.returncode != 0:
        raise Stop(f"{run.root} is not a checkout with a commit under the working copy")
    commit = head.stdout.decode().strip()
    run.notes["parent"] = commit
    if not commit.startswith(run.expect):
        raise Stop(
            f"the commit under the working copy is {commit}, not {run.expect}, which this run was told to expect. "
            "Run this in the workspace made at the prepared change, with nothing committed on top of it. In a jj "
            "workspace that commit is the parent of the working-copy commit: jj log -r @-"
        )
    parent = Parent(run.root)
    try:
        for key in run.keys:
            current = key["old"] or f"pending-{key['name']}"
            for file, what, form in apply_public_halves.places(key):
                parent.replace(file, what, form, current, f"unmade-{key['name']}")
        for key in run.keys:
            if key.get("stored"):
                readers = apply_public_halves.readers_in(parent.text(key["stored"]))
                if all(r.startswith(POST_QUANTUM) for r in readers):
                    raise apply_public_halves.Refuse(f"{key['stored']} has only post-quantum readers there")
    except apply_public_halves.Refuse as refusal:
        raise Stop(
            f"the commit under the working copy, {commit[:12]}, is not the prepared change: {refusal}. Run this in "
            "the workspace made at the prepared change, with nothing committed on top of it"
        ) from None
    return parent


def has_leaf(text, leaf):
    document = yaml.safe_load(text)
    return isinstance(document, dict) and leaf in document


def leaves_are_gone(run, parent):
    rule = run.plan.get("mustLack")
    if not rule:
        return
    held = []
    for file in rule["files"]:
        try:
            if has_leaf(parent.text(file), rule["leaf"]):
                held.append(f"{file} at the commit under the working copy")
        except apply_public_halves.Refuse:
            held.append(f"{file}, which that commit does not have")
        path = run.root / file
        if not path.is_file() or has_leaf(path.read_text(), rule["leaf"]):
            held.append(f"{file} in the working copy")
    if held:
        raise Stop(
            f"the entry {rule['leaf']} must be removed from the encrypted files before the re-encryption, but it is still in {'; '.join(held)}. "
            f"Remove it in an ancestor of this change: with-operator-key unset-leaf {rule['leaf']} {' '.join(rule['files'])}"
        )


def changed_paths(root):
    status = git(root, "status", "--porcelain=v1", "-z", "--untracked-files=all")
    if status.returncode != 0:
        raise Stop(f"git status failed in {root}: {said(status)}")
    entries = status.stdout.decode(errors="replace").split("\0")
    paths, at = [], 0
    while at < len(entries):
        entry = entries[at]
        at += 1
        if not entry:
            continue
        paths.append(entry[3:])
        if entry[0] in "RC":
            paths.append(entries[at])
            at += 1
    return paths


def only_this_procedures_changes(run):
    ours = {".sops.yaml"} | {k["registry"] for k in run.keys} | {k["keyJson"] for k in run.keys if k.get("keyJson")}
    ours |= set(apply_public_halves.encrypted_files(run.root))
    foreign = sorted(set(changed_paths(run.root)) - ours)
    if foreign:
        shown = ", ".join(foreign[:10]) + (f" and {len(foreign) - 10} more" if len(foreign) > 10 else "")
        raise Stop(
            f"the working copy holds changes this procedure does not make: {shown}. They would be committed with the "
            "re-encryption. Take them out of this workspace"
        )


def identity_opens_what_is_read(run):
    """Every stored key file whose earlier identity is kept is opened before any key is made."""
    for key in stored_ahead(run):
        stored = run.root / key["stored"]
        if not stored.is_file():
            raise Stop(f"{key['stored']}, which is to hold the private half of {key['name']}, does not exist")
        if run.half(key["name"]).exists() or run.is_stored(key):
            continue
        opened = tool("sops", "decrypt", str(stored))
        if opened.returncode != 0:
            raise Stop(
                f"no available identity can decrypt {key['stored']}, which contains the earlier identity of {key['name']}: "
                f"{said(opened)}. Run this under with-operator-key"
            )


def sops_encrypts_to_the_planned_readers(run):
    """The readers that are no keys of the plan are the ones every stored
    key and every rotated file is encrypted to."""
    readers = set()
    for key in run.keys:
        if key.get("stored"):
            readers |= {run.reader(name, key["stored"]) for name in key["storedReaders"] if name not in run.names}
    if not readers:
        return
    trial = tool(
        "sops", "--config", os.devnull, "encrypt", "--age", ",".join(sorted(readers)),
        "--filename-override", "secret", "--input-type", "binary", "--output-type", "json",
        stdin=b"a trial value\n",
    )  # fmt: skip
    if trial.returncode != 0 or set(apply_public_halves.readers_in(trial.stdout.decode(errors="replace"))) != readers:
        raise Stop(
            f"sops cannot encrypt to the {len(readers)} readers the plan lists for the stored keys: {said(trial)}. "
            "A reader held on a hardware key needs its age plugin on PATH, as the dev shell has it"
        )


def start_checks(run):
    if not (os.isatty(0) and os.isatty(2)):
        raise Stop(
            "standard input or standard error is not a terminal. The comparison asks for the recovery key at the "
            "terminal, so run this in your own terminal window"
        )
    if not (run.root / ".sops.yaml").is_file():
        raise Stop(f"{run.root} has no .sops.yaml; run from the repository's root or name it with --root")
    problem = plan_problems(run)
    if problem:
        raise Stop(f"the plan cannot be followed: {problem}")
    public_directory(run)
    no_scratch_file(run)
    parent = parent_is_prepared(run)
    leaves_are_gone(run, parent)
    only_this_procedures_changes(run)
    identity_opens_what_is_read(run)
    sops_encrypts_to_the_planned_readers(run)
    for key in kept_outside(run):
        if run.half(key["name"]).exists():
            held_outside(run, key)
    for note in still_private(run) + leftover_identity_folders():
        say(f"  note: {note}")
    return f"the commit under the working copy is {run.notes['parent'][:12]}; nothing was changed"


def still_private(run):
    names = [k["name"] for k in kept_outside(run) if (run.private / k["name"]).is_file()]
    if not names:
        return []
    return [
        f"{run.private} still holds the private half of {', '.join(names)}. It stays there until you have stored it "
        "as the closing summary of this command says and have run the `rm -rf` printed there"
    ]


def leftover_identity_folders():
    """Directories a killed `with-operator-key` left in the temporary
    directory. They are named and never removed here: another run of it may
    be using one."""
    mine = [Path(os.environ[name]).resolve() for name in ("SOPS_AGE_KEY_FILE", "HOME") if os.environ.get(name)]
    notes = []
    for path in sorted(Path(os.environ.get("TMPDIR") or "/tmp").glob("with-sops-identity.*")):
        if path.is_dir() and not any(path.resolve() in (own, *own.parents) for own in mine):
            notes.append(
                f"{path} is left by a with-operator-key or with-root-key that was killed, and may hold the identity it "
                f"derived. If no other one is running, remove it: rm -rf {shlex.quote(str(path))}"
            )
    return notes


def new_identity():
    """A new post-quantum identity as age-keygen writes it, and its public half."""
    made = tool("age-keygen", "-pq")
    if made.returncode != 0 or len(IDENTITY.findall(made.stdout.decode(errors="replace"))) != 1:
        raise Stop(f"age-keygen made no identity: {said(made)}")
    public = tool("age-keygen", "-y", stdin=made.stdout)
    recipients = public.stdout.decode(errors="replace").split()
    if public.returncode != 0 or len(recipients) != 1 or not recipients[0].startswith("age1pq1"):
        raise Stop("age-keygen gave no post-quantum public half for the identity it made")
    return made.stdout, recipients[0]


def write_unfinished(run, name, recipient):
    path = run.unfinished(name)
    path.unlink(missing_ok=True)
    write_flushed(path, f"Public key: {recipient}\n".encode(), 0o644)


def publish(run, name):
    """The public half takes its final name, which says its private half is stored."""
    rename(run.unfinished(name), run.half(name))


def store(run, key):
    """Returns "made", "published" for a key an earlier run stored and this
    one gave its final name, or "done"."""
    name, stored = key["name"], run.root / key["stored"]
    if not stored.is_file():
        raise Stop(f"{key['stored']}, which is to hold the private half of {name}, does not exist")
    planned = run.planned(key)
    if run.half(name).exists():
        if not run.is_stored(key):
            raise Stop(
                f"{run.half(name)} is there, but {key['stored']} does not have the readers planned for it, so it does "
                f"not hold that key. {run.start_over()}"
            )
        return "done"
    if run.is_stored(key):
        if not run.unfinished(name).exists():
            raise Stop(
                f"{key['stored']} holds the new key of {name}, and its public half is neither {run.half(name)} nor "
                f"{run.unfinished(name)}: it was removed. {run.start_over()}"
            )
        publish(run, name)
        return "published"
    run.unfinished(name).unlink(missing_ok=True)

    earlier = b""
    if run.earlier is not None:
        earlier = run.earlier.encode()
    elif key.get("keepsEarlier"):
        opened = tool("sops", "decrypt", str(stored))
        if opened.returncode != 0:
            raise Stop(f"sops could not decrypt {key['stored']}: {said(opened)}")
        earlier = opened.stdout
        held = len(IDENTITY.findall(earlier.decode(errors="replace")))
        if held != 1:
            raise Stop(f"{key['stored']} holds {held} identities, not the one earlier identity of {name}")
    identity, recipient = new_identity()
    write_unfinished(run, name, recipient)
    try:
        sealed = tool(
            "sops", "--config", os.devnull, "encrypt", "--age", ",".join(sorted(planned)),
            "--filename-override", stored.name, "--input-type", "binary", "--output-type", "json",
            stdin=identity + earlier,
        )  # fmt: skip
        if sealed.returncode != 0:
            raise Stop(f"sops could not encrypt the new key of {name}: {said(sealed)}")
        readers = apply_public_halves.readers_in(sealed.stdout.decode())
        if len(readers) != len(set(readers)) or set(readers) != planned:
            raise Stop(f"sops encrypted the new key of {name} to other readers than the planned ones")
        scratch = stored.with_name(f".{stored.name}{STORING}")
        scratch.unlink(missing_ok=True)
        try:
            write_flushed(scratch, sealed.stdout, stat.S_IMODE(stored.stat().st_mode))
            rename(scratch, stored)
        finally:
            scratch.unlink(missing_ok=True)
    except Stop:
        run.unfinished(name).unlink(missing_ok=True)
        raise
    publish(run, name)
    run.made[name] = identity + earlier
    return "made"


def private_folder(run, create):
    folder = run.private
    try:
        found = os.lstat(folder)
    except FileNotFoundError:
        if not create:
            return None
        os.mkdir(folder, 0o700)
        return folder
    if not stat.S_ISDIR(found.st_mode) or found.st_uid != os.getuid() or found.st_mode & 0o077:
        raise Stop(
            f"{folder} is not a directory that belongs to this account and that only it can enter, so no private "
            "half is written there. Move it away, or if it is yours: chmod 700 it"
        )
    return folder


def public_half_of_file(path):
    public = tool("age-keygen", "-y", str(path))
    recipients = public.stdout.decode(errors="replace").split()
    if public.returncode != 0 or len(recipients) != 1 or not recipients[0].startswith("age1pq1"):
        raise Stop(f"{path} does not hold exactly one post-quantum identity")
    return recipients[0]


def held_outside(run, key):
    """The private file of a key kept outside the repository whose public
    half has its final name. That file is the only sign this program has
    that somebody holds the key."""
    name = key["name"]
    folder = private_folder(run, create=False)
    file = folder / name if folder else None
    if not (file and file.exists()):
        raise Stop(
            f"{run.half(name)} is there and {run.private / name} is not, so the private half of {name} is no longer "
            f"where this command wrote it. If you stored it as this command printed and then removed {run.private}, "
            "the re-encryption is finished and this command has nothing left to do. If it was lost before you stored "
            "it, that key is lost, and files may be encrypted to it; the root keys and the recovery key can still "
            f"decrypt them. {run.start_over(lost=[name])}"
        )
    try:
        same = public_half_of_file(file) == apply_public_halves.public_half(run.half(name))
    except apply_public_halves.Refuse as refusal:
        raise Stop(str(refusal)) from None
    if not same:
        raise Stop(f"{file} does not hold the key whose public half is {run.half(name)}")
    return file


def keep_outside(run, key):
    name = key["name"]
    if run.half(name).exists():
        held_outside(run, key)
        return "done"
    folder = private_folder(run, create=False)
    file = folder / name if folder else None
    if file and file.exists():
        outcome, recipient = "published", public_half_of_file(file)
    else:
        folder = private_folder(run, create=True)
        file = folder / name
        identity, recipient = new_identity()
        scratch = folder / f".{name}{STORING}"
        scratch.unlink(missing_ok=True)
        try:
            write_flushed(scratch, identity, 0o600)
            rename(scratch, file)
        finally:
            scratch.unlink(missing_ok=True)
        outcome = "made"
    write_unfinished(run, name, recipient)
    publish(run, name)
    return outcome


def make_keys(select, how):
    def step(run):
        counts = {"made": 0, "published": 0, "done": 0}
        keys = select(run)
        for key in keys:
            outcome = how(run, key)
            counts[outcome] += 1
            where = key.get("stored") or run.private / key["name"]
            say(
                f"  {key['name']}: "
                + {
                    "made": f"made; private half in {where}, public half in {run.half(key['name'])}",
                    "published": f"its private half was already in {where}; public half now in {run.half(key['name'])}",
                    "done": "already done",
                }[outcome]
            )
        for outcome, count in counts.items():
            run.notes[outcome] = run.notes.get(outcome, 0) + count
        if not keys:
            return "the plan has none"
        return f"{counts['made']} made, {counts['published']} given their final name, {counts['done']} already done"

    return step


def write_public_halves(run):
    try:
        found = apply_public_halves.survey(run.root, run.pub, run.plan)
    except apply_public_halves.Refuse as refusal:
        raise Stop(f"apply-public-halves refuses: {refusal}. It wrote nothing") from None
    table = run.pub / "table.tsv"
    listed = None
    if table.is_file() and (run.pub / "replacements.tsv").is_file():
        try:
            listed = [row[0] for row in reencrypt_all.rows(table)]
        except (OSError, ValueError):
            listed = None
    run.notes["halves"] = len(found.keys)
    if not found.tree.changed and listed == [row[0] for row in found.table]:
        return f"already done: the tree holds the {len(found.keys)} public halves and {table} lists {len(listed)} files"
    apply_public_halves.write(run.pub, found)
    return (
        f"ran: {len(found.keys)} public halves, {len(found.tree.changed)} files of the tree written; "
        f"{table} lists {len(found.table)} encrypted files"
    )


def table_rows(run):
    try:
        return reencrypt_all.rows(run.pub / "table.tsv")
    except (OSError, ValueError) as error:
        raise Stop(f"the table cannot be followed: {error}") from None


def has_its_readers(run, file, expected):
    path = run.root / file
    return path.is_file() and set(reencrypt_all.readers(path)) == expected


def reencrypt(run):
    table = table_rows(run)
    waiting = [file for file, _, _, expected in table if not has_its_readers(run, file, expected)]
    run.notes["files"], run.notes["rotated"] = len(table), len(waiting)
    if not waiting:
        return f"already done: each of the {len(table)} files has the readers the table gives it"
    status = reencrypt_all.main([str(run.pub / "table.tsv"), "--root", str(run.root)])
    sys.stdout.flush()
    if status != 0:
        raise Stop(
            "reencrypt-all stopped, as its lines above say. Every file it rotated is complete, and the file it "
            "stopped at and the ones after it are as they were"
        )
    return f"ran: {len(waiting)} of {len(table)} files rotated in this run"


def leftover_files(run):
    no_scratch_file(run)
    return "none"


PASTED = re.compile(rb"AGE-SECRET-KEY-(?:PQ-)?1[0-9A-Z]+[\r\n]")


def read_hidden(prompt):
    """What is typed or pasted at the terminal, which shows none of it."""
    terminal = sys.stdin.fileno()
    shown = termios.tcgetattr(terminal)
    hidden = termios.tcgetattr(terminal)
    # Line editing is off as well: with it the terminal cuts a pasted key
    # file's comment line, which is longer than a terminal line may be.
    hidden[3] &= ~(termios.ECHO | termios.ICANON)
    hidden[6][termios.VMIN], hidden[6][termios.VTIME] = 1, 0
    typed = b""
    try:
        # Echo is off, and what was typed ahead is dropped, before the prompt shows.
        termios.tcsetattr(terminal, termios.TCSAFLUSH, hidden)
        sys.stderr.write(prompt)
        sys.stderr.flush()
        while len(typed) < 65536:
            chunk = os.read(terminal, 4096)
            typed += chunk
            if not chunk or PASTED.search(typed):
                break
            # A line end with nothing after it: return was pressed and no identity was pasted.
            if typed.endswith((b"\n", b"\r")) and not select.select([terminal], [], [], 0.3)[0]:
                break
    finally:
        termios.tcsetattr(terminal, termios.TCSAFLUSH, shown)
        sys.stderr.write("\n")
        sys.stderr.flush()
    return typed.decode(errors="replace")


def clear_clipboard():
    program = shutil.which("pbcopy")
    if program is None:
        say("  no pbcopy here, so the clipboard is as it was: clear it yourself")
        return
    cleared = subprocess.run([program], stdin=subprocess.DEVNULL, capture_output=True)
    say("  the clipboard is cleared" if cleared.returncode == 0 else "  pbcopy failed: clear the clipboard yourself")


def recovery_key(table):
    """The identity pasted at the terminal, once it is one reader of every file afterwards."""
    say("  The comparison opens every file with the recovery key alone. Copy it from its vault item now.")
    for _ in range(ATTEMPTS):
        try:
            typed = read_hidden("  Paste the recovery key and press return (it is not shown): ")
        finally:
            # An interruption at the prompt comes after the key was copied.
            clear_clipboard()
        try:
            identity, public = compare_reencrypted.identity_in(typed, "what was pasted")
        except compare_reencrypted.Unfit as unfit:
            say(f"  {unfit}")
            continue
        finally:
            del typed
        strangers = [file for file, _, _, expected in table if public not in expected]
        if not strangers:
            return identity
        say(f"  that identity is no reader of {len(strangers)} of the table's {len(table)} files; it is not the recovery key")
    raise Stop(
        f"no recovery key was given in {ATTEMPTS} attempts. Every file is re-encrypted and none was opened or compared"
    )


def stored_keys_match(run, identity):
    """The stored key files whose first identity is not the one the public
    half in `DIR/public` belongs to, or that do not hold the identities planned."""
    wrong = []
    with tempfile.TemporaryDirectory(prefix=f"{ME}.") as home:
        environment = {k: v for k, v in os.environ.items() if k not in compare_reencrypted.OTHER_SOURCES}
        environment.update(HOME=home, XDG_CONFIG_HOME=home, SOPS_AGE_KEY=identity)
        for key in run.keys:
            if not key.get("stored"):
                continue
            opened = tool("sops", "decrypt", str(run.root / key["stored"]), env=environment)
            publics = tool("age-keygen", "-y", stdin=opened.stdout) if opened.returncode == 0 else None
            held = publics.stdout.decode(errors="replace").split() if publics and publics.returncode == 0 else []
            expected = [apply_public_halves.public_half(run.half(key["name"]))] + [key["old"]] * bool(key.get("keepsEarlier"))
            if held != expected:
                wrong.append(key["stored"])
    return wrong


def compare(run):
    table = table_rows(run)
    anew = {k["stored"] for k in run.keys if k.get("stored")}
    commit = git(run.root, "rev-parse", "--verify", "--quiet", "HEAD^{commit}").stdout.decode().strip()
    identity = recovery_key(table)
    try:
        outcome = compare_reencrypted.compare(run.root, table, "HEAD", identity, os.environ, written_anew=anew)
        failed = compare_reencrypted.report(table, commit, sum(1 for row in table if row[0] not in anew), *outcome)
        sys.stdout.flush()
        wrong = stored_keys_match(run, identity)
    finally:
        del identity
    matching = f"{len(anew) - len(wrong)} of {len(anew)} stored keys are the ones their public halves belong to"
    say(f"{ME}: {matching}")
    for file in wrong:
        print(f"{ME}: does not hold the key its public half belongs to: {file}", file=sys.stderr)
    differs, unopened, parent_unopened, compared, written = outcome
    run.notes["comparison"] = (
        f"parent commit {commit[:12]}; {len(table) - len(unopened)} of {len(table)} files opened with the recovery key "
        f"alone; {compared} identical to their version at the parent commit; {matching}"
    )
    if failed or wrong:
        raise Stop(
            "the comparison failed for the files named above. Every file is re-encrypted; nothing is committed, and "
            "nothing outside this machine has been changed. Do not commit this tree. Once the cause is known and "
            f"put right, the same command compares again. {run.start_over()}"
        )
    return f"ran: {run.notes['comparison']}"


STEPS = [
    ("start checks", start_checks),
    ("new keys stored alone", make_keys(stored_alone, store)),
    ("new keys stored ahead of the earlier key", make_keys(stored_ahead, store)),
    ("new keys stored for other new keys to read", make_keys(stored_for_new_keys, store)),
    ("new keys kept outside the repository", make_keys(kept_outside, keep_outside)),
    ("public halves", write_public_halves),
    ("re-encryption", reencrypt),
    ("leftover files", leftover_files),
    ("comparison", compare),
]


def isolated(run, identity):
    """The environment of a sops process that holds `identity` and no other identity source."""
    environment = {k: v for k, v in os.environ.items() if k not in compare_reencrypted.OTHER_SOURCES}
    environment.update(HOME=run.home, XDG_CONFIG_HOME=run.home, SOPS_AGE_KEY=identity)
    return environment


def machine_start_checks(run):
    key = run.keys[0]
    name = key["name"]
    if not (run.root / ".sops.yaml").is_file():
        raise Stop(f"{run.root} has no .sops.yaml; run from the repository's root or name it with --root")
    found = git(run.root, "rev-parse", "--verify", "--quiet", f"{run.expect}^{{commit}}")
    head = git(run.root, "rev-parse", "--verify", "--quiet", "HEAD^{commit}")
    if found.returncode != 0 or head.returncode != 0:
        raise Stop(f"git in {run.root} knows no commit {run.expect}, or no commit is under the working copy")
    commit, head = found.stdout.decode().strip(), head.stdout.decode().strip()
    if git(run.root, "merge-base", "--is-ancestor", commit, head).returncode != 0:
        raise Stop(
            f"{commit[:12]}, which this run was told to expect, is neither the commit under the working copy "
            f"({head[:12]}) nor one of its ancestors. Name the prepared change's commit as it is now: "
            "jj log --ignore-working-copy --no-graph -r <change> -T commit_id"
        )
    run.base = run.notes["parent"] = commit
    parent = Parent(run.root, commit)
    try:
        current = json.loads(parent.text(key["keyJson"]))[0]["publickey"]
    except (apply_public_halves.Refuse, ValueError, LookupError, TypeError):
        raise Stop(f"{key['keyJson']} names no key at {commit[:12]}") from None
    if not current.startswith(POST_QUANTUM):
        raise Stop(f"{name}'s key at {commit[:12]} is not post-quantum; this command replaces a post-quantum key")
    key["old"] = current
    problem = plan_problems(run)
    if problem:
        raise Stop(f"the plan cannot be followed: {problem}")

    held = IDENTITY.findall(run.held)
    run.held = ""
    shown = tool("age-keygen", "-y", stdin="".join(f"{i}\n" for i in held).encode()) if held else None
    halves = shown.stdout.decode(errors="replace").split() if shown and shown.returncode == 0 else []
    if len(halves) != len(held) or current not in halves:
        raise Stop(
            f"standard input holds no identity of {name}'s current key. Pipe in its installed key file: "
            f"{shlex.join(as_root(run.remote, 'cat', run.installed))} | …"
        )
    run.earlier = held[halves.index(current)] + "\n"
    del held

    public_directory(run)
    no_scratch_file(run)
    named = git(run.root, "grep", "-l", "-F", "-e", current, commit, "--", "secrets", "sops", "vars")
    files = sorted({line.split(":", 1)[1] for line in named.stdout.decode(errors="replace").splitlines()})
    ours = sorted({".sops.yaml", key["registry"], key["keyJson"], key["stored"], *files})
    if git(run.root, "diff", "--quiet", commit, head, "--", *ours).returncode != 0:
        raise Stop(
            f"the commit under the working copy, {head[:12]}, differs from {commit[:12]} in a file this run writes. "
            "The change with the replaced key would then lack those differences. Add every change to those files to the "
            "prepared change, or rebase the working copy's parent onto it"
        )
    try:
        for file, what, form in apply_public_halves.places(key):
            parent.replace(file, what, form, current, f"unmade-{name}")
        readers = apply_public_halves.readers_in(parent.text(key["stored"]))
    except apply_public_halves.Refuse as refusal:
        raise Stop(f"{commit[:12]} is not the prepared change: {refusal}") from None
    if len(readers) == len(set(readers)) and set(readers) == run.planned(key):
        raise Stop(
            f"at {commit[:12]} {key['stored']} already has the readers this command gives a new key, so that commit "
            f"holds a key stored by this command. Name a commit that holds {name}'s current key"
        )
    sops_encrypts_to_the_planned_readers(run)
    reencrypt_all.ENVIRONMENT = isolated(run, run.earlier)
    run.notes["named"] = len(files)
    return (
        f"the commit under the working copy is {head[:12]}, on {commit[:12]}, where {len(files)} files name "
        f"{name}'s current key; nothing was changed"
    )


def stored_contents(run, key):
    """What the stored file holds, from this run's memory or opened with the
    caller's own identity, once it holds the new identity and the current one."""
    name, stored = key["name"], key["stored"]
    plain = run.made.get(name)
    if plain is None:
        opened = tool("sops", "decrypt", str(run.root / stored))
        if opened.returncode != 0:
            raise Stop(
                f"an earlier run stored the new key of {name}, which this run does not have in memory, and no available identity "
                f"can decrypt {stored}: {said(opened)}. Run the same command under with-root-key, which asks for one touch: "
                f"{run.resume.replace(' | ', ' | with-root-key ', 1)}"
            )
        plain = opened.stdout
    shown = tool("age-keygen", "-y", stdin=plain)
    halves = shown.stdout.decode(errors="replace").split() if shown.returncode == 0 else []
    if halves != [apply_public_halves.public_half(run.half(name)), key["old"]]:
        raise Stop(f"{stored} must contain exactly the new identity of {name} followed by its current one")
    return IDENTITY.findall(plain.decode(errors="replace"))[0], plain


def machine_compare(run):
    key = run.keys[0]
    identity, run.plain = stored_contents(run, key)
    rows = [row for row in table_rows(run) if row[1] or row[2]]
    try:
        outcome = compare_reencrypted.compare(run.root, rows, run.base, identity, isolated(run, run.earlier), written_anew=set())
    finally:
        del identity
    failed = compare_reencrypted.report(rows, run.base, len(rows), *outcome)
    sys.stdout.flush()
    differs, unopened, parent_unopened, compared, _ = outcome
    run.notes["comparison"] = (
        f"{len(rows) - len(unopened)} of {len(rows)} rotated files opened with the new key alone, {compared} identical to "
        f"their version at {run.base[:12]} opened with the current key; {key['stored']} holds the new identity and the "
        "current one"
    )
    if failed:
        raise Stop(
            "the comparison failed for the files named above, and the installed key file is as it was. Do not commit "
            f"this tree. {run.start_over()}"
        )
    return f"ran: {run.notes['comparison']}"


def install(run):
    """The stored file's contents become the installed key file, through sudo
    here or through ssh on the machine named by --install-over-ssh."""
    key = run.keys[0]
    want = [apply_public_halves.public_half(run.half(key["name"])), key["old"]]
    where = f"{run.remote}:{run.installed}" if run.remote else run.installed
    script = 'umask 077 && mkdir -p "${1%/*}" && cat > "$1.new" && chmod 400 "$1.new" && mv -f "$1.new" "$1"'

    def installed():
        read = tool(*as_root(run.remote, "cat", run.installed))
        if read.returncode != 0:
            return None, said(read)
        shown = tool("age-keygen", "-y", stdin=read.stdout)
        del read
        return (shown.stdout.decode(errors="replace").split() if shown.returncode == 0 else None), said(shown)

    found, why = installed()
    if found == want:
        return f"already done: {where} holds the new identity and the current one"
    if found is None or key["old"] not in found:
        raise Stop(
            f"{where} could not be read, or does not hold {key['name']}'s current key, so it is not the key file of the "
            f"machine whose key was piped in{': ' + why if why else ''}. Nothing was written there. The repository holds "
            "the new key; name that machine's key file and run the same command again"
        )
    written = tool(*as_root(run.remote, "/bin/sh", "-c", script, "sh", run.installed), stdin=run.plain)
    if written.returncode != 0 or installed()[0] != want:
        raise Stop(
            f"{where} could not be written, or does not hold the new identity and the current one afterwards: "
            f"{said(written)}. The repository holds the new key; run the same command again"
        )
    return f"ran: {where} holds the new identity and the current one, readable by root alone"


MACHINE_STEPS = [
    ("start checks", machine_start_checks),
    ("new key stored ahead of the earlier key", make_keys(stored_ahead, store)),
    ("public halves", write_public_halves),
    ("re-encryption", reencrypt),
    ("leftover files", leftover_files),
    ("comparison", machine_compare),
    ("installed key", install),
]


def machine_summary(run):
    key = run.keys[0]
    say(f"{ME}: every step is done and the comparison passed.")
    say(f"  key: {run.notes.get('made', 0)} made in this run; files: {run.notes['rotated']} rotated in this run")
    say(f"  comparison: {run.notes['comparison']}")
    where = f"{run.remote}:{run.installed}" if run.remote else run.installed
    say(f"  {where} holds the new key first and the current one after it, as {key['stored']} does.")
    say("What follows, with no key: an agent session checks the tree and puts these paths into the prepared change:")
    say(f"  {key['registry']} {key['keyJson']} {key['stored']} and the {run.notes['named']} files that named the current key")
    if run.remote:
        say(
            f"Once that change is on main, deploy {key['name']} from it. Until then its running system decrypts with the "
            "current key, which the installed file holds second."
        )
    else:
        say(
            f"Once that change is on main, activate {key['name']} from it: just activate --main. Until then an activation "
            "from a tree that names the current key stops at the machine-key check."
        )


def summary(run):
    notes = run.notes
    say(f"{ME}: every step is done and the comparison passed.")
    say(
        f"  keys: {notes.get('made', 0)} made in this run, {notes.get('published', 0)} stored by an earlier run and "
        f"given their final name in this one, {notes.get('done', 0)} already done"
    )
    say(f"  files: {notes['files']} in the table, {notes['rotated']} rotated in this run")
    say(f"  comparison: {notes['comparison']}")
    outside = kept_outside(run)
    if outside:
        say("What you do next, yourself; nothing outside this machine has been changed yet:")
        for key in outside:
            for line in key["outside"]:
                say("  " + line.replace("{file}", shlex.quote(str(run.private / key["name"]))))
        say(
            f"  {run.private} still holds the private halves of {', '.join(k['name'] for k in outside)}, the only "
            "copies until you have stored them. They stay there, and every later run of this command says so, until "
            "you run, then and only then:"
        )
        say(f"    rm -rf {shlex.quote(str(run.private))}")
        say(
            "  Do these acts and that `rm -rf` straight away, before any copy of your home that you make by hand"
            + (": Time Machine leaves that directory out, and a copy to an external disk does not." if sys.platform == "darwin" else ".")
        )
    after = run.plan.get("afterwards") or []
    if after:
        say("What follows, with no key:")
        for line in after:
            say("  " + line)


def default_directory():
    """Under the account's home as the password database names it, since
    `with-operator-key` points HOME at a directory of its own."""
    return Path(pwd.getpwuid(os.getuid()).pw_dir) / ".local/state/vanixiets-reencryption"


def excluded_from_backup(folder):
    """Whether Time Machine leaves `folder` out, by its own mark or a parent's."""
    try:
        asked = tool(shutil.which("tmutil") or "/usr/bin/tmutil", "isexcluded", str(folder))
    except OSError:
        return False
    return asked.returncode == 0 and asked.stdout.decode(errors="replace").startswith("[Excluded]")


def make_directory(state):
    """DIR with `public` and `private`, each this account's alone, and on a
    Mac DIR marked as left out of Time Machine. Nothing in them is touched."""
    for folder in (state, state / "public", state / "private"):
        try:
            os.makedirs(folder, mode=0o700, exist_ok=True)
            found = os.lstat(folder)
        except OSError as error:
            print(f"{ME}: {folder} cannot be made: {error}", file=sys.stderr)
            return 1
        if not stat.S_ISDIR(found.st_mode) or found.st_uid != os.getuid():
            print(f"{ME}: {folder} is not a directory of this account. Move it away", file=sys.stderr)
            return 1
        os.chmod(folder, 0o700)
        say(f"{folder}: a directory only this account can enter")
    if sys.platform == "darwin":
        try:
            marked = tool(shutil.which("tmutil") or "/usr/bin/tmutil", "addexclusion", str(state))
        except OSError as error:
            print(f"{ME}: tmutil cannot be run: {error}", file=sys.stderr)
            return 1
        if marked.returncode != 0 or not all(excluded_from_backup(f) for f in (state, state / "private")):
            print(f"{ME}: {state} could not be marked as left out of Time Machine: {said(marked)}", file=sys.stderr)
            return 1
        say(f"{state}: marked as left out of Time Machine, with everything in it")
    else:
        say("not macOS: there is no Time Machine to leave it out of")
    say(f"The public halves of the keys made before the re-encryption go into {state / 'public'}")
    return 0


def main(argv):
    args = list(argv)
    invoked = os.environ.get(INVOKED_AS) or ME
    if MAKE in args:
        args.remove(MAKE)
        if len(args) > 1 or any(a.startswith("-") for a in args):
            print(USAGE, file=sys.stderr)
            return 2
        return make_directory(Path(args[0]) if args else default_directory())
    options = {
        "--root": None, "--plan": None, "--expect": None, "--machine-key": None, "--installed": None, "--install-over-ssh": None,
    }  # fmt: skip
    for flag in options:
        if flag in args:
            at = args.index(flag)
            if at + 1 >= len(args):
                args = ["-"]
                break
            options[flag] = args[at + 1]
            del args[at : at + 2]
    expect, machine, remote = options["--expect"] or "", options["--machine-key"], options["--install-over-ssh"]
    if (
        len(args) > 1
        or any(a.startswith("-") for a in args)
        or not re.fullmatch(r"[0-9a-f]{12,40}", expect)
        or (options["--installed"] and not machine)
        or (remote is not None and not (machine and REMOTE.fullmatch(remote)))
    ):
        print(USAGE, file=sys.stderr)
        return 2
    installed = options["--installed"] or INSTALLED
    reading = shlex.join(as_root(remote, "cat", installed))
    held = ""
    if machine:
        # Read before anything is printed, while sudo may be asking for its password at the terminal.
        if os.isatty(0):
            print(f"{ME}: pipe in the machine's installed key file: {reading} | {ME} …", file=sys.stderr)
            return 2
        held = sys.stdin.buffer.read(1 << 20).decode(errors="replace")
    root = Path(options["--root"] or Path.cwd())
    state = Path(args[0]) if args else default_directory()
    plan_file = Path(options["--plan"] or Path(__file__).with_name("plan.json"))
    try:
        plan = json.loads(plan_file.read_text())
    except (OSError, ValueError) as error:
        print(f"{ME}: the plan {plan_file} cannot be read: {error}", file=sys.stderr)
        return 2
    again = [invoked, "--expect", expect, *args]
    for flag in ("--root", "--plan"):
        if options[flag]:
            again += [flag, options[flag]]
    if machine:
        entry = next((k for k in plan["keys"] if k["name"] == machine), None)
        if not (entry and entry.get("stored") and entry.get("keepsEarlier") and entry.get("keyJson")):
            print(f"{ME}: the plan {plan_file} names no running machine {machine} with a stored key", file=sys.stderr)
            return 2
        plan = {"keys": [{**entry, "old": None}], "retired": [], "gains": []}
        again[1:1] = (
            ["--machine-key", machine]
            + ["--installed", installed] * bool(options["--installed"])
            + ["--install-over-ssh", remote] * bool(remote)
        )
        resume = f"{reading} | {shlex.join(again)}"
    else:
        resume = shlex.join(["with-operator-key", *again])
    run = Run(root, state, plan, resume, expect, shlex.join([invoked, MAKE, *args]))
    steps = MACHINE_STEPS if machine else STEPS
    if machine:
        run.machine, run.installed, run.remote, run.held = machine, installed, remote, held
        run.home = tempfile.mkdtemp(prefix=f"{ME}.")
    del held
    try:
        for number, (name, step) in enumerate(steps, 1):
            say(f"{ME}: step {number} of {len(steps)}: {name}")
            try:
                result = step(run)
            except Stop as stop:
                print(f"{ME}: stopped at step {number}, {name}: {stop}", file=sys.stderr)
            except KeyboardInterrupt:
                print(f"\n{ME}: interrupted at step {number}, {name}", file=sys.stderr)
            except Exception:  # noqa: BLE001
                traceback.print_exc()
                print(f"{ME}: stopped at step {number}, {name}, on the error above", file=sys.stderr)
            else:
                say(f"ok {name}: {result}")
                continue
            if number == 1:
                print(f"{ME}: nothing was changed. Once that is put right, the same command starts: {run.resume}", file=sys.stderr)
            else:
                print(
                    f"{ME}: the steps before it are complete, and the next run skips what is done. "
                    f"The same command resumes: {run.resume}",
                    file=sys.stderr,
                )
            return 1
        (machine_summary if machine else summary)(run)
        return 0
    finally:
        if machine:
            shutil.rmtree(run.home, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
