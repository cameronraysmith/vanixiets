"""Remove one top-level leaf from each of several sops files.

Usage: with-operator-key unset-leaf <leaf> <file>...

For each file in the order given, `sops unset <file> '["<leaf>"]'` runs on a
copy beside the file (`.<stem>.unsetting<suffix>`), which replaces the file
only when it has the same readers, the same leaves but that one, and every
other value's ciphertext unchanged. A file that does not have the leaf is
left as it is, so the same command resumes after a stop. The run stops at
the first file that fails and names it; the files before it are done and the
ones after it untouched.

It needs an identity that opens every file, which sops takes from its usual
sources; it reads no key itself and prints no value. The last lines say for
each file whether it still has the leaf: `<file>: false` for every file is
the result wanted. Exit 0 when no file has the leaf, 1 on a stop or on a
leftover copy of an interrupted run, 2 on usage.
"""

import json
import os
import subprocess
import sys
from pathlib import Path

import yaml

import reencrypt_all

ME = "unset-leaf"
SCRATCH = ".unsetting"


class Stop(Exception):
    pass


def leaves(path):
    document = yaml.safe_load(path.read_text())
    if not isinstance(document, dict) or "sops" not in document:
        raise Stop(f"{path}: not a sops file with top-level entries")
    return [key for key in document if key != "sops"]


def values(path):
    """Every value's ciphertext by leaf, as the file's text holds it."""
    document = yaml.safe_load(path.read_text())
    return {key: json.dumps(value, sort_keys=True) for key, value in document.items() if key != "sops"}


def unset(path, leaf):
    """Returns whether the file had the leaf."""
    if not path.is_file():
        raise Stop(f"{path}: no such file")
    before = leaves(path)
    if leaf not in before:
        return False
    copy = path.with_name(f".{path.stem}{SCRATCH}{path.suffix}")
    if copy.exists():
        raise Stop(f"an interrupted run left {copy}. It is a scratch copy; the file beside it is whole. Remove it and run again")
    copy.write_bytes(path.read_bytes())
    try:
        done = subprocess.run(["sops", "unset", str(copy), json.dumps([leaf])], capture_output=True)
        if done.returncode != 0:
            raise Stop(f"{path}: sops unset failed: {done.stderr.decode(errors='replace').strip()}")
        if leaves(copy) != [key for key in before if key != leaf]:
            raise Stop(f"{path}: after sops unset the top-level entries are not the original ones without {leaf}")
        if reencrypt_all.readers(copy) != reencrypt_all.readers(path):
            raise Stop(f"{path}: after sops unset the readers differ")
        kept, earlier = values(copy), values(path)
        if any(kept[key] != earlier[key] for key in kept):
            raise Stop(f"{path}: after sops unset another value's ciphertext differs")
        reencrypt_all.replace_durably(copy, path)
    finally:
        copy.unlink(missing_ok=True)
    return True


def main(argv):
    if len(argv) < 2 or any(a.startswith("-") for a in argv):
        print(f"usage: {ME} <leaf> <file>...", file=sys.stderr)
        return 2
    leaf, files = argv[0], [Path(a) for a in argv[1:]]
    status = 0
    for number, path in enumerate(files, 1):
        try:
            had = unset(path, leaf)
        except Stop as stop:
            print(f"{ME}: {stop}", file=sys.stderr)
            print(
                f"{ME}: stopped at file {number} of {len(files)}; the files before it are done, this one and the ones "
                "after it are as they were. The same command resumes.",
                file=sys.stderr,
            )
            status = 1
            break
        print(f"{path}: {'removed ' + leaf if had else 'already without ' + leaf}", flush=True)
    for path in files:
        try:
            print(f"{path}: {str(leaf in leaves(path)).lower()}")
        except (OSError, Stop, yaml.YAMLError):
            print(f"{path}: unreadable")
            status = 1
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
