"""Replace readers of sops files and renew each file's data key, one file at a time.

Usage: reencrypt-all <table.tsv> [--root DIR]

The table has one line per encrypted file, four tab-separated columns: the
file's path below the root, the readers to remove, the readers to add and the
readers the file is to have afterwards. Each of the three reader columns is a
comma-separated list of age recipients. `apply-public-halves` writes the table.
Lines starting with `#` are comments.

Each file is handled by one `sops rotate -i --rm-age ... --add-age ...`, which
changes the readers and renews the data key in one step, so a file never has
its new readers on its old data key. The call runs on a copy beside the file
(`.<stem>.reencrypting<suffix>`); the copy is flushed to disk and replaces the
file only after it is verified, so a file is either done or untouched. A kill
or a power loss can leave such a copy behind, which the next snapshot of the
working copy would take for a new file. A run therefore refuses to start while
such a copy lies beside a file of the table, and names it.

For each file:

- a file whose readers already equal the fourth column is done and is skipped,
  which is what makes a run that stopped safe to start again;
- a reader to remove that the file does not name stops the run: sops would
  exit 0 and remove nothing, and the table and the file disagree;
- a reader to add that the file already names is left out of the call: sops
  would add a second stanza for it;
- the readers the call would leave must equal the fourth column before the
  call, and the readers read back from the copy must equal it after, each
  named once;
- every whole `ENC[...]` string of the copy must differ from the file's, which
  shows the data key was renewed. Whole strings are compared, never their
  `data` part alone: a one-character value's `data` part is unchanged about
  once in 256 renewals;
- every value of the copy must keep its iv, its type and its length. sops
  gives a value it re-encrypts its earlier iv only when the value at that
  place is the one it decrypted, and a fresh random iv otherwise. An iv that
  is kept therefore shows the value unchanged without decrypting the copy;
- when the identity in reach still decrypts the copy, its decrypted contents
  must equal the file's byte for byte. An identity that is itself removed
  cannot decrypt the copy, so for such a file the kept ivs are the evidence,
  and the last line of the run says for how many files that was so.

The run stops at the first file that fails any of these and names it. It needs
an identity that decrypts every file it rotates, which sops takes from its
usual sources (`SOPS_AGE_KEY_FILE`); it reads no key itself and prints no
decrypted content. When that identity is one the files lose, this program
never sees a rotated file opened; `compare-reencrypted` does that with a
reader that stays. Exit 0 when every file is done, 1 on a stop or on a
leftover copy, 2 on a table it cannot read.
"""

import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

import yaml

ME = "reencrypt-all"
ENC = re.compile(r"ENC\[AES256_GCM,data:([^,\]]*),iv:([^,\]]*),tag:([^,\]]*),type:([^,\]]*)\]")
# sops' exit status when no identity in reach opens the data key.
NO_KEY = 128


class Stop(Exception):
    """The run cannot go on; the message names the file and the reason."""


def document(text):
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        return yaml.safe_load(text)


def readers(path):
    """The age recipients a sops file's metadata names, in file order."""
    parsed = document(path.read_text())
    meta = parsed.get("sops") if isinstance(parsed, dict) else None
    stanzas = (meta or {}).get("age") or []
    return [s["recipient"] for s in stanzas if "recipient" in s]


def ciphertext_problems(before, after):
    """Why `after`, a sops file's text, is not `before` with every value
    re-encrypted under another data key; empty when it is."""
    old, new = list(ENC.finditer(before)), list(ENC.finditer(after))
    if not new:
        return ["it holds no ciphertext"]
    if len(old) != len(new):
        return [f"it holds {len(new)} ciphertexts where the file holds {len(old)}"]
    mac = (document(after).get("sops") or {}).get("mac")
    same = moved = 0
    for b, a in zip(old, new):
        if b.group(0) == a.group(0):
            same += 1
        elif a.group(0) != mac and (a.group(2), a.group(4), len(a.group(1))) != (b.group(2), b.group(4), len(b.group(1))):
            moved += 1
    return [f"{same} ciphertexts are unchanged; the data key was not renewed"] * bool(same) + [
        f"{moved} values do not keep their iv, type and length, so they are not the values the file held"
    ] * bool(moved)


def rows(table):
    out = []
    for number, line in enumerate(table.read_text().splitlines(), 1):
        if not line.strip() or line.startswith("#"):
            continue
        cells = line.split("\t")
        if len(cells) != 4:
            raise ValueError(f"{table}:{number}: expected 4 tab-separated columns, found {len(cells)}")
        file, remove, add, expected = (c.strip() for c in cells)
        parts = Path(file).parts
        if not file or Path(file).is_absolute() or ".." in parts:
            raise ValueError(f"{table}:{number}: {file!r} is not a path below the root")
        as_set = lambda cell: {r for r in cell.split(",") if r}  # noqa: E731
        remove, add, expected = as_set(remove), as_set(add), as_set(expected)
        if not expected:
            raise ValueError(f"{table}:{number}: {file} would be left with no reader")
        if remove & expected or add - expected:
            raise ValueError(f"{table}:{number}: {file}: the final readers include a removed reader or lack an added one")
        out.append((file, remove, add, expected))
    seen = set()
    for file, *_ in out:
        if file in seen:
            raise ValueError(f"{table}: {file} is listed twice")
        seen.add(file)
    return out


# The environment of each sops process; None is this program's own. A caller
# that holds the identity itself sets it, so the identity is in no other process.
ENVIRONMENT = None


