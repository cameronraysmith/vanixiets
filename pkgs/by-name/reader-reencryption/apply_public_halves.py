"""Write newly generated public halves into the tree and plan the re-encryption.

Usage: apply-public-halves [PUB_DIR] [--root DIR] [--plan FILE]

PUB_DIR (default /tmp/pub) is the directory in which the key-generation
commands of the person running the procedure left one file per new key, named
after the key. Each file holds that key's public half: the line
`Public key: age1pq1...` age-keygen prints, or the recipient alone. The plan
(default: plan.json beside this program) names every key that is replaced, the
recipient the tree holds for it today, and where the tree names it.

For each key the program replaces the recipient where it stands and changes
nothing else: the value of its anchor in `.sops.yaml`, the `publickey` of its
`key.json`, and its `recipient` string in the registry file the plan names.
A reader the plan lists for a stored file is a key of the plan, an anchor of
`.sops.yaml` or a clan user with one key in `sops/users/<name>/key.json`.
It then reads the sops metadata of every encrypted file and writes, in
PUB_DIR:

- `table.tsv`, one line per encrypted file for `reencrypt-all`: the path, the
  readers the file loses, the readers it gains in their place and the readers
  it has afterwards;
- `replacements.tsv`, one line per retired recipient: the recipient, what
  replaces it (empty for nothing) and the one file a replacement is limited to.

It reads public halves and sops metadata only, never a private key, and it
decrypts nothing. Nothing is written unless every one of these holds:

- PUB_DIR holds exactly one file per key of the plan, besides the two tables.
  A missing key, a file under any other name, or a `*.new` file, which a
  key-generation step leaves when it stops before storing the private half,
  is refused. A directory that is not this procedure's does not pass;
- each file names exactly one recipient, a post-quantum one, and no private
  key; no two keys have the same recipient;
- for a key whose private half the procedure stores in the repository, the
  stored file is there, its readers are exactly the ones the plan lists for
  it, and it was not written before the public half. A stored file the
  procedure did not rewrite still names a retired reader and fails this. The
  program cannot tell that the stored ciphertext holds the identity the public
  half belongs to, and for a key stored outside the repository it has only
  the absence of a `*.new` file;
- each place in the tree holds the recipient the plan expects, or already the
  new one, so a second run changes nothing;
- no encrypted file would keep a reader that is not post-quantum;
- no `.<name>.applying` scratch file of an interrupted run lies beside a file
  the program writes. Each file is written to such a scratch file, flushed
  to disk and renamed.

Exit 0 when the tree and the tables are written, 1 on a refusal, 2 on usage.
"""

import json
import os
import re
import sys
from pathlib import Path
from types import SimpleNamespace

import yaml

ME = "apply-public-halves"
OUTPUTS = ("table.tsv", "replacements.tsv")
RECIPIENT = re.compile(r"age1[0-9a-z]+")
POST_QUANTUM = ("age1pq1", "age1tagpq1")


class Refuse(Exception):
    pass


def short(recipient):
    return recipient[:20] + "…" if len(recipient) > 21 else recipient


def readers_in(text):
    """The age recipients the sops metadata in `text` names, in file order."""
    try:
        document = json.loads(text)
    except json.JSONDecodeError:
        document = yaml.safe_load(text)
    meta = document.get("sops") if isinstance(document, dict) else None
    return [s["recipient"] for s in (meta or {}).get("age") or [] if "recipient" in s]


def header_readers(path):
    """The age recipients a sops file's metadata names, in file order."""
    return readers_in(path.read_text())


def encrypted_files(root):
    files = [p for p in (root / "secrets").rglob("*") if p.is_file() and not p.name.startswith(".")]
    for tree in ("sops/secrets", "vars"):
        files += [p for p in (root / tree).rglob("secret") if p.is_file()]
    return sorted(p.relative_to(root).as_posix() for p in files)


def public_half(path):
    """The one post-quantum recipient the file at `path` names."""
    if not path.is_file() or path.stat().st_size > 65536:
        raise Refuse(f"{path} is not a file holding one public half")
    text = path.read_text(errors="replace")
    # The content is never echoed: a file put here by mistake may be a key file.
    if "AGE-SECRET-KEY" in text or "AGE-PLUGIN" in text:
        raise Refuse(f"{path} holds a private key, not a public half; remove it and generate that key again")
    found = RECIPIENT.findall(text)
    if len(found) != 1:
        raise Refuse(f"{path} names {len(found)} recipients, not exactly one")
    if not found[0].startswith("age1pq1") or len(found[0]) < 1000:
        raise Refuse(f"{path} names {short(found[0])}, which is not a post-quantum age recipient (age1pq1…)")
    return found[0]


