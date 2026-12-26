"""Compare every encrypted file's recipients with the keys its place names.

The files looked at are every file under `secrets/` whose name starts with no
dot, and every file named `secret` under `sops/secrets/` and `vars/`. A file
under `sops/secrets/` or `vars/` is named to the members of the `groups/`,
`machines/` and `users/` links beside it, a file under `secrets/` to the keys of
the first `.sops.yaml` rule whose path matches. Its sops header must hold
exactly those recipients, all in its `age` list: one missing, one too many, and
anything else that can name a reader each fail. Only public halves and sops
headers are read; nothing is decrypted.

A file anywhere else in the tree that is encrypted, as sops, age or PGP writes
one, fails too, since nothing says who may open it. The secrets that the tests
under `modules/vm-tests/` generate for themselves are left out.

Usage: recipients.py <root>
Prints every live problem, then the fixture cases, and exits 1 on any live
problem or any fixture case whose problems differ from the expected one.
"""

import json
import os
import re
import sys
import tempfile
from pathlib import Path

import yaml

from reader_keys import HeaderError, encrypted_files, header, header_recipients, named_recipients

TEST_SECRETS = re.compile(r"modules/vm-tests/[^/]+/clan-vars/secrets/")
ENCRYPTED = re.compile(
    rb"""\A(?:age-encryption\.org/v1\n|-----BEGIN\ (?:AGE\ ENCRYPTED\ FILE|PGP\ MESSAGE)-----)
    | "mac"\s*:\s*"ENC\[AES256_GCM,
    | ^(?:sops_mac=|mac\s*=\s*|\s+mac:\s+)["']?ENC\[AES256_GCM,""",
    re.MULTILINE | re.VERBOSE,
)


def strays(root, files):
    """The encrypted files of the tree that are not among `files`."""
    looked_at = set(files)
    found = []
    for directory, directories, names in os.walk(root):
        directories[:] = [d for d in directories if d not in (".git", ".jj")]
        for name in names:
            path = Path(directory, name)
            file = path.relative_to(root).as_posix()
            if file in looked_at or path.is_symlink() or TEST_SECRETS.match(file):
                continue
            if ENCRYPTED.search(path.read_bytes()):
                found.append(file)
    return sorted(found)


def key_json(path):
    return {k["publickey"] for k in json.loads(path.read_text())} if path.is_file() else None


def groups_of(root):
    """group -> its members, as (kind, name)."""
    return {
        d.name: {(kind, m.name) for kind in ("machines", "users") for m in (d / kind).glob("*")}
        for d in sorted((root / "sops" / "groups").glob("*"))
    }


def sops_rules(root):
    """The `.sops.yaml` rules, as (pattern, recipients)."""
    rules = yaml.safe_load((root / ".sops.yaml").read_text())["creation_rules"]
    return [(r["path_regex"], {k for g in r["key_groups"] for k in g["age"]}) for r in rules]


def rule_of(rules, file):
    return next((rule for rule in rules if re.search(rule[0], file)), None)


def links_beside(root, file):
    """The reader links beside a file, as (kind, name)."""
    parent = (root / file).parent
    return sorted((kind, link.name) for kind in ("groups", "machines", "users") for link in (parent / kind).glob("*"))


def problems(root):
    named = named_recipients(root)
    groups = groups_of(root)
    rules = sops_rules(root)
    files = encrypted_files(root)

    def label(recipient):
        return named.get(recipient, [f"an unnamed key {recipient[:16]}…"])[0]

    found = [] if files else ["the tree holds no encrypted file"]
    for file in files:
        broken = []
        wanted = set()
        if file.startswith("secrets/"):
            rule = rule_of(rules, file)
            if rule is None:
                found.append(f"{file}: no .sops.yaml rule matches it")
                continue
            wanted, by = rule[1], f"the .sops.yaml rule {rule[0]}"
        else:
            links = links_beside(root, file)
            by = "the links beside it"
            for kind, name in links:
                if kind == "groups" and name not in groups:
                    broken.append(f"{file}: is linked to the group {name}, which does not exist")
                for member in groups.get(name, set()) if kind == "groups" else {(kind, name)}:
                    keys = key_json(root / "sops" / "/".join(member) / "key.json")
                    if keys is None:
                        broken.append(f"{file}: is linked to {'/'.join(member)}, which has no key.json")
                    wanted |= keys or set()
        if broken:
            found += broken
            continue
        try:
            have = header_recipients(root / file)
        except HeaderError as error:
            found.append(f"{file}: {error}")
            continue
        found += [f"{file}: {label(r)} can open it and is not named by {by}" for r in sorted(have - wanted)]
        found += [f"{file}: {label(r)} cannot open it and is named by {by}" for r in sorted(wanted - have)]
    return found + [f"{file}: is encrypted where nothing says who may open it" for file in strays(root, files)]


