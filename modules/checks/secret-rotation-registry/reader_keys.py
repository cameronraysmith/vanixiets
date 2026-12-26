"""Compare the reader keys the tree names with the registry's readerKeys.

The tree names a reader key as a `.sops.yaml` anchor, in a
`sops/users/*/key.json` or in a `sops/machines/*/key.json`, and reads it in
the sops header of every encrypted file under `secrets/`, `sops/secrets/` and
`vars/`. Only public halves and sops headers are read; nothing is decrypted.

Problems:
- a recipient the tree names without exactly one readerKeys entry;
- a readerKeys entry whose recipient the tree does not name;
- a readerKeys entry whose type disagrees with its recipient's prefix;
- a file of an entry whose `unlocks` names a post-quantum reader key, with a
  recipient of a classical type;
- an encrypted file a post-quantum reader key with the `recovery` role does
  not read;
- while a dated batch is enforced, a named recipient of a type it retires.

Usage: reader_keys.py <root> <registry.json>
The registry JSON holds `readerKeys` (name -> recipient, type, roles),
`unlocks` (entry id -> reader key names, only entries that name any) and
`batches` (name -> retiresReaderTypes, enforced). Prints every live problem,
then the fixture cases, and exits 1 on any live problem or any fixture case
whose problems differ from the expected one.
"""

import configparser
import json
import re
import sys
import tempfile
from pathlib import Path

import yaml

POST_QUANTUM = {"mlkem768-x25519": "age1pq1", "mlkem768-p256-tag": "age1tagpq1"}


def prefix_type(recipient):
    if recipient.startswith("age1tagpq1"):
        return "mlkem768-p256-tag"
    if recipient.startswith("age1pq1"):
        return "mlkem768-x25519"
    return "x25519"


def prefix_agrees(kind, recipient):
    if kind in POST_QUANTUM:
        return recipient.startswith(POST_QUANTUM[kind])
    return not recipient.startswith(tuple(POST_QUANTUM.values()))


def named_recipients(root):
    """recipient -> the places in the tree that name it."""
    named = {}
    sops_yaml = root / ".sops.yaml"
    if sops_yaml.is_file():
        for event in yaml.parse(sops_yaml.read_text()):
            if isinstance(event, yaml.ScalarEvent) and event.anchor:
                named.setdefault(event.value, []).append(f".sops.yaml &{event.anchor}")
    for kind in ("users", "machines"):
        for key_json in sorted((root / "sops" / kind).glob("*/key.json")):
            where = key_json.relative_to(root).as_posix()
            for key in json.loads(key_json.read_text()):
                named.setdefault(key["publickey"], []).append(where)
    return named


def encrypted_files(root):
    files = [p for p in (root / "secrets").rglob("*") if p.is_file() and not p.name.startswith(".")]
    for tree in ("sops/secrets", "vars"):
        files += [p for p in (root / tree).rglob("secret") if p.is_file()]
    return sorted(p.relative_to(root).as_posix() for p in files)


# The header's keys that say nothing about who can open the file.
PLAIN = {
    "encrypted_comment_regex",
    "encrypted_regex",
    "encrypted_suffix",
    "lastmodified",
    "mac",
    "mac_only_encrypted",
    "shamir_threshold",
    "unencrypted_comment_regex",
    "unencrypted_regex",
    "unencrypted_suffix",
    "version",
}


class HeaderError(ValueError):
    """A file whose sops header does not say, in its `age` list alone, who can open it."""


def once(pairs):
    """A dict of the pairs, refusing a repeated key, whose first value would go unseen."""
    pairs = list(pairs)
    found = dict(pairs)
    if len(found) != len(pairs):
        raise ValueError("a key is repeated")
    return found


class YamlLoader(yaml.SafeLoader):
    pass


YamlLoader.add_constructor(
    "tag:yaml.org,2002:map",
    lambda loader, node: once((loader.construct_object(k, True), loader.construct_object(v, True)) for k, v in node.value),
)


def unflattened(pairs):
    """The header of a dotenv or ini file, where sops writes the list entry
    age[0].recipient as the key `age__list_0__map_recipient`."""
    meta = {}
    age = {}
    for name, value in once(pairs).items():
        top, *rest = re.split(r"__(?:list|map)_", name)
        if top == "age" and len(rest) == 2:
            age.setdefault(rest[0], {})[rest[1]] = value
        elif rest:
            meta.setdefault(name if top == "age" else top, []).append(value)
        else:
            meta[name] = value
    return {**meta, "age": list(age.values())} if age else meta


def header_of(path):
    """The sops header, read in the format sops takes from the file's name."""
    text = path.read_text()
    if path.suffix == ".env":
        pairs = (line.partition("=")[::2] for line in text.splitlines() if line.startswith("sops_"))
        return unflattened((name.removeprefix("sops_"), value) for name, value in pairs)
    if path.suffix == ".ini":
        parser = configparser.ConfigParser(interpolation=None, delimiters=("=",))
        parser.optionxform = str
        parser.read_string(text)
        return unflattened(parser.items("sops"))
    if path.suffix in (".yaml", ".yml"):
        document = yaml.load(text, YamlLoader)
    else:
        document = json.loads(text, object_pairs_hook=once)
    return document.get("sops") if isinstance(document, dict) else None