def public_halves(pub, names):
    """name -> recipient, from a directory that holds exactly these names."""
    if not pub.is_dir():
        raise Refuse(f"{pub} is not a directory")
    present = {p.name for p in pub.iterdir()}
    unfinished = sorted(n for n in present if n.endswith(".new"))
    if unfinished:
        raise Refuse(
            f"{pub} holds {', '.join(unfinished)}: a key-generation step stopped before storing that key's "
            "private half, so that private half is lost. Run that step again."
        )
    stray = sorted(present - set(names) - set(OUTPUTS))
    if stray:
        raise Refuse(f"{pub} holds {', '.join(stray)}, which no key of the plan is named after")
    missing = sorted(set(names) - present)
    if missing:
        raise Refuse(f"{pub} has no public half for {', '.join(missing)}")
    halves = {name: public_half(pub / name) for name in names}
    twice = sorted(n for n in names if list(halves.values()).count(halves[n]) > 1)
    if twice:
        raise Refuse(f"{', '.join(twice)} have the same public half")
    return halves


class Tree:
    """The files to change, read once and written together."""

    def __init__(self, root):
        self.root = root
        self.texts = {}
        self.changed = set()

    def text(self, file):
        if file not in self.texts:
            path = self.root / file
            if not path.is_file():
                raise Refuse(f"{file} does not exist")
            self.texts[file] = path.read_text()
        return self.texts[file]

    def replace(self, file, what, pattern, current, new):
        """Put `new` where `pattern`, a format string, holds `current`."""
        text = self.text(file)
        old_form, new_form = pattern.format(re.escape(current)), pattern.format(re.escape(new))
        old_hits, new_hits = re.findall(old_form, text, re.M), re.findall(new_form, text, re.M)
        if len(new_hits) == 1 and not old_hits:
            return
        if len(old_hits) != 1 or new_hits:
            raise Refuse(
                f"{file}: {what} must contain either {short(current)}, which the plan expects, or the new recipient, exactly once and not both"
            )
        self.texts[file] = re.sub(old_form, lambda m: m.group(0).replace(current, new), text, flags=re.M)
        self.changed.add(file)

    @staticmethod
    def scratch(path):
        return path.with_name(f".{path.name}.applying")

    def leftovers(self, files):
        """Scratch files an interrupted run left beside the files it writes."""
        return sorted(f for f in files if self.scratch(self.root / f).exists())

    def write(self):
        for file in sorted(self.changed):
            path = self.root / file
            scratch = self.scratch(path)
            with open(scratch, "w") as handle:
                handle.write(self.texts[file])
                handle.flush()
                os.fsync(handle.fileno())
            os.replace(scratch, path)


def anchors(tree):
    found = {}
    for event in yaml.parse(tree.text(".sops.yaml")):
        if isinstance(event, yaml.ScalarEvent) and event.anchor:
            found[event.anchor] = event.value
    return found


def places(key):
    """Where the tree names a key's recipient: the file, what holds it there
    and the form it has, a format string for the recipient."""
    name = key["name"]
    if key.get("anchor"):
        yield ".sops.yaml", f"anchor &{name}", rf"^\s*-\s+&{re.escape(name)}\s+{{}}(?=\s|$)"
    if key.get("keyJson"):
        yield key["keyJson"], "publickey", r'"publickey":\s*"{}"'
    yield key["registry"], f"the recipient of {name}", r'\brecipient = "{}";'


def recipient_of(reader, halves, named, tree):
    """The recipient of a reader the plan lists for a stored file: a key of
    the plan, an anchor of `.sops.yaml` or a clan user with one key."""
    if reader in halves:
        return halves[reader]
    if reader in named:
        return named[reader]
    user = f"sops/users/{reader}/key.json"
    if not (tree.root / user).is_file():
        raise Refuse(f"the plan lists the reader {reader}, which is neither a key of the plan, an anchor nor a clan user")
    listed = [k["publickey"] for k in json.loads(tree.text(user))]
    if len(listed) != 1:
        raise Refuse(f"{user} lists {len(listed)} keys, so the reader {reader} in the plan is ambiguous")
    return listed[0]


