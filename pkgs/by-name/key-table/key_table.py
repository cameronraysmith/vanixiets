"""key-table: the page of which key opens what, and which key signs or signs in.

The page is made from the tree's public halves, sops headers and reader links,
and from the facts `flake.lib.keyTable` (modules/lib/key-table.nix). Nothing is
decrypted and no key is used.

Usage: key-table <file>    from the repository root

The page is derived and would go stale, so it is made when it is wanted and
not committed.
"""

import base64
import hashlib
import json
import re
import subprocess
import sys
from collections import Counter
from pathlib import Path

from reader_keys import encrypted_files, files_of, header_recipients
from recipients import groups_of, key_json, links_beside, rule_of, sops_rules

STUBS = "modules/home/security/root-key"
RUNBOOK = "docs/notes/development/hardware/pyrite-install-runbook.md"
UNRECORDED = "not recorded"
HARDWARE = "hardware key"

CUSTODIES = {
    "hardware": HARDWARE,
    "file": "file on a machine",
    "password-manager": "password manager",
    "offline": "offline",
    "unrecorded": UNRECORDED,
}
# Where a private half is kept: the rotation registry's places, and a phone.
PLACES = {
    "yubikey": HARDWARE,
    "keystore": "password manager",
    "workstation": "file on a machine",
    "host-local": "file on a machine",
    "clan": "file on a machine",
    "terraform": "file on a machine",
    "tern-app": "file on a phone",
    "phone": "file on a phone",
    "github-cameron": "GitHub Actions secret",
    "claude-cloud": "variable of a cloud environment",
}
ROLES = ["root", "recovery", "machine", "home", "ci", "deployer"]


class Tree:
    def __init__(self, root, facts):
        self.root = root
        self.facts = facts
        self.keys = facts["readerKeys"]
        self.names = {k["recipient"]: name for name, k in self.keys.items()}
        self.files = encrypted_files(root)
        self.headers = {f: header_recipients(root / f) for f in self.files}
        self.groups = groups_of(root)
        self.rules = sops_rules(root)
        self.serials = self.read_serials()
        unnamed = [f for f in self.files if self.headers[f] - self.names.keys()]
        if unnamed:
            raise SystemExit(f"key-table: a key that the registry does not name can open {', '.join(unnamed)}")

    def read_serials(self):
        serials = {}
        for stub in (self.root / STUBS).glob("*.txt"):
            text = stub.read_text()
            serial = re.search(r"Serial: (\d+)", text)
            recipient = re.search(r"Recipient: (age1\w+)", text)
            serials[recipient.group(1)] = serial.group(1)
        return serials

    def opened_by(self, recipient):
        return [f for f in self.files if recipient in self.headers[f]]

    def readers_of(self, entry):
        """The names of the keys that open every file of a registry entry."""
        files = files_of(entry, self.files)
        if not files:
            raise SystemExit(f"key-table: {entry} has no secret file")
        return sorted(self.names[r] for r in set.intersection(*(self.headers[f] for f in files)))


def body_of(line):
    """The base64 body of a public key line, whatever options precede it."""
    return re.search(r"(?:^|\s)(?:sk-)?ssh-[\w@.-]+\s+([A-Za-z0-9+/]+=*)", line).group(1)


def fingerprint(line):
    digest = hashlib.sha256(base64.b64decode(body_of(line))).digest()
    return "SHA256:" + base64.b64encode(digest).decode().rstrip("=")


def code(text):
    return "`" + text.replace("|", "\\|") + "`"


def listed(items):
    items = list(items)
    return items[0] if len(items) == 1 else ", ".join(items[:-1]) + " and " + items[-1]


def files_text(count):
    return f"{count} file" + ("" if count == 1 else "s")


def table(header, rows):
    lines = ["| " + " | ".join(row) + " |" for row in [header, ["---"] * len(header), *rows]]
    return "\n".join(lines)


def readable_rule(pattern):
    return pattern.removesuffix("$").replace(".*", "*").replace("\\.", ".")


def kind_of(tree, name):
    key = tree.keys[name]
    kinds = [CUSTODIES[c] for c in key["custody"]]
    kinds += [PLACES[p] for p in key["places"] if PLACES[p] not in kinds]
    text = "; ".join(kinds)
    if "hardware" in key["custody"]:
        serial = tree.serials.get(key["recipient"])
        text += f", number {serial}" if serial else f", number {UNRECORDED}"
    return text