def header_recipients(path):
    """The recipients in the header's `age` list. Any other way to open the file
    raises HeaderError: a list of another kind, key groups, or a key unknown here.
    A recipient is what the header says; the wrapped data key does not prove it.
    No message quotes the file, which may be a secret left in the clear."""
    try:
        meta = header_of(path)
    except (ValueError, yaml.YAMLError, configparser.Error):
        raise HeaderError("its sops header cannot be read, or repeats a key") from None
    if not isinstance(meta, dict) or not meta:
        raise HeaderError("it has no sops header")
    others = sorted(str(k) for k, v in meta.items() if v and k != "age" and k not in PLAIN)
    if others:
        raise HeaderError(f"its sops header holds {', '.join(others)}, which can name a reader outside the age list")
    age = meta.get("age")
    if not isinstance(age, list) or not age:
        raise HeaderError("its sops header has no age list")
    for entry in age:
        if not isinstance(entry, dict) or not isinstance(entry.get("recipient"), str) or entry.keys() - {"recipient", "enc"}:
            raise HeaderError("its sops header has an age entry that is not one recipient and its wrapped key")
    return {entry["recipient"] for entry in age}


def files_of(entry, files):
    """The encrypted files an entry's value lives in."""
    store, _, select = entry.partition(":")
    if store == "sops":
        return [f for f in files if f == f"sops/secrets/{select}/secret"]
    if store == "legacy":
        return [f for f in files if f == select.split("#", 1)[0]]
    if store == "vars":
        generator, _, file = select.partition("/")
        out = []
        for f in files:
            parts = f.split("/")
            if parts[0] != "vars":
                continue
            # vars/shared/<g>/<file>/secret or vars/per-machine/<m>/<g>/<file>/secret
            g, name = (parts[2], parts[3]) if parts[1] == "shared" else (parts[3], parts[4])
            if g == generator and (not file or name == file):
                out.append(f)
        return out
    return []


def problems(root, registry):
    keys = registry["readerKeys"]
    named = named_recipients(root)
    files = encrypted_files(root)
    headers = {f: header_recipients(root / f) for f in files}
    by_recipient = {}
    for name, key in keys.items():
        by_recipient.setdefault(key["recipient"], []).append(name)

    def kind(recipient):
        names = by_recipient.get(recipient)
        return keys[names[0]]["type"] if names else prefix_type(recipient)

    def label(recipient):
        names = by_recipient.get(recipient)
        return names[0] if names else f"{recipient[:16]}… ({', '.join(named.get(recipient, []))})"

    found = []
    for recipient, places in sorted(named.items()):
        entries = by_recipient.get(recipient, [])
        if len(entries) != 1:
            found.append(
                f"{', '.join(places)}: names {recipient[:16]}…, which has {len(entries)} readerKeys entries"
                + (f" ({', '.join(sorted(entries))})" if entries else "")
                + ", not exactly one"
            )
    for name, key in sorted(keys.items()):
        if key["recipient"] not in named:
            found.append(f"readerKeys.{name}: its recipient is named by no .sops.yaml anchor or sops/*/key.json")
        if not prefix_agrees(key["type"], key["recipient"]):
            found.append(f"readerKeys.{name}: type {key['type']} disagrees with its recipient's prefix")
    for entry, unlocked in sorted(registry["unlocks"].items()):
        post_quantum = [k for k in unlocked if keys[k]["type"] in POST_QUANTUM]
        if not post_quantum:
            continue
        for f in files_of(entry, files):
            classical = sorted(label(r) for r in headers[f] if kind(r) not in POST_QUANTUM)
            if classical:
                found.append(
                    f"{entry}: {f} holds the post-quantum key {', '.join(post_quantum)} "
                    f"and has classical recipients {', '.join(classical)}"
                )
    for name, key in sorted(keys.items()):
        if "recovery" in key["roles"] and key["type"] in POST_QUANTUM:
            for f in files:
                if key["recipient"] not in headers[f]:
                    found.append(f"readerKeys.{name}: the recovery key does not read {f}")
    for batch, spec in sorted(registry["batches"].items()):
        if not spec["enforced"]:
            continue
        for recipient in sorted(named):
            if kind(recipient) in spec["retiresReaderTypes"]:
                found.append(
                    f"datedBatches.{batch} is enforced and {label(recipient)} "
                    f"({', '.join(named[recipient])}) is of the retired type {kind(recipient)}"
                )
    return found


def header(*recipients):
    return {"data": "ENC[AES256_GCM,data:x,iv:x,tag:x,type:str]", "sops": {"age": [{"recipient": r} for r in recipients]}}


OPS = "age1ops"
MACH = "age1pq1mach"
REC = "age1pq1rec"
ROOT = "age1tagpq1root"
NATIVE_PQ = "mlkem768-x25519"

