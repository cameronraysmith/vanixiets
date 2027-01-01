"""Open every re-encrypted file with a reader that stays and compare it with what it held before.

Usage: REENCRYPTION_RECOVERY_KEY=<identity> compare-reencrypted <table.tsv> [--root DIR] [--parent REV]

`reencrypt-all`, run with an identity the files lose, never sees a rotated
file opened. This program is the gate before the result is committed. It shows
that a reader that stays opens each file's new data key and that sops accepts
each file's integrity code. It also shows that each rotated file decrypts to
the bytes its version at the parent commit decrypts to, values, keys, comments
and unencrypted values alike.

The table is the one `apply-public-halves` wrote. For every line the file is
decrypted with the staying identity alone. For a line that removes or adds a
reader, the file's version at the parent commit (`git show REV:<file>`, REV
`HEAD` unless `--parent` names another) is decrypted too, and the two results
are compared byte for byte. The parent's version is decrypted with the
identity sops finds in its usual sources, which is the leaving one under
`with-operator-key`. A line that changes no reader names a file written anew,
which is opened and not compared.

The two identities:

- the staying one is the text of the environment variable
  `REENCRYPTION_RECOVERY_KEY`, set for this one command. The program takes
  it out of its own environment at once, hands it only to the sops process
  that decrypts a current file, as `SOPS_AGE_KEY`, and to `age-keygen -y` on
  standard input, and never writes it to a file. Its public half must be a
  reader of every file in the table's last column, or nothing is decrypted;
- the leaving one is never read by this program: the sops process that
  decrypts a parent version inherits `SOPS_AGE_KEY_FILE` as it is.

Neither sops process sees the other's identity or a key file of the caller's
home. Decrypted bytes are held in memory, compared and dropped; the output
is the parent commit, counts, and the names of the files that failed. Exit 0
when every file opened and every rotated file is identical, and 1 when any
file differs or could not be opened. Exit 2 on usage, a table it cannot read,
a missing or unfit identity, or a parent commit git does not know.
"""

import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

import reencrypt_all

ME = "compare-reencrypted"
VARIABLE = "REENCRYPTION_RECOVERY_KEY"
IDENTITY = re.compile(r"AGE-SECRET-KEY-(?:PQ-)?1[0-9A-Z]+")
# Every source sops takes an age identity from besides the one it is given.
OTHER_SOURCES = ("SOPS_AGE_KEY", "SOPS_AGE_KEY_FILE", "SOPS_AGE_KEY_CMD", "SOPS_AGE_SSH_PRIVATE_KEY_FILE", "SOPS_AGE_SSH_PRIVATE_KEY_CMD")
USAGE = f"usage: {VARIABLE}=<identity> {ME} <table.tsv> [--root DIR] [--parent REV]"


class Unfit(Exception):
    """The comparison cannot start; exit status 2."""


def identity_in(text, where):
    """The one age identity in `text` and its public half; a refusal names the text as `where`."""
    found = IDENTITY.findall(text)
    if len(found) != 1:
        raise Unfit(f"{where} holds {len(found)} age identities, not exactly one")
    public = subprocess.run(["age-keygen", "-y"], input=found[0] + "\n", capture_output=True, text=True)
    if public.returncode != 0 or not public.stdout.strip():
        raise Unfit(f"age-keygen does not accept the identity in {where}")
    return found[0], public.stdout.strip()


def staying_identity(environment):
    """The identity in the variable, removed from `environment`, and its public half."""
    try:
        return identity_in(environment.pop(VARIABLE, ""), VARIABLE)
    except Unfit as unfit:
        raise Unfit(f"{unfit}. {USAGE}") from None


