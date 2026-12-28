"""Compare the encrypted leaves of the legacy sops files with the registry.

An encrypted leaf is a string starting `ENC[` anywhere below the top level
except under `sops`; its key path joins mapping keys and list indices with
`/`. An entry `legacy:<file>#<path>` covers every leaf at or below its path.
The files are read as text and parsed; nothing is decrypted.

Usage: legacy_leaves.py <root> <ids.json> <findings.json>
Prints every live problem, the evaluation's findings first and then the
legacy files', followed by the fixture cases. Exits 1 on any live
problem or any fixture case whose problem count differs from the expected one.
"""

import json
import sys
import tempfile
from pathlib import Path

import yaml


def leaf_paths(node, prefix=()):
    if isinstance(node, dict):
        for key, value in node.items():
            yield from leaf_paths(value, prefix + (str(key),))
    elif isinstance(node, list):
        for index, value in enumerate(node):
            yield from leaf_paths(value, prefix + (str(index),))
    elif isinstance(node, str) and node.startswith("ENC["):
        yield "/".join(prefix)


def tree_leaves(root):
    leaves = set()
    files = set()
    for path in sorted((root / "secrets").rglob("*")):
        if not path.is_file() or path.name == ".keep":
            continue
        name = path.relative_to(root).as_posix()
        files.add(name)
        text = path.read_text()
        try:
            document = json.loads(text)
        except json.JSONDecodeError:
            document = yaml.safe_load(text) or {}
        if isinstance(document, dict):
            document = {k: v for k, v in document.items() if k != "sops"}
        leaves.update(f"{name}#{leaf}" for leaf in leaf_paths(document))
    return files, leaves


def covers(entry, leaf):
    return leaf == entry or leaf.startswith(entry + "/")


def problems(root, ids):
    files, leaves = tree_leaves(root)
    entries = [i.removeprefix("legacy:") for i in ids if i.startswith("legacy:")]
    found = []
    for entry in sorted(entries):
        file = entry.split("#", 1)[0]
        if file not in files:
            found.append(f"legacy:{entry}: no file {file}")
        elif not any(covers(entry, leaf) for leaf in leaves):
            found.append(f"legacy:{entry}: names no encrypted leaf of {file}")
    for leaf in sorted(leaves):
        if not any(covers(entry, leaf) for entry in entries):
            found.append(f"legacy:{leaf}: encrypted leaf with no entry at or above it")
    return found


ENC = "ENC[AES256_GCM,data:x,iv:x,tag:x,type:str]"

FIXTURE = {
    "secrets/flat.yaml": {"token": ENC, "name": ENC, "sops": {"mac": ENC}},
    "secrets/nested.enc.yaml": {
        "kind": "SopsSecret",
        "spec": {
            "items": [
                {"name": ENC, "labels": {"a/b": ENC}, "data": {"password": ENC}},
                {"name": ENC},
            ]
        },
    },
}
FIXTURE_IDS = [
    "legacy:secrets/flat.yaml#token",
    "legacy:secrets/flat.yaml#name",
    "legacy:secrets/nested.enc.yaml#spec/items/0/name",
    "legacy:secrets/nested.enc.yaml#spec/items/0/labels",
    "legacy:secrets/nested.enc.yaml#spec/items/0/data/password",
    "legacy:secrets/nested.enc.yaml#spec/items/1/name",
]


def with_inserted_item(fixture):
    nested = json.loads(json.dumps(fixture["secrets/nested.enc.yaml"]))
    nested["spec"]["items"].insert(0, {"name": ENC})
    return {**fixture, "secrets/nested.enc.yaml": nested}


def with_new_key(fixture):
    flat = {**fixture["secrets/flat.yaml"], "new-api-key": ENC}
    return {**fixture, "secrets/flat.yaml": flat}


# Each case: the files, the ids, the expected problem count.
CASES = {
    "accepted": (FIXTURE, FIXTURE_IDS, 0),
    "leafWithoutEntry": (with_new_key(FIXTURE), FIXTURE_IDS, 1),
    "entryNamingNoLeaf": (FIXTURE, FIXTURE_IDS + ["legacy:secrets/flat.yaml#gone"], 1),
    "entryNamingNoFile": (FIXTURE, FIXTURE_IDS + ["legacy:secrets/absent.yaml#token"], 1),
    # The inserted element, holding only a name, takes index 0. The entries
    # for the old first element's labels and password then name nothing. The
    # old first element's labels and password, now at index 1, and the old
    # second name, now at index 2, have no entry.
    "listElementInserted": (with_inserted_item(FIXTURE), FIXTURE_IDS, 5),
}


def judge_fixture(files, ids):
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        for name, document in files.items():
            path = root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(yaml.safe_dump(document))
        return problems(root, ids)


def main():
    root = Path(sys.argv[1])
    ids = json.loads(Path(sys.argv[2]).read_text())
    findings = json.loads(Path(sys.argv[3]).read_text())
    failed = False
    live = findings + problems(root, ids)
    for line in live:
        print(f"live: {line}")
    if live:
        print(f"live: expected 0 problems, found {len(live)}")
        failed = True
    else:
        print("live: 0 problems")
    for case, (files, case_ids, expected) in CASES.items():
        found = judge_fixture(files, case_ids)
        print(f"{case}: expected {expected}, found {len(found)}: {json.dumps(found)}")
        if len(found) != expected:
            failed = True
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