FIXTURE = {
    ".sops.yaml": f"keys:\n  - &ops {OPS}\n  - &rec {REC}\ncreation_rules: []\n",
    "sops/users/root/key.json": [{"publickey": ROOT, "type": "age"}],
    "sops/machines/mach/key.json": [{"publickey": MACH, "type": "age"}],
    "secrets/shared.yaml": header(OPS, REC),
    "sops/secrets/mach-age.key/secret": header(ROOT, REC),
    "vars/per-machine/mach/gen/file/secret": header(MACH, ROOT, REC),
    "vars/shared/common/file/secret": header(OPS, ROOT, REC),
}
REGISTRY = {
    "readerKeys": {
        "ops": {"recipient": OPS, "type": "x25519", "roles": ["home"]},
        "rec": {"recipient": REC, "type": "mlkem768-x25519", "roles": ["recovery"]},
        "root": {"recipient": ROOT, "type": "mlkem768-p256-tag", "roles": ["root"]},
        "mach": {"recipient": MACH, "type": "mlkem768-x25519", "roles": ["machine"]},
    },
    "unlocks": {"sops:mach-age.key": ["mach"]},
    "batches": {"pq": {"retiresReaderTypes": ["x25519", "x25519-from-ssh"], "enforced": False}},
}


def changed(base, **changes):
    out = json.loads(json.dumps(base))
    for path, value in changes.items():
        *parents, last = path.split(".")
        node = out
        for part in parents:
            node = node[part]
        node[last] = value
    return out


# Each case: the files, the registry, and the one problem it must yield, as a
# substring, or None for none.
CASES = {
    "accepted": (FIXTURE, REGISTRY, None),
    "recipientWithoutEntry": (
        {**FIXTURE, ".sops.yaml": FIXTURE[".sops.yaml"].replace("keys:\n", "keys:\n  - &stranger age1stranger\n")},
        REGISTRY,
        "&stranger: names age1stranger…, which has 0 readerKeys entries",
    ),
    "machineWithoutEntry": (
        {**FIXTURE, "sops/machines/new/key.json": [{"publickey": "age1new", "type": "age"}]},
        REGISTRY,
        "sops/machines/new/key.json: names age1new…, which has 0",
    ),
    "recipientWithTwoEntries": (
        FIXTURE,
        changed(REGISTRY, **{"readerKeys.twin": {"recipient": OPS, "type": "x25519", "roles": ["home"]}}),
        "which has 2 readerKeys entries (ops, twin)",
    ),
    "entryNamingNothing": (
        FIXTURE,
        changed(REGISTRY, **{"readerKeys.ghost": {"recipient": "age1ghost", "type": "x25519", "roles": ["home"]}}),
        "readerKeys.ghost: its recipient is named by no",
    ),
    "classicalTypedNative": (
        FIXTURE,
        changed(REGISTRY, **{"readerKeys.ops.type": NATIVE_PQ}),
        "readerKeys.ops: type mlkem768-x25519 disagrees",
    ),
    "taggedTypedNative": (
        FIXTURE,
        changed(REGISTRY, **{"readerKeys.root.type": NATIVE_PQ}),
        "readerKeys.root: type mlkem768-x25519 disagrees",
    ),
    "classicalAnchorWhileEnforced": (
        FIXTURE,
        changed(REGISTRY, **{"batches.pq.enforced": True}),
        "datedBatches.pq is enforced and ops (.sops.yaml &ops) is of the retired type x25519",
    ),
    "postQuantumMachineKeyWithClassicalReader": (
        {**FIXTURE, "sops/secrets/mach-age.key/secret": header(ROOT, REC, OPS)},
        REGISTRY,
        "sops:mach-age.key: sops/secrets/mach-age.key/secret holds the post-quantum key mach and has classical recipients ops",
    ),
    "recoveryMissingFromVarsFile": (
        {**FIXTURE, "vars/per-machine/mach/gen/file/secret": header(MACH, ROOT)},
        REGISTRY,
        "readerKeys.rec: the recovery key does not read vars/per-machine/mach/gen/file/secret",
    ),
}


def judge_fixture(files, registry):
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        for name, document in files.items():
            path = root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(document if isinstance(document, str) else json.dumps(document))
        return problems(root, registry)


def main():
    root = Path(sys.argv[1])
    registry = json.loads(Path(sys.argv[2]).read_text())
    failed = False
    live = problems(root, registry)
    for line in live:
        print(f"live: {line}")
    if live:
        print(f"live: expected 0 reader-key problems, found {len(live)}")
        failed = True
    else:
        print("live: 0 reader-key problems")
    for case, (files, case_registry, expected) in CASES.items():
        found = judge_fixture(files, case_registry)
        ok = found == [] if expected is None else len(found) == 1 and expected in found[0]
        print(f"{case}: expected {json.dumps(expected)}, found {json.dumps(found)}")
        failed = failed or not ok
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