def compare(root, table, parent, identity, environment, written_anew=None):
    """(differing, unopened, parent unopened, compared, written anew) by file name.
    `written_anew` names the files that are opened and not compared; without
    it they are the lines that change no reader."""
    differs, unopened, parent_unopened, compared, anew = [], [], [], 0, 0
    with tempfile.TemporaryDirectory(prefix="compare-reencrypted.") as scratch:
        scratch = Path(scratch)
        home = scratch / "home"
        home.mkdir(mode=0o700)
        shared = {k: v for k, v in environment.items() if k not in OTHER_SOURCES}
        shared.update(HOME=str(home), XDG_CONFIG_HOME=str(home))
        staying = {**shared, "SOPS_AGE_KEY": identity}
        leaving = {**shared, **{k: environment[k] for k in OTHER_SOURCES if k in environment}}
        for number, (file, remove, add, _) in enumerate(table):
            now = subprocess.run(["sops", "decrypt", str(root / file)], env=staying, capture_output=True)
            if now.returncode != 0:
                unopened.append(file)
                continue
            if (not remove and not add) if written_anew is None else file in written_anew:
                anew += 1
                continue
            before = subprocess.run(["git", "-C", str(root), "show", f"{parent}:./{file}"], capture_output=True)
            # The parent's version keeps the file's name, by which sops chooses its format.
            earlier = scratch / str(number) / Path(file).name
            earlier.parent.mkdir()
            earlier.write_bytes(before.stdout)
            then = subprocess.run(["sops", "decrypt", str(earlier)], env=leaving, capture_output=True)
            if before.returncode != 0 or then.returncode != 0:
                parent_unopened.append(file)
            elif now.stdout != then.stdout:
                differs.append(file)
            else:
                compared += 1
    return differs, unopened, parent_unopened, compared, anew


def main(argv, environment):
    args = list(argv)
    options = {"--root": None, "--parent": "HEAD"}
    for flag in options:
        if flag in args:
            at = args.index(flag)
            if at + 1 >= len(args):
                args = ["-"]
                break
            options[flag] = args[at + 1]
            del args[at : at + 2]
    if len(args) != 1 or args[0].startswith("-"):
        environment.pop(VARIABLE, None)
        print(USAGE, file=sys.stderr)
        return 2
    root = Path(options["--root"] or Path.cwd())
    try:
        identity, public = staying_identity(environment)
        try:
            table = reencrypt_all.rows(Path(args[0]))
        except (OSError, ValueError) as error:
            raise Unfit(str(error)) from None
        strangers = [file for file, _, _, expected in table if public not in expected]
        if strangers:
            raise Unfit(
                f"the identity in {VARIABLE} is not a reader of {len(strangers)} of the table's {len(table)} files "
                f"after the re-encryption, for example {strangers[0]}; use the identity of a reader that every file keeps"
            )
        commit = subprocess.run(
            ["git", "-C", str(root), "rev-parse", "--verify", "--quiet", f"{options['--parent']}^{{commit}}"],
            capture_output=True,
            text=True,
        )
        if commit.returncode != 0:
            raise Unfit(f"git knows no commit {options['--parent']} in {root}")
    except Unfit as unfit:
        print(f"{ME}: {unfit}", file=sys.stderr)
        return 2

    outcome = compare(root, table, options["--parent"], identity, environment)
    rotated = sum(1 for _, remove, add, _ in table if remove or add)
    return report(table, commit.stdout.strip(), rotated, *outcome)


def report(table, commit, rotated, differs, unopened, parent_unopened, compared, anew):
    """Prints the counts and the names of the files that failed; the exit status."""
    print(f"{ME}: parent commit {commit}")
    print(
        f"{ME}: {len(table)} files, each decrypted with only the identity of the retained reader: "
        f"{len(table) - len(unopened)} decrypted, {len(unopened)} failed"
    )
    print(
        f"{ME}: {rotated} rotated files compared with their contents at the parent commit: {compared} identical, "
        f"{len(differs)} differ, {len(parent_unopened)} whose parent version could not be decrypted with the previous identity; "
        f"{anew} newly written files were decrypted but not compared"
    )
    for label, files in (("differs", differs), ("could not decrypt", unopened), ("could not decrypt the parent version", parent_unopened)):
        for file in files:
            print(f"{ME}: {label}: {file}", file=sys.stderr)
    return 1 if differs or unopened or parent_unopened else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:], os.environ))