ROOT = "age1tagpq1root"
ALPHA = "age1pq1alpha"
BETA = "age1pq1beta"
HOME = "age1pq1home"
FILE = "vars/per-machine/alpha/service/token"
STORED = "sops/secrets/token"
MAC = "ENC[AES256_GCM,data:x,iv:x,tag:x,type:str]"


def flattened(value, name):
    """The keys of a header in a dotenv or ini file, as sops writes them."""
    if isinstance(value, dict):
        return [pair for k, v in value.items() for pair in flattened(v, f"{name}__map_{k}")]
    if isinstance(value, list):
        return [pair for i, v in enumerate(value) for pair in flattened(v, f"{name}__list_{i}")]
    return [(name, value)]


def written(suffix, meta):
    """An encrypted file with this header, in the format sops gives the suffix."""
    if suffix in (".env", ".ini"):
        prefix = "sops_" if suffix == ".env" else ""
        lines = [f"{prefix}{name}={v}" for key, value in meta.items() for name, v in flattened(value, key)]
        return "\n".join(["A=x", *lines] if prefix else ["[main]", "A = x", "[sops]", *lines]) + "\n"
    document = {"data": MAC, "sops": meta}
    return yaml.safe_dump(document) if suffix == ".yaml" else json.dumps(document)


def one_header(**others):
    return {"age": [{"recipient": r, "enc": "x"} for r in (ROOT, HOME)], "mac": MAC, "version": "3", **others}


FIXTURE = {
    ".sops.yaml": f"keys:\n  - &root {ROOT}\n  - &home {HOME}\ncreation_rules:\n"
    "  - path_regex: secrets/(home/.*\\.yaml|formats/.*)$\n    key_groups:\n      - age:\n        - *root\n        - *home\n",
    "sops/users/root/key.json": [{"publickey": ROOT, "type": "age"}],
    "sops/machines/alpha/key.json": [{"publickey": ALPHA, "type": "age"}],
    "sops/machines/beta/key.json": [{"publickey": BETA, "type": "age"}],
    "sops/groups/keepers/users/root": None,
    f"{FILE}/secret": header(ROOT, ALPHA),
    f"{FILE}/groups/keepers": None,
    f"{FILE}/machines/alpha": None,
    f"{STORED}/secret": header(ROOT),
    f"{STORED}/groups/keepers": None,
    "secrets/home/one.yaml": header(ROOT, HOME),
}