def survey(root, pub, plan):
    """What a run would write, after every refusal has been ruled out: the
    tree with its changed files, the table's rows and both tables' lines."""
    keys = plan["keys"]
    names = [k["name"] for k in keys]
    if len(names) != len(set(names)):
        raise Refuse("the plan names a key twice")
    halves = public_halves(pub, names)
    tree = Tree(root)
    left = tree.leftovers({".sops.yaml", *(k["registry"] for k in keys), *(k["keyJson"] for k in keys if k.get("keyJson"))})
    if left:
        raise Refuse(
            f"an interrupted run left a `.<name>.applying` scratch file beside {', '.join(left)}; "
            "remove it, since the next snapshot of the working copy would take it for a new file"
        )

    for key in keys:
        name, new = key["name"], halves[key["name"]]
        current = key["old"] or f"pending-{name}"
        for file, what, form in places(key):
            tree.replace(file, what, form, current, new)

    named = anchors(tree)
    for recipient in halves.values():
        holders = [a for a, r in named.items() if r == recipient]
        if len(holders) > 1:
            raise Refuse(f".sops.yaml would list {short(recipient)} under more than one anchor: {', '.join(holders)}")

    def resolve(reader):
        return recipient_of(reader, halves, named, tree)

    for key in keys:
        if not key.get("stored"):
            continue
        stored, public = root / key["stored"], pub / key["name"]
        if not stored.is_file():
            raise Refuse(f"{key['stored']}, which is to hold the private half of {key['name']}, does not exist")
        have, want = header_readers(stored), {resolve(r) for r in key["storedReaders"]}
        if len(have) != len(set(have)) or set(have) != want:
            raise Refuse(
                f"{key['stored']} does not have exactly the readers {', '.join(key['storedReaders'])}: "
                f"the step that stores the private half of {key['name']} has not written it, or wrote it to other readers"
            )
        if stored.stat().st_mtime_ns < public.stat().st_mtime_ns:
            raise Refuse(
                f"{key['stored']} was written before {public}, so it does not hold the key that public half belongs to"
            )

    retired = set(plan["retired"])
    successor = {k["old"]: [halves[k["name"]]] for k in keys if k["old"]}
    clash = retired & set(successor)
    if clash:
        raise Refuse(f"the plan both replaces and retires {', '.join(sorted(clash))}")
    limited = {(g["file"], g["inPlaceOf"]): [halves[n] for n in g["keys"]] for g in plan["gains"]}
    leaving = retired | set(successor)

    table, lines = [], []
    for file in encrypted_files(root):
        have = header_readers(root / file)
        if not have:
            raise Refuse(f"{file} names no age recipient in its sops metadata")
        if len(have) != len(set(have)):
            raise Refuse(f"{file} names a reader more than once")
        have = set(have)
        remove = have & leaving
        add = set()
        for old in remove:
            add |= set(limited.get((file, old), successor.get(old, [])))
        after = (have - remove) | add
        classical = sorted(r for r in after if not r.startswith(POST_QUANTUM))
        if classical:
            raise Refuse(
                f"{file} would keep the reader {', '.join(short(r) for r in classical)}, "
                "which is not post-quantum and which the plan neither replaces nor retires"
            )
        table.append((file, remove, add, after))
    for file, old in limited:
        row = next((r for r in table if r[0] == file), None)
        if row is None:
            raise Refuse(f"the plan gives {file} new readers, and no such encrypted file exists")
        if old not in row[1] and not set(limited[(file, old)]) <= row[3]:
            raise Refuse(f"{file} has neither the reader {short(old)} nor the readers that the plan replaces it with")

    lines.append("# file\treaders removed\treaders added in their place\treaders afterwards")
    for file, remove, add, after in table:
        lines.append("\t".join([file, *(",".join(sorted(s)) for s in (remove, add, after))]))
    replaced = ["# recipient retired\treplaced by (empty: nothing)\tonly in this file (empty: wherever it reads)"]
    for key in keys:
        if key["old"]:
            replaced.append(f"{key['old']}\t{halves[key['name']]}\t")
    for (file, old), new in sorted(limited.items()):
        replaced.append(f"{old}\t{','.join(new)}\t{file}")
    replaced += [f"{old}\t\t" for old in sorted(retired)]

    return SimpleNamespace(tree=tree, keys=keys, halves=halves, retired=retired, table=table, lines=lines, replaced=replaced)


def write(pub, found):
    found.tree.write()
    (pub / "table.tsv").write_text("\n".join(found.lines) + "\n")
    (pub / "replacements.tsv").write_text("\n".join(found.replaced) + "\n")


def apply(root, pub, plan):
    found = survey(root, pub, plan)
    write(pub, found)
    for key in found.keys:
        print(f"{key['name']}: {short(key['old']) if key['old'] else 'a new reader'} -> {short(found.halves[key['name']])}")
    for old in sorted(found.retired):
        print(f"{short(old)} -> nothing")
    rotating = sum(1 for row in found.table if row[1])
    print(
        f"{ME}: wrote {len(found.keys)} public halves into {len(found.tree.changed)} files; "
        f"{pub / 'table.tsv'} lists {len(found.table)} encrypted files, {rotating} of which lose a reader"
    )


def main(argv):
    args = list(argv)
    options = {"--root": None, "--plan": None}
    for flag in options:
        if flag in args:
            at = args.index(flag)
            if at + 1 >= len(args):
                args = ["-"]
                break
            options[flag] = args[at + 1]
            del args[at : at + 2]
    if len(args) > 1 or any(a.startswith("-") for a in args):
        print(f"usage: {ME} [PUB_DIR] [--root DIR] [--plan FILE]", file=sys.stderr)
        return 2
    root = Path(options["--root"] or Path.cwd())
    pub = Path(args[0] if args else "/tmp/pub")
    plan_file = Path(options["--plan"] or Path(__file__).with_name("plan.json"))
    try:
        if not (root / ".sops.yaml").is_file():
            raise Refuse(f"{root} has no .sops.yaml; run from the repository's root or name it with --root")
        apply(root, pub, json.loads(plan_file.read_text()))
    except Refuse as refusal:
        print(f"{ME}: refused: {refusal}", file=sys.stderr)
        print(f"{ME}: nothing was written", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