def place_label(tree, file):
    if file.startswith("secrets/"):
        return f"files under the rule {code(readable_rule(rule_of(tree.rules, file)[0]))}"
    if file.startswith("vars/per-machine/"):
        return f"the secrets of {file.split('/')[2]}"
    if file.startswith("vars/shared/"):
        return "secrets several hosts or people share"
    return "keys and tokens kept in `sops/secrets`"


def opens_text(tree, name):
    recipient = tree.keys[name]["recipient"]
    opened = tree.opened_by(recipient)
    copies = recipient in tree.facts["backupRecipients"]
    if not opened:
        text = "nothing"
    elif len(opened) == len(tree.files):
        users = {d.parent.name for d in tree.root.glob("sops/users/*/key.json") if recipient in key_json(d)}
        ways = []
        for group, members in tree.groups.items():
            named = sum(("groups", group) in links_beside(tree.root, f) for f in opened if not f.startswith("secrets/"))
            if named and members & {("users", u) for u in users}:
                ways.append(f"the group {code(group)} ({files_text(named)})")
        ruled = sum(f.startswith("secrets/") for f in opened)
        ways.append(f"the rules of `.sops.yaml` ({files_text(ruled)})")
        text = "**everything**, through " + listed(ways)
    else:
        counts = Counter(place_label(tree, f) for f in opened)
        text = "; ".join(f"{label} ({count})" for label, count in counts.items())
        for entry, unlocked in sorted(tree.facts["unlocks"].items()):
            files = files_of(entry, opened)
            if files:
                text += f"; and through {code(files[0])}, which holds that key, all that {listed(map(code, unlocked))} opens"
    if copies:
        text += "; and the nightly off-host copies of Kanidm and Rauthy"
    return text, str(len(opened))


def opening_rows(tree):
    def rank(name):
        return min(ROLES.index(r) for r in tree.keys[name]["roles"]), name

    return [
        [code(name), tree.keys[name]["holder"], kind_of(tree, name), *opens_text(tree, name)]
        for name in sorted(tree.keys, key=rank)
    ]


def reach_text(lines):
    """Where login lines admit a key; hosts with the same accounts together."""
    accounts = {}
    for line in lines:
        accounts.setdefault(line["host"], set()).add(line["account"])
    hosts = {}
    for host, names in sorted(accounts.items()):
        hosts.setdefault(tuple(sorted(names, key=lambda n: (n != "root", n))), []).append(host)
    return listed(f"as {listed(names)} on {listed(where)}" for names, where in sorted(hosts.items()))


def machines_holding(tree, entries):
    machines = {n for n, k in tree.keys.items() if "machine" in k["roles"]}
    held = set()
    for entry in entries:
        held |= machines & set(tree.readers_of(entry))
    return listed(sorted(held))


def does_text(tree, key):
    body = body_of(key["key"])
    logins = [line for line in tree.facts["logins"] if body_of(line["line"]) == body]
    does = []
    if key["use"] == "commits":
        does.append(f"signs {key['holder']}'s commits")
    if body in {body_of(s) for s in tree.facts["releaseSigners"]}:
        does.append("signs releases to the servers")
    free = [line for line in logins if 'command="' not in line["line"]]
    if free:
        does.append("logs in " + reach_text(free))
    if any("--steering" in line["line"] for line in logins):
        does.append("ends holds on deploys at the fleet deployer")
    elif len(logins) > len(free):
        does.append("asks the fleet deployer for a deploy, and nothing else there")
    terminals = [line for line in tree.facts["terminals"] if body_of(line["line"]) == body]
    if terminals:
        does.append("opens Tern terminal sessions " + reach_text(terminals))
    return "; ".join(does) or "nothing the repository declares"


def signing_rows(tree):
    bodies = {body_of(key["key"]) for key in tree.facts["publicKeys"]}
    for line in tree.facts["logins"] + tree.facts["terminals"]:
        if body_of(line["line"]) not in bodies:
            raise SystemExit(f"key-table: {line['account']} on {line['host']} admits a key that keyTable.publicKeys does not name")
    rows = []
    for key in tree.facts["publicKeys"]:
        if key["entries"]:
            kind = "file on " + machines_holding(tree, key["entries"])
        elif key["place"] is None:
            kind = UNRECORDED
        else:
            kind = PLACES[key["place"]]
            if kind == HARDWARE:
                kind += f", number {UNRECORDED}"
        rows.append([key["name"], key["holder"], kind, does_text(tree, key), code(fingerprint(key["key"]))])
    return rows