def sops(*args):
    return subprocess.run(["sops", *args], env=ENVIRONMENT, capture_output=True)


def said(result):
    return result.stderr.decode(errors="replace").strip()


def short(recipients):
    return ", ".join(sorted(r[:20] + "…" if len(r) > 21 else r for r in recipients))


SCRATCH = ".reencrypting"


def scratch_copy(path):
    """A sibling path with the file's suffix, by which sops chooses its format."""
    return path.with_name(f".{path.stem}{SCRATCH}{path.suffix}")


def leftovers(root, table):
    """Scratch copies an interrupted run left beside the table's files."""
    folders = {(root / file).parent for file, *_ in table}
    return sorted(p.relative_to(root).as_posix() for folder in folders if folder.is_dir() for p in folder.glob(f".*{SCRATCH}*"))


def replace_durably(copy, path):
    """The copy's bytes reach the disk before it takes the file's name, so a
    power loss leaves the file as it was or as the copy, never truncated."""
    with open(copy, "rb") as handle:
        os.fsync(handle.fileno())
    os.replace(copy, path)
    folder = os.open(path.parent, os.O_RDONLY)
    try:
        os.fsync(folder)
    finally:
        os.close(folder)


def reencrypt(root, file, remove, add, expected):
    """Returns "done" for a file that already has its readers, "compared" for
    one rotated and decrypted again, "kept" for one rotated that the identity
    in reach no longer decrypts."""
    path = root / file
    if not path.is_file():
        raise Stop(f"{file}: no such file")
    current = readers(path)
    if len(current) != len(set(current)):
        raise Stop(f"{file}: names a reader more than once")
    current = set(current)
    if current == expected:
        return "done"
    absent = remove - current
    if absent:
        raise Stop(
            f"{file}: the table removes {short(absent)}, which the file does not name; the table and the file disagree"
        )
    adding = add - current
    if (current - remove) | add != expected:
        raise Stop(
            f"{file}: applying the table's removals and additions would not give the final readers that the table lists; "
            f"the file currently has {short(current)}"
        )

    before = path.read_bytes()
    plain = sops("decrypt", str(path))
    if plain.returncode != 0:
        raise Stop(f"{file}: sops could not decrypt it: {said(plain)}")

    copy = scratch_copy(path)
    copy.write_bytes(before)
    try:
        shutil.copymode(path, copy)
        command = ["rotate", "-i"]
        if remove:
            command += ["--rm-age", ",".join(sorted(remove))]
        if adding:
            command += ["--add-age", ",".join(sorted(adding))]
        rotated = sops(*command, str(copy))
        if rotated.returncode != 0:
            raise Stop(f"{file}: sops rotate failed: {said(rotated)}")
        after = readers(copy)
        if len(after) != len(set(after)) or set(after) != expected:
            raise Stop(f"{file}: after sops rotate the readers are {short(after)}, not the ones the table expects")
        problems = ciphertext_problems(before.decode(), copy.read_text())
        if problems:
            raise Stop(f"{file}: after sops rotate {'; '.join(problems)}")
        replain = sops("decrypt", str(copy))
        if replain.returncode == NO_KEY:
            outcome = "kept"
        elif replain.returncode != 0:
            raise Stop(f"{file}: sops could not decrypt the rotated copy: {said(replain)}")
        elif replain.stdout != plain.stdout:
            raise Stop(f"{file}: the decrypted contents differ after sops rotate")
        else:
            outcome = "compared"
        replace_durably(copy, path)
    finally:
        copy.unlink(missing_ok=True)
    return outcome


def main(argv):
    args = list(argv)
    root = Path.cwd()
    if "--root" in args:
        at = args.index("--root")
        if at + 1 >= len(args):
            print(f"usage: {ME} <table.tsv> [--root DIR]", file=sys.stderr)
            return 2
        root = Path(args[at + 1])
        del args[at : at + 2]
    if len(args) != 1 or args[0].startswith("-"):
        print(f"usage: {ME} <table.tsv> [--root DIR]", file=sys.stderr)
        return 2
    try:
        table = rows(Path(args[0]))
    except (OSError, ValueError) as error:
        print(f"{ME}: {error}", file=sys.stderr)
        return 2
    left = leftovers(root, table)
    if left:
        print(
            f"{ME}: an interrupted run left {', '.join(left)}. Each is a scratch copy; the file beside it is as it "
            "was. Remove them and run again.",
            file=sys.stderr,
        )
        return 1

    counts = {"done": 0, "compared": 0, "kept": 0}
    for number, (file, remove, add, expected) in enumerate(table, 1):
        try:
            outcome = reencrypt(root, file, remove, add, expected)
        except Stop as stop:
            print(f"{ME}: {stop}", file=sys.stderr)
            print(
                f"{ME}: stopped at file {number} of {len(table)}; the {counts['compared'] + counts['kept']} rotated in "
                f"this run and the {counts['done']} rotated earlier are complete, this file and the ones after it are "
                "unchanged. Fix the cause and run it again.",
                file=sys.stderr,
            )
            return 1
        counts[outcome] += 1
        if outcome != "done":
            print(f"rotated {file}: -{len(remove)} +{len(add)} readers")
    print(
        f"{ME}: {len(table)} files: {counts['compared'] + counts['kept']} rotated, "
        f"{counts['done']} already had their readers. Of the rotated files, {counts['compared']} were decrypted again "
        f"and compared byte for byte; {counts['kept']} can no longer be decrypted with the available identity; their "
        "contents were verified as unchanged by comparing each value's IV."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