# Each case: what it changes in FIXTURE (None is a link), and the one problem
# it must yield, or None for none.
CASES = {
    "accepted": ({}, None),
    "oneTooManyUnderVars": (
        {f"{FILE}/secret": header(ROOT, ALPHA, BETA)},
        f"{FILE}/secret: sops/machines/beta/key.json can open it and is not named by the links beside it",
    ),
    "oneTooManyUnderSopsSecrets": (
        {f"{STORED}/secret": header(ROOT, ALPHA)},
        f"{STORED}/secret: sops/machines/alpha/key.json can open it and is not named by the links beside it",
    ),
    "oneTooManyUnderARule": (
        {"secrets/home/one.yaml": header(ROOT, HOME, "age1stranger")},
        "secrets/home/one.yaml: an unnamed key age1stranger… can open it and is not named by the .sops.yaml rule "
        "secrets/(home/.*\\.yaml|formats/.*)$",
    ),
    "oneMissing": (
        {f"{FILE}/secret": header(ALPHA)},
        f"{FILE}/secret: .sops.yaml &root cannot open it and is named by the links beside it",
    ),
    "noRule": (
        {"secrets/other.yaml": header(ROOT)},
        "secrets/other.yaml: no .sops.yaml rule matches it",
    ),
    "unknownGroup": (
        {f"{FILE}/groups/ghosts": None},
        f"{FILE}/secret: is linked to the group ghosts, which does not exist",
    ),
    "unknownMachine": (
        {f"{FILE}/machines/ghost": None},
        f"{FILE}/secret: is linked to machines/ghost, which has no key.json",
    ),
    "emptyListsOfOtherKinds": (
        {"secrets/formats/one.yaml": written(".yaml", one_header(kms=[], pgp=None, key_groups=[]))},
        None,
    ),
    "ageEntryWithMore": (
        {"secrets/formats/one.json": {"sops": {"age": [{"recipient": ROOT, "also": HOME}]}}},
        "secrets/formats/one.json: its sops header has an age entry that is not one recipient and its wrapped key",
    ),
    "noAgeList": (
        {"secrets/formats/one.json": {"sops": {"mac": MAC}}},
        "secrets/formats/one.json: its sops header has no age list",
    ),
    "inTheClear": (
        {"vars/shared/common/token/secret": '{"token": "x"}'},
        "vars/shared/common/token/secret: it has no sops header",
    ),
    "ageTwiceInJson": (
        {"secrets/formats/one.json": '{"sops": {"age": [{"recipient": "age1stranger"}], "age": []}}'},
        "secrets/formats/one.json: its sops header cannot be read, or repeats a key",
    ),
    "ageTwiceInYaml": (
        {"secrets/formats/one.yaml": "sops:\n  age:\n    - recipient: age1stranger\n  age: []\n"},
        "secrets/formats/one.yaml: its sops header cannot be read, or repeats a key",
    ),
    "testSecret": (
        {"modules/vm-tests/mesh/clan-vars/secrets/key.age": "age-encryption.org/v1\n-> X25519 x\n"},
        None,
    ),
}

OTHER_KINDS = {
    "pgp": [{"fp": "x", "enc": "x"}],
    "kms": [{"arn": "x", "enc": "x"}],
    "gcp_kms": [{"resource_id": "x", "enc": "x"}],
    "hckms": [{"key_id": "x", "enc": "x"}],
    "azure_kv": [{"vault_url": "x", "name": "x", "enc": "x"}],
    "hc_vault": [{"vault_address": "x", "key_name": "x", "enc": "x"}],
    "key_groups": [{"age": [{"recipient": "age1stranger", "enc": "x"}]}],
    "kind_sops_adds_later": [{"reader": "x"}],
}
# sops reads a name without one of the other four suffixes as its binary format.
for suffix in (".yaml", ".json", ".enc", ".env", ".ini"):
    one = f"secrets/formats/one{suffix}"
    CASES[f"accepted{suffix}"] = ({one: written(suffix, one_header())}, None)
    for kind, value in OTHER_KINDS.items():
        CASES[f"{kind}{suffix}"] = (
            {one: written(suffix, one_header(**{kind: value}))},
            f"{one}: its sops header holds {kind}, which can name a reader outside the age list",
        )
    CASES[f"elsewhere{suffix}"] = (
        {f"docs/one{suffix}": written(suffix, one_header())},
        f"docs/one{suffix}: is encrypted where nothing says who may open it",
    )
for name, text in {
    "secrets/home/.hidden.yaml": written(".yaml", one_header()),
    "vars/shared/common/token/value": written("", one_header()),
    "docs/key.age": "age-encryption.org/v1\n-> X25519 x\n",
    "docs/key.asc": "-----BEGIN PGP MESSAGE-----\n",
}.items():
    CASES[f"elsewhere {name}"] = ({name: text}, f"{name}: is encrypted where nothing says who may open it")


def plant(root, files):
    for name, document in files.items():
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        if document is None:
            path.symlink_to("elsewhere")
        else:
            path.write_text(document if isinstance(document, str) else json.dumps(document))


def judge_fixture(files):
    with tempfile.TemporaryDirectory() as directory:
        plant(Path(directory), files)
        return problems(Path(directory))


def main():
    root = Path(sys.argv[1])
    live = problems(root)
    for line in live:
        print(f"live: {line}")
    print(f"live: {len(live)} recipient problems in {len(encrypted_files(root))} encrypted files")
    failed = bool(live)
    for case, (changes, expected) in CASES.items():
        found = judge_fixture({**FIXTURE, **changes})
        print(f"{case}: expected {json.dumps(expected)}, found {json.dumps(found)}")
        failed = failed or found != ([] if expected is None else [expected])
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