def desktop_rows(tree):
    rows = []
    for desktop in tree.facts["desktops"]:
        for line in (tree.root / desktop["file"]).read_text().split():
            account, *credentials = line.split(":")
            rows += [
                [f"Desktop key {n}", desktop["holders"][account], f"{HARDWARE}, number {UNRECORDED}", desktop["use"]]
                for n, _ in enumerate(credentials, 1)
            ]
    return rows


def disk_rows(tree):
    """The keys of one disk; the runbook alone records its hardware keys."""
    disk = tree.facts["disk"]
    does = f"unlocks the disk of {disk['host']}"
    serials = re.findall(r"keyslot \d holds YubiKey-\w, serial `(\d+)`", (tree.root / RUNBOOK).read_text())
    if not serials:
        raise SystemExit(f"key-table: {RUNBOOK} no longer says which hardware key holds which keyslot")
    rows = [[f"Disk key {serial}", disk["holder"], f"{HARDWARE}, number {serial}", does] for serial in serials]
    readers = listed(map(code, tree.readers_of(disk["passphrase"])))
    return [*rows, ["Disk passphrase", disk["holder"], f"generated secret that {readers} open", does]]


def page(tree):
    copies = listed(code(tree.names[r]) for r in tree.facts["backupRecipients"])
    dumps = listed(map(code, tree.readers_of(tree.facts["backupPassword"])))
    return f"""# Keys and what they open

This page lists every key the repository records, who holds it and what it opens.
It is made anew by `just secrets keys`; it is not committed, because it is derived and would go stale.
To add, replace or end a key, follow "Changing recipients and rotating keys" in `packages/docs/src/content/docs/guides/secrets-management.md`.

## Keys that open secrets

The repository holds {len(tree.files)} encrypted files.
Machines that are switched off are listed too, because their keys still open files.
A key that no longer opens a current file still opens the earlier revisions that named it; the registry in `modules/lib/secret-rotation/` lists those keys.
`crs58` and `cameron` are two account names of one person, who is listed as cameron.

{table(["Key", "Holder", "Kind", "What it opens", "Files"], opening_rows(tree))}

The nightly off-host copies of the sign-in servers Kanidm and Rauthy can be opened by {copies} alone.
The copies of the PostgreSQL databases beside them can be opened by whoever opens the backup's password: {dumps}.
"Who can read the copies" in `packages/docs/src/content/docs/development/operations/postgresql-backup.md` says what is in them.

## Keys that sign or sign in

None of these keys opens a secret file, though one hardware key can hold keys of both kinds.
A key kept as a file on named machines is itself a secret file of the repository, so the keys above that open everything open it too.
"{UNRECORDED[0].upper() + UNRECORDED[1:]}" means that the repository has the public half but does not say where the private half is kept, or which hardware key holds it.

{table(["Key", "Holder", "Kind", "What it does", "Fingerprint"], signing_rows(tree))}

These keys have no SSH fingerprint:

{table(["Key", "Holder", "Kind", "What it does"], desktop_rows(tree) + disk_rows(tree))}

Which hardware keys unlock the disk comes from `{RUNBOOK}`, written by hand; the disk's own header decides.
The Macs' disks are encrypted with FileVault, and who can unlock them is not recorded here.

Passkeys for the sign-in servers Kanidm and Rauthy are recorded only in those servers, each under the name given at its registration, which is the key's number.
Keys by which machines and services identify themselves, such as SSH host keys and access tokens, are not listed.
"""


def main():
    if len(sys.argv) != 2 or not Path(".sops.yaml").is_file():
        raise SystemExit("usage: key-table <file>, from the repository root")
    out = Path(sys.argv[1])
    out.parent.mkdir(parents=True, exist_ok=True)
    facts = subprocess.run(["nix", "eval", "--json", ".#lib.keyTable"], check=True, stdout=subprocess.PIPE).stdout
    out.write_text(page(Tree(Path("."), json.loads(facts))))
    print(f"key-table: wrote {out}")


if __name__ == "__main__":
    main()
