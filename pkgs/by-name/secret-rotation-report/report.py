"""Report which managed secrets are due, which questions are open, and why.

The registry comes in as JSON (the evaluated `.#secretRotation`); the tree
supplies what the registry cannot hold: git history for the date a value was
last replaced, and sops metadata for its readers. Nothing is decrypted and no
key is read, so a person with no access to any secret gets the same answer.

The date of a value (D4 of the change track-secret-rotation):
- with a committed public half, the author date of the commit that put the
  current public half in the tree;
- otherwise the sops `lastmodified` of the earliest revision, following
  renames, whose ciphertext of the value equals the current one. The walk goes
  past a revision that re-encrypted every value of a file holding several,
  whether or not its recipients changed (a data-key renewal, not a
  replacement). It also goes past a revision a dated batch lists in
  `reencryptions` that changed every value of the file and left it no reader
  of a type the batch retires;
- for a generator, the oldest date of its secret files;
- without git history, the file's current `lastmodified`, and the report
  says the dates are file-level.

A reader removed since the value's current ciphertext appeared makes it due,
unless its key is in `destroyedReaders` or it is of a retired type and left in
a listed re-encryption. In a single-value file a changed ciphertext may be
only a re-encryption, so the readers of the revision before it count as
having held the value.
"""

import argparse
import datetime
import inspect
import json
import os
import re
import shlex
import socket
import sqlite3
import subprocess
import sys
from pathlib import Path

import yaml

PREFIX_TYPES = (("age1tagpq1", "mlkem768-p256-tag"), ("age1pq1", "mlkem768-x25519"))
CERT_MARK = "-----BEGIN CERTIFICATE-----"


def parse_date(text):
    return datetime.date.fromisoformat(text[:10])


def iso(day):
    return day.isoformat() if day else None


class Tree:
    def __init__(self, root):
        self.root = Path(root)
        self.history = self._git("rev-parse", "--is-inside-work-tree", check=False) == "true"
        self._docs = {}
        self._logs = {}
        self._added = {}

    def _git(self, *args, check=True):
        result = subprocess.run(
            ["git", "-C", str(self.root), *args],
            capture_output=True,
            text=True,
        )
        if check and result.returncode != 0:
            raise RuntimeError(f"git {' '.join(args)}: {result.stderr.strip()}")
        return result.stdout.strip()

    def log(self, path):
        """(sha, author date, path at that revision), newest first, following renames."""
        if not self.history:
            return []
        if path not in self._logs:
            out = self._git("log", "--follow", "--name-only", "--format=%x00%H %aI", "--", path)
            revisions = []
            for block in out.split("\x00")[1:]:
                lines = [line for line in block.splitlines() if line.strip()]
                sha, date = lines[0].split(" ", 1)
                revisions.append((sha, parse_date(date), lines[-1] if len(lines) > 1 else path))
            self._logs[path] = revisions
        return self._logs[path]

    def doc(self, sha, path):
        """The parsed sops file at a revision; sha None is the working tree."""
        key = (sha, path)
        if key not in self._docs:
            if sha is None:
                file = self.root / path
                text = file.read_text() if file.is_file() else None
            else:
                result = subprocess.run(
                    ["git", "-C", str(self.root), "show", f"{sha}:{path}"],
                    capture_output=True,
                    text=True,
                )
                text = result.stdout if result.returncode == 0 else None
            self._docs[key] = parse_sops(text) if text is not None else None
        return self._docs[key]

    def first_added(self, needle, *paths):
        """(sha, author date) of the oldest commit that added `needle` under `paths`."""
        if not self.history:
            return None
        key = (needle, paths)
        if key not in self._added:
            args = ["log", "--reverse", "--format=%H %aI", "-S", needle, "--", *paths]
            out = self._git(*args)
            if out:
                sha, date = out.splitlines()[0].split(" ", 1)
                self._added[key] = (sha, parse_date(date))
            else:
                self._added[key] = None
        return self._added[key]

    def last_change(self, path):
        if not self.history:
            return None
        out = self._git("log", "-1", "--format=%H %aI", "--", path)
        if not out:
            return None
        sha, date = out.split(" ", 1)
        return sha, parse_date(date)


def parse_sops(text):
    try:
        document = json.loads(text)
    except json.JSONDecodeError:
        document = yaml.safe_load(text) or {}
    if not isinstance(document, dict):
        return None
    meta = document.get("sops") or {}
    values = {}

    def walk(node, prefix):
        if isinstance(node, dict):
            for k, v in node.items():
                walk(v, prefix + (str(k),))
        elif isinstance(node, list):
            for i, v in enumerate(node):
                walk(v, prefix + (str(i),))
        elif isinstance(node, str) and node.startswith("ENC["):
            # The whole ENC[...] string is the value's ciphertext: sops keeps a
            # value's iv when it renews the data key, so the data of a value a
            # few bytes long can coincide across a renewal while its tag differs.
            values["/".join(prefix)] = node

    walk({k: v for k, v in document.items() if k != "sops"}, ())
    recipients = frozenset(a["recipient"] for a in meta.get("age") or [] if "recipient" in a)
    modified = meta.get("lastmodified")
    return {
        "values": values,
        "recipients": recipients,
        "lastmodified": parse_date(modified) if modified else None,
    }


def leaves_under(doc, path):
    return {k: v for k, v in doc["values"].items() if k == path or k.startswith(path + "/")}


def renewal(newer, older):
    """A data-key renewal: every value of a file holding several was
    re-encrypted. A renewal changes no value, while replacing every value of
    a file in one commit is rare, so the walk takes such a revision as a
    renewal whether or not its readers changed."""
    shared = set(newer["values"]) & set(older["values"])
    if len(shared) < 2:
        return False
    return all(newer["values"][k] != older["values"][k] for k in shared)


def every_value_changed(newer, older):
    keys = newer["values"].keys() & older["values"].keys()
    return bool(keys) and all(newer["values"][k] != older["values"][k] for k in keys)


def reencrypted(newer, older, retired, typer):
    """A listed re-encryption holds for a file when it changed every value's
    ciphertext and left the file no reader of a type its batch retires."""
    return every_value_changed(newer, older) and not any(typer(r) in retired for r in newer["recipients"])


def declared_reencryptions(registry):
    """Each commit a dated batch lists in `reencryptions`, with the reader
    types the batches listing it retire."""
    declared = {}
    for batch in registry.get("datedBatches", {}).values():
        for sha in batch.get("reencryptions", []):
            declared.setdefault(sha, set()).update(batch["retiresReaderTypes"])
    return declared


UNCERTAIN = "replaced or only re-encrypted, not distinguishable from history"


def date_of_ciphertext(tree, path, leaf, declared=None, typer=None, replaced_in=None):
    """The walk for one value of one file. `declared` maps a listed
    re-encryption commit to the reader types its batches retire, and `typer`
    types a recipient. `replaced_in` is the commit the tree records as the
    value's replacement through a committed public half, if any. Returns a
    dict with `date`, `commit`, `readers`, `held`, `removed`, `exempt`,
    `removedAt`, `uncertain` and `basis`, or None when the file or the value
    is missing. `held` is every reader since the current ciphertext appeared,
    and in a single-value file whose ciphertext change is not that recorded
    replacement, the readers before the change too. Of the readers in `held`
    that are not readers now, `removed` holds those that make the value due,
    and `exempt` those a listed re-encryption removed."""
    declared = declared or {}
    current = tree.doc(None, path)
    if current is None:
        return None
    mine = leaves_under(current, leaf)
    if not mine:
        return None
    if not tree.history:
        return {
            "date": current["lastmodified"],
            "commit": None,
            "readers": current["recipients"],
            "held": current["recipients"],
            "removed": frozenset(),
            "exempt": frozenset(),
            "removedAt": {},
            "uncertain": None,
            "basis": "file lastmodified, no git history",
        }
    log = tree.log(path)
    dates = {sha: date for sha, date, _ in log}
    states = [(None, current)] + [(sha, tree.doc(sha, at)) for sha, _, at in log]
    cipher = mine
    earliest = 0
    changed_before = False
    passed = {}
    for i in range(1, len(states)):
        doc = states[i][1]
        if doc is None:
            break
        theirs = leaves_under(doc, leaf)
        if not theirs:
            break
        if theirs == cipher:
            earliest = i
            continue
        newer_sha, newer = states[i - 1]
        retired = declared.get(newer_sha)
        if retired is not None and reencrypted(newer, doc, retired, typer):
            passed[newer_sha] = retired
            cipher = theirs
            earliest = i
            continue
        if renewal(newer, doc):
            cipher = theirs
            earliest = i
            continue
        changed_before = True
        break
    sha, doc = states[earliest]
    recorded = replaced_in is not None and sha == replaced_in
    before = 1 if changed_before and len(current["values"]) == 1 and not recorded else 0
    holding = states[: earliest + 1 + before]
    held = frozenset().union(*(s[1]["recipients"] for s in holding))
    removed = set()
    exempt = set()
    removed_at = {}
    for recipient in held - current["recipients"]:
        j = next(i for i in range(1, len(holding)) if recipient in holding[i][1]["recipients"])
        left = states[j - 1][0]
        removed_at[recipient] = (left, dates.get(left))
        if left in passed and typer(recipient) in passed[left]:
            exempt.add(recipient)
        else:
            removed.add(recipient)
    return {
        "date": doc["lastmodified"],
        "commit": sha,
        "readers": current["recipients"],
        "held": held,
        "removed": frozenset(removed),
        "exempt": frozenset(exempt),
        "removedAt": removed_at,
        "uncertain": UNCERTAIN if changed_before and len(current["values"]) == 1 else None,
        "basis": "sops lastmodified of the earliest revision carrying this ciphertext"
        if sha
        else "sops lastmodified of the uncommitted file",
    }


def instances(tree, select):
    """(label suffix, hosts, directory) for each copy of a vars generator or
    generator file: one per machine under per-machine/, one under shared/."""
    generator, _, file = select.partition("/")
    found = []
    per_machine = tree.root / "vars" / "per-machine"
    if per_machine.is_dir():
        for host_dir in sorted(per_machine.iterdir()):
            target = host_dir / generator
            if target.is_dir():
                found.append((f"@{host_dir.name}", [host_dir.name], target))
    shared = tree.root / "vars" / "shared" / generator
    if shared.is_dir():
        found.append(("", None, shared))
    return [(suffix, hosts, directory, file or None) for suffix, hosts, directory in found]


def vars_files(directory, file):
    names = [file] if file else sorted(p.name for p in directory.iterdir() if p.is_dir())
    secrets, publics, certificates = [], [], []
    for name in names:
        d = directory / name
        if (d / "secret").is_file():
            secrets.append(d / "secret")
        if (d / "value").is_file():
            text = (d / "value").read_text(errors="replace")
            if CERT_MARK in text:
                certificates.append(d / "value")
            if name.endswith(".pub") or CERT_MARK in text:
                publics.append(d / "value")
    return secrets, publics, certificates


def certificate_expiry(path):
    result = subprocess.run(
        ["openssl", "x509", "-noout", "-enddate", "-in", str(path)],
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        return None
    stamp = result.stdout.strip().split("=", 1)[1]
    return datetime.datetime.strptime(stamp, "%b %d %H:%M:%S %Y %Z").date()


def oldest(results):
    dated = [r for r in results if r and r["date"]]
    return min(dated, key=lambda r: r["date"]) if dated else None


def merge(results):
    real = [r for r in results if r]
    first = oldest(real)
    return {
        "date": first["date"] if first else None,
        "commit": first["commit"] if first else None,
        "basis": first["basis"] if first else None,
        "uncertain": first.get("uncertain") if first else None,
        "readers": frozenset().union(*(r["readers"] for r in real)) if real else frozenset(),
        "held": frozenset().union(*(r["held"] for r in real)) if real else frozenset(),
        "removed": frozenset().union(*(r["removed"] for r in real)) if real else frozenset(),
        "exempt": frozenset().union(*(r["exempt"] for r in real)) if real else frozenset(),
        "removedAt": {k: v for r in real for k, v in r.get("removedAt", {}).items()},
    }


def public_half(tree, rel_paths):
    """The newest last change among committed public halves."""
    changes = [c for c in (tree.last_change(p) for p in rel_paths) if c]
    if not changes:
        return None
    sha, date = max(changes, key=lambda c: c[1])
    return {"date": date, "commit": sha, "uncertain": None, "basis": "last change of the committed public half"}


# Where the public half of a reader key is committed.
PUBLIC_HALVES = (".sops.yaml", "sops/users", "sops/machines", "modules/lib")


def recipient_added(tree, recipient):
    added = tree.first_added(recipient, *PUBLIC_HALVES)
    if not added:
        return None
    sha, date = added
    return {
        "date": date,
        "commit": sha,
        "uncertain": None,
        "basis": "commit that put the reader key's public half in the tree",
    }


DARWIN_HOST_KEYS = "modules/lib/darwin-host-keys.nix"


def darwin_host_key(tree, host):
    file = tree.root / DARWIN_HOST_KEYS
    if not file.is_file():
        return None
    match = re.search(rf'\b{re.escape(host)} = "([^"]+)"', file.read_text())
    if not match:
        return None
    added = tree.first_added(match.group(1), DARWIN_HOST_KEYS)
    if not added:
        return None
    sha, date = added
    return {
        "date": date,
        "commit": sha,
        "uncertain": None,
        "basis": f"commit that pinned the host key in {DARWIN_HOST_KEYS}",
    }


def values_of(tree, registry, entry_id, entry, github, grants=None):
    """Every value an entry describes, each with its date evidence."""
    rel = lambda p: p.relative_to(tree.root).as_posix()  # noqa: E731
    store = entry["store"]
    select = entry["select"]
    unlocked = [registry["readerKeys"][k]["recipient"] for k in entry.get("unlocks", [])]
    declared = declared_reencryptions(registry)

    def walk(path, leaf, replaced_in=None):
        return date_of_ciphertext(tree, path, leaf, declared, lambda r: reader_type(registry, r), replaced_in)

    out = []
    if store == "vars":
        for suffix, hosts, directory, file in instances(tree, select):
            secrets, publics, certificates = vars_files(directory, file)
            public = public_half(tree, [rel(p) for p in publics]) if publics else None
            replaced_in = public["commit"] if public else None
            dated = merge([walk(rel(s), "data", replaced_in) for s in secrets])
            if public:
                dated.update(public)
            if hosts is None:
                hosts = registry.get("resolved", {}).get(entry_id, {}).get("hosts") or []
            expiries = [e for e in (certificate_expiry(c) for c in certificates) if e]
            out.append(
                {
                    "id": f"{entry_id}{suffix}",
                    "hosts": sorted(hosts),
                    "files": [rel(s) for s in secrets],
                    "expires": iso(min(expiries)) if expiries else None,
                    **dated,
                }
            )
        return out
    added = (recipient_added(tree, unlocked[0]) or {}) if unlocked else {}
    if store == "clan-secret":
        path = f"sops/secrets/{select}/secret"
        dated = walk(path, "data", added.get("commit")) or merge([])
        dated.update(added)
        return [{"id": entry_id, "hosts": [], "files": [path], "expires": None, **dated}]
    if store == "legacy":
        path, _, leaf = select.partition("#")
        dated = walk(path, leaf, added.get("commit")) or merge([])
        dated.update(added)
        return [{"id": entry_id, "hosts": [], "files": [path], "expires": None, **dated}]
    # outside: no ciphertext here; a committed public half, GitHub or the
    # grant's own database dates it
    dated = merge([])
    host_key = re.fullmatch(r"outside:ssh-host-key-(.+)", entry_id)
    if unlocked:
        dated.update(recipient_added(tree, unlocked[0]) or {})
    elif host_key:
        dated.update(darwin_host_key(tree, host_key.group(1)) or {})
    action = re.fullmatch(r"outside:actions-(.+)", entry_id)
    if action:
        if github is None:
            dated["unknown"] = "a GitHub Actions secret: its date is not known without --github"
        elif action.group(1) in github:
            dated.update({"date": github[action.group(1)], "commit": None, "basis": "updatedAt from gh secret list"})
    probe = entry.get("probe")
    if probe:
        if grants is None:
            dated["unknown"] = "an omp grant: its sign-in time is not known without --omp-grants"
        else:
            interval = registry["classes"][entry["class"]].get("intervalDays")
            dated.update(grant_date(grants, probe, interval))
    if not dated.get("date") and "unknown" not in dated:
        dated["unknown"] = "stored outside the repository with no committed public half"
    return [{"id": entry_id, "hosts": [], "files": [], "expires": None, **dated}]


class GrantUnreadable(Exception):
    """The grant's host or database could not be read; the message says what failed."""


GRANT_PROVIDER = "google-ai-ultra"


def grant_fields(database, provider):
    """The sign-in and disable fields of each row of `provider` in an omp
    agent.db, never its tokens or keys. Runs in the report and, sent as
    source, on the database's host, so it uses only the standard library."""
    import json
    import sqlite3
    import urllib.parse

    db = sqlite3.connect("file:" + urllib.parse.quote(database) + "?mode=ro", uri=True)
    try:
        rows = db.execute(
            "SELECT data, salt, disabled_cause, updated_at FROM auth_credentials WHERE provider = ?",
            (provider,),
        ).fetchall()
    finally:
        db.close()
    out = []
    for data, salt, disabled_cause, updated_at in rows:
        row = {"sealed": salt is not None, "disabledCause": disabled_cause, "updatedAt": updated_at}
        if salt is None:
            try:
                fields = json.loads(data)
            except ValueError:
                fields = {}
            row["authorizedAt"] = fields.get("authorizedAt")
            row["refreshExpires"] = fields.get("refreshExpires")
        out.append(row)
    return out


def grant_script():
    """What the probe's python runs on another host: grant_fields, printed as JSON."""
    return inspect.getsource(grant_fields) + (
        "\nimport json, sys\nprint(json.dumps(grant_fields(sys.argv[1], sys.argv[2])))\n"
    )


def read_grants(probe):
    """grant_fields of the probe's database: in process on this host, else
    over ssh as root, with the probe's python run as the database's owner so
    that no file sqlite creates beside the database belongs to root."""
    host, database = probe["host"], probe["database"]
    if host == socket.gethostname().split(".")[0]:
        try:
            return grant_fields(database, GRANT_PROVIDER)
        except (sqlite3.Error, OSError) as error:
            raise GrantUnreadable(f"reading {database}: {error}") from error
    if not probe.get("python"):
        raise GrantUnreadable(f"{host} is another host and the probe names no python there")
    if not probe.get("user"):
        raise GrantUnreadable(f"{host} is another host and the probe names no user to read the database as")
    script = grant_script()
    command = shlex.join(
        ["/run/current-system/sw/bin/runuser", "-u", probe["user"], "--", probe["python"], "-", database, GRANT_PROVIDER]
    )
    try:
        result = subprocess.run(
            ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", f"root@{host}.{os.environ['FLEET_DOMAIN']}", command],
            input=script,
            capture_output=True,
            text=True,
            timeout=60,
        )
    except (OSError, subprocess.TimeoutExpired) as error:
        raise GrantUnreadable(f"ssh to {host}: {error}") from error
    if result.returncode != 0:
        lines = result.stderr.strip().splitlines()
        raise GrantUnreadable(f"ssh to {host}: {lines[-1] if lines else f'exit {result.returncode}'}")
    try:
        return json.loads(result.stdout)
    except ValueError as error:
        raise GrantUnreadable(f"{probe['python']} on {host} printed no JSON: {error}") from error


def from_millis(ms):
    return datetime.datetime.fromtimestamp(ms / 1000, datetime.timezone.utc).date()


def grant_date(grants, probe, interval):
    """The date and expiry of the probe's grant from its latest sign-in, or
    why they are not known. A grant whose latest row omp disabled has ended:
    it expires when it was disabled, or a sign-in's interval after it began
    if that is sooner."""
    where = f"{probe['database']} on {probe['host']}"
    try:
        rows = grants(probe)
    except GrantUnreadable as error:
        return {"unknown": f"the grant could not be read: {error}"}
    if not rows:
        return {"unknown": f"no {GRANT_PROVIDER} row in {where}"}
    latest = max(rows, key=lambda r: (r.get("updatedAt") or 0, r.get("authorizedAt") or 0))
    if latest.get("disabledCause"):
        disabled = datetime.datetime.fromtimestamp(latest["updatedAt"], datetime.timezone.utc).date()
        signed_in = from_millis(latest["authorizedAt"]) if latest.get("authorizedAt") else None
        expires = disabled
        if signed_in and signed_in + datetime.timedelta(days=interval) < expires:
            expires = signed_in + datetime.timedelta(days=interval)
        return {
            "date": signed_in,
            "commit": None,
            "basis": f"authorizedAt in {where}" if signed_in else None,
            "expires": iso(expires),
            "ended": f"omp disabled the grant on {disabled.isoformat()}: {latest['disabledCause']}",
        }
    live = [r for r in rows if not r.get("disabledCause")]
    readable = [r for r in live if not r["sealed"] and r.get("authorizedAt")]
    if not readable:
        if any(r["sealed"] for r in live):
            return {"unknown": f"the grant's row in {where} is encrypted, so its sign-in time cannot be read"}
        return {"unknown": f"no live {GRANT_PROVIDER} row with authorizedAt in {where}"}
    latest = max(readable, key=lambda r: r["authorizedAt"])
    signed_in = from_millis(latest["authorizedAt"])
    if latest.get("refreshExpires"):
        expires = from_millis(latest["refreshExpires"])
    else:
        expires = signed_in + datetime.timedelta(days=interval)
    return {
        "date": signed_in,
        "commit": None,
        "basis": f"authorizedAt in {where}",
        "expires": iso(expires),
    }


def reader_type(registry, recipient):
    for name, key in registry["readerKeys"].items():
        if key["recipient"] == recipient:
            return key["type"]
    for prefix, kind in PREFIX_TYPES:
        if recipient.startswith(prefix):
            return kind
    return "x25519"


def types_of(registry, recipients):
    return sorted({reader_type(registry, r) for r in recipients})


def classify(value, entry, cls, destroyed, as_of):
    """Where a value belongs: never, due, unknown, event-only or later.
    Returns (section, due date or "now", reasons)."""
    if cls.get("neverReplaced"):
        return "never", None, []
    removed = sorted(set(value.get("removed", ())) - set(destroyed))
    held_by_removed = bool(removed) and "reader-removed" in cls.get("triggers", [])
    reasons = []
    due = None
    last = value.get("date")
    if isinstance(last, str):
        last = parse_date(last)
    interval = cls.get("intervalDays")
    if last and interval:
        by_interval = last + datetime.timedelta(days=interval)
        due = by_interval
        if by_interval <= as_of:
            reasons.append(f"{interval} d since {last.isoformat()}")
    lead = cls.get("expiryLeadDays")
    expires = value.get("expires")
    if lead and expires:
        by_expiry = parse_date(expires) - datetime.timedelta(days=lead)
        if due is None or by_expiry < due:
            due = by_expiry
        if by_expiry <= as_of:
            reasons.append(value.get("ended") or f"expires {expires}, {lead} d lead")
    ends = entry.get("ends")
    if ends not in (None, "never", "unknown"):
        by_end = parse_date(ends)
        if due is None or by_end < due:
            due = by_end
        if by_end <= as_of:
            reasons.append(f"its issuer ends it on {ends}")
    if due is not None and due <= as_of:
        if held_by_removed:
            reasons.insert(0, "readable by a reader that was removed since")
        return "due", due, reasons
    if held_by_removed:
        return "due", "now", ["readable by a reader that was removed since"]
    if last is None and (interval or lead):
        return "unknown", None, [value.get("unknown") or "no date could be read"]
    if due is None:
        return "event", None, []
    return "later", due, []


def removed_names(tree, registry, recipients, removed_at=None):
    """Today's reader key name, else the .sops.yaml anchor or the clan user or
    machine that named the key in history, with its key's start, else the key;
    each with the commit and date at which it left the file."""
    names = []
    for recipient in sorted(recipients):
        name = next(
            (n for n, k in registry["readerKeys"].items() if k["recipient"] == recipient),
            None,
        )
        if name is None and tree.history:
            short = f"{recipient[:12]}…"
            added = tree.first_added(recipient, ".sops.yaml")
            if added:
                text = tree._git("show", f"{added[0]}:.sops.yaml", check=False)
                match = re.search(rf"&([\w-]+)\s+{re.escape(recipient)}", text)
                if match:
                    name = f"&{match.group(1)} ({short})"
            if name is None:
                added = tree.first_added(recipient, "sops/users", "sops/machines")
                if added:
                    files = tree._git("show", "--name-only", "--format=", added[0], "--", "sops/users", "sops/machines")
                    for match in re.finditer(r"sops/(users|machines)/([^/]+)/key\.json", files):
                        held = tree._git("show", f"{added[0]}:{match.group(0)}", check=False)
                        if recipient in held:
                            kind = "user" if match.group(1) == "users" else "machine"
                            name = f"former {kind} key of {match.group(2)} ({short})"
                            break
        left = (removed_at or {}).get(recipient)
        if left:
            sha, date = left
            where = f"{sha[:12]} on {iso(date)}" if sha else "the uncommitted tree"
            name = f"{name or recipient} [left in {where}]"
        names.append(name or recipient)
    return names


# A generator others are derived from comes before them in its batch.
DEPENDS_ON = {
    "otel-cert": "otel-ca",
    "nix-grpc-cert": "nix-grpc-ca",
    "openssh-cert": "openssh-ca",
    "ntfy-alerter-env": "ntfy-alerter",
}


def generator_of(row):
    return row["select"].split("/", 1)[0] if row["store"] == "vars" else None


def dependency_rank(row):
    generator = generator_of(row)
    if generator in DEPENDS_ON.values():
        return 0
    return 2 if generator in DEPENDS_ON else 1


def sops_path(key):
    return json.dumps([int(p) if p.isdigit() else p for p in key.split("/")])


def steps(row):
    """The step template of the row's procedure, filled from the row."""
    procedure = row["procedure"]
    place = row["place"]
    host = row["hosts"][0] if row["hosts"] else "<machine>"
    regenerate = f"clan vars generate {host} --regenerate --generator {generator_of(row)}"
    issue = "Choose a new value." if place == "clan" else f"Issue a new value at {place}."
    if procedure == "regenerate":
        out = [f"$ {regenerate}"]
    elif procedure == "reissue-prompt":
        out = [issue, f"$ {regenerate}   (enter the new value at its prompt)"]
    elif procedure == "reissue-set":
        out = [issue, f"$ clan vars set {host} {row['select']}"]
    elif procedure == "reissue-clan-secret":
        out = [issue, f"$ clan secrets set {row['select']}"]
    elif procedure == "reissue-legacy":
        file, _, key = row["select"].partition("#")
        out = [issue, f"$ sops set {file} '{sops_path(key)}' '\"<new value>\"'"]
    elif procedure == "reissue-actions":
        out = [issue, f"$ gh secret set {row['id'].split('actions-', 1)[-1]}"]
    elif procedure == "rekey-reader":
        out = [
            "Make a new key in the key store and name it in .sops.yaml or sops/users; "
            "run sops updatekeys and sops rotate on its files; then rotate what the old key held."
        ]
    elif procedure == "regenerate-and-mirror":
        out = [f"$ {regenerate}", "Then put the new value into each copy in this batch."]
    elif procedure in ("ca-overlap", "signing-overlap"):
        out = ["Trust the new key beside the old one fleet-wide, then switch the signer, then drop the old key."]
        if row["store"] == "vars":
            out.append(f"$ {regenerate}")
    elif procedure == "event-only":
        out = ["Replace it now: an event made it due."]
    elif procedure == "relogin" and row["class"] == "device-bound-grant":
        out = [
            "Sign in again in the application that holds it, which stores the new value; "
            "the old grant ends by itself, so there is nothing to revoke."
        ]
    elif procedure == "relogin":
        out = [f"Revoke it at {place}, then sign in again in the application that holds it, which stores the new value."]
    else:
        out = ["No steps: its procedure is unrecorded (see Problems)."]
    interval = row.get("intervalDays")
    if (
        interval
        and procedure != "relogin"
        and (row["class"] == "forge-token" or (place == "cloudflare" and row["origin"] == "issued"))
    ):
        out.append(f"Set its expiry at the issuer to {interval + 30} days from issue.")
    if row["origin"] == "issued":
        out.append("If it is no longer used, revoke it at the issuer and delete it and its entry instead.")
    if row.get("ends"):
        out.append("Last, record the date the issuer ends the new value, or never, as `ends` of its entry and deploy magnetite, whose alerts keep the old date until then.")
    return out


def due_order(due):
    """A sort key that puts values due now first and undated ones last."""
    return "0000-00-00" if due == "now" else due or "9999-99-99"


def plan_batches(due, rows, registry):
    """Due values grouped by place, clan by host set, with each due value's
    copies and derived values pulled in; ordered overlap first, then dependencies."""
    batches = {}
    listed = set()

    def batch_of(row):
        hosts = tuple(row["hosts"]) if row["place"] == "clan" else ()
        key = (row["place"] or "unrecorded", hosts)
        if key not in batches:
            place = registry["places"].get(row["place"] or "", {})
            batches[key] = {
                "place": key[0],
                "description": place.get("description"),
                "url": place.get("url"),
                "account": place.get("account"),
                "hosts": list(hosts),
                "entries": [],
            }
        return batches[key]

    for row in due:
        batch_of(row)["entries"].append({**row, "pulledBy": None})
        listed.add(row["id"])
    for row in due:
        derived = [f"vars:{d}" for d, source in DEPENDS_ON.items() if source == generator_of(row)]
        for other in row["mirrors"] + derived:
            for pulled in rows.get(other, []):
                if pulled["id"] not in listed:
                    why = "copy of" if other in row["mirrors"] else "derived from"
                    batch_of(row)["entries"].append({**pulled, "pulledBy": f"{why} {row['id']}"})
                    listed.add(pulled["id"])
    out = []
    for batch in batches.values():
        batch["entries"].sort(
            key=lambda r: (not r["overlap"], dependency_rank(r), r["pulledBy"] is not None, due_order(r["due"]), r["id"])
        )
        for entry in batch["entries"]:
            entry["steps"] = steps(entry)
            if entry["pulledBy"] and entry["pulledBy"].startswith("copy of"):
                source = entry["pulledBy"].removeprefix("copy of ")
                entry["steps"] = [f"Put the new value of {source} here; do not issue another."] + [
                    s for s in entry["steps"] if s.startswith("$")
                ]
        deploy = sorted(set(batch["hosts"]) | {h for e in batch["entries"] if e["store"] == "vars" for h in e["hosts"]})
        batch["update"] = f"clan machines update {' '.join(deploy)}" if deploy else None
        out.append(batch)
    out.sort(key=lambda b: (min(due_order(e["due"]) for e in b["entries"]), b["place"], b["hosts"]))
    return out


def custody(registry, rows):
    """For each reader key held in a file or a password manager, every entry
    one stolen copy opens, following `unlocks` transitively."""
    keys = registry["readerKeys"]
    values = [r for entry_rows in rows.values() for r in entry_rows]
    out = []
    for name, key in sorted(keys.items()):
        if not set(key["custody"]) & {"file", "password-manager"}:
            continue
        reached = {name}
        frontier = [name]
        opened = set()
        while frontier:
            recipient = keys[frontier.pop()]["recipient"]
            for value in values:
                if recipient in value["readers"] and value["entry"] not in opened:
                    opened.add(value["entry"])
                    for unlocked in registry["secrets"][value["entry"]].get("unlocks", []):
                        if unlocked not in reached:
                            reached.add(unlocked)
                            frontier.append(unlocked)
        out.append(
            {
                "key": name,
                "custody": key["custody"],
                "holder": key["holder"],
                "through": sorted(reached - {name}),
                "opens": sorted(opened),
            }
        )
    return out


def reader_types(registry, tree, rows):
    """The encrypted files grouped by the types of their current readers."""
    files = sorted({f for entry_rows in rows.values() for r in entry_rows for f in r["files"]})
    grouped = {}
    for file in files:
        doc = tree.doc(None, file)
        if doc is not None:
            types = tuple(sorted({reader_type(registry, r) for r in doc["recipients"]}))
            grouped.setdefault(types, []).append(file)
    return [{"types": list(types), "files": names} for types, names in sorted(grouped.items())]


def split_reencryptions(registry, tree, files):
    """Pairs of commits that look like one re-encryption split in two: the
    first only removed readers of a retired type from a file, the second then
    changed every value's ciphertext and no reader. Unlisted, the second
    reads as a replacement of a value the removed readers held, a false
    `replaced`."""
    retired = {t for batch in registry.get("datedBatches", {}).values() for t in batch["retiresReaderTypes"]}
    out = []
    for path in files:
        log = tree.log(path)
        docs = [tree.doc(sha, at) for sha, _, at in log]
        for k in range(len(log) - 2):
            second, first, before = docs[k], docs[k + 1], docs[k + 2]
            if second is None or first is None or before is None:
                continue
            dropped = before["recipients"] - first["recipients"]
            only_removed = (
                dropped
                and first["recipients"] <= before["recipients"]
                and first["values"] == before["values"]
                and all(reader_type(registry, r) in retired for r in dropped)
            )
            if only_removed and second["recipients"] == first["recipients"] and every_value_changed(second, first):
                out.append({"file": path, "removedIn": log[k + 1][0], "reencryptedIn": log[k][0]})
    return out


def encrypted_files(tree):
    """Every file under secrets/, and every vars and clan secret, with sops readers."""
    root = tree.root
    found = [p for p in (root / "secrets").rglob("*") if p.is_file() and not p.name.startswith(".")]
    for store in ("sops/secrets", "vars"):
        found += [p for p in (root / store).rglob("secret") if p.is_file()]
    return sorted(p.relative_to(root).as_posix() for p in found)


BATCH_CLASSES = ("still-classical", "re-encrypted", "replaced", "accepted", "not-secret", "no-ciphertext")
CIPHERTEXT_CLASSES = BATCH_CLASSES[:3]
RISKS = ("outside", "trust", "inside", "data")


def batch_progress(registry, tree, rows, name, mirror_rows):
    """Every live value of the batch's tree classified. The classes by reader
    are: the value's file still has a reader of a retired type, or none has but
    one held the value since its last change, or none ever has. The other
    classes are: the value's risk is accepted, or its risk is none, or it is
    held only outside the repository. An outside value with a copy in the
    repository takes the class of that copy. `destroyedReaders` does not
    enter: a classical reader's exposure is cleared only by a new value."""
    batch = registry["datedBatches"][name]
    retired = set(batch["retiresReaderTypes"])
    secrets = registry["secrets"]

    def ciphertext(row):
        if retired & set(row["readerTypes"]):
            return "still-classical"
        if retired & set(row["heldTypes"]):
            return "re-encrypted"
        return "replaced"

    values = {kind: [] for kind in BATCH_CLASSES}
    for entry_id, entry_rows in sorted(rows.items()):
        entry = secrets[entry_id]
        if entry.get("retired"):
            continue
        risk = entry.get("risk") or registry["classes"][entry["class"]]["risk"]
        for row in entry_rows:
            if risk == "accepted":
                kind = "accepted"
            elif risk == "none":
                kind = "not-secret"
            elif entry["store"] == "outside":
                copies = [r for m in entry.get("mirrors", []) if secrets[m]["store"] != "outside" for r in mirror_rows(m)]
                kind = min(map(ciphertext, copies), key=CIPHERTEXT_CLASSES.index) if copies else "no-ciphertext"
            else:
                kind = ciphertext(row)
            values[kind].append({"id": row["id"], "risk": risk, "place": row["place"] or "unrecorded"})
    grouped = {}
    for kind in CIPHERTEXT_CLASSES:
        by_risk = {}
        for risk in RISKS:
            by_place = {}
            for value in values[kind]:
                if value["risk"] == risk:
                    by_place.setdefault(value["place"], []).append(value["id"])
            if by_place:
                by_risk[risk] = dict(sorted(by_place.items()))
        grouped[kind] = by_risk
    names = {key["recipient"]: n for n, key in registry["readerKeys"].items()}
    classical = []
    for file in encrypted_files(tree):
        doc = tree.doc(None, file)
        if doc is None:
            continue
        left = sorted(names.get(r, r) for r in doc["recipients"] if reader_type(registry, r) in retired)
        if left:
            classical.append({"file": file, "readers": left})
    return {
        "name": name,
        "date": batch.get("date"),
        "counts": {kind: len(values[kind]) for kind in BATCH_CLASSES},
        "values": grouped,
        "accepted": [v["id"] for v in values["accepted"]],
        "noCiphertext": [v["id"] for v in values["no-ciphertext"]],
        "classicalFiles": classical,
    }


def build(registry, tree, as_of, place, github, with_custody=False, grants=None, batch=None):
    if batch is not None and batch not in registry.get("datedBatches", {}):
        raise SystemExit(f"--batch {batch}: no such dated batch; declared: {', '.join(registry.get('datedBatches', {}))}")
    classes = registry["classes"]
    destroyed = registry.get("destroyedReaders", [])
    sections = {"due": [], "unknown": [], "never": {}, "event": 0, "later": 0, "uncertain": 0}
    problems = []
    rows = {}
    for entry_id, entry in sorted(registry["secrets"].items()):
        if place and entry.get("place") != place:
            continue
        cls = classes[entry["class"]]
        if entry.get("procedure") == "unrecorded":
            problems.append(("procedure", entry_id, f"How is {entry_id} replaced?"))
        if entry.get("place") == "unrecorded":
            problems.append(("place", entry_id, f"Where is {entry_id} issued, and under which account?"))
        if entry.get("ends") == "unknown":
            problems.append(("ends", entry_id, f"On which date does its issuer end {entry_id}, or never?"))
        for value in values_of(tree, registry, entry_id, entry, github, grants):
            section, due, reasons = classify(value, entry, cls, destroyed, as_of)
            sections["uncertain"] += bool(value.get("uncertain"))
            row = {
                "id": value["id"],
                "entry": entry_id,
                "store": entry["store"],
                "select": entry["select"],
                "intervalDays": cls.get("intervalDays"),
                "class": entry["class"],
                "origin": entry.get("origin"),
                "place": entry.get("place"),
                "procedure": entry.get("procedure"),
                "overlap": entry.get("overlap", False),
                "mirrors": entry.get("mirrors", []),
                "ends": entry.get("ends"),
                "hosts": value.get("hosts", []),
                "last": iso(value.get("date")) if not isinstance(value.get("date"), str) else value["date"],
                "commit": value.get("commit"),
                "basis": value.get("basis"),
                "due": due if due == "now" else iso(due),
                "uncertain": value.get("uncertain"),
                "reasons": reasons,
                "removedReaders": removed_names(
                    tree, registry, set(value.get("removed", ())) - set(destroyed), value.get("removedAt")
                )
                if section == "due"
                else [],
                "readerTypes": types_of(registry, value.get("readers", ())),
                "heldTypes": types_of(registry, value.get("held", ())),
                "readers": sorted(value.get("readers", ())),
                "files": value.get("files", []),
            }
            rows.setdefault(entry_id, []).append(row)
            if section == "due":
                sections["due"].append(row)
            elif section == "unknown":
                sections["unknown"].append(row)
            elif section == "never":
                sections["never"][entry["class"]] = sections["never"].get(entry["class"], 0) + 1
            elif section == "event":
                sections["event"] += 1
            else:
                sections["later"] += 1
    if not place:
        for name, key in sorted(registry["readerKeys"].items()):
            if key["custody"] == ["unrecorded"]:
                problems.append(
                    ("custody", name, f"Where does {key['holder']} keep the private half of reader key {name}?")
                )
    for row in sections["unknown"]:
        problems.append(("date", row["id"], f"When was {row['id']} last replaced? ({row['reasons'][0]})"))
    sections["due"].sort(key=lambda r: (as_of.isoformat() if r["due"] == "now" else r["due"], r["place"] or "", r["id"]))

    def mirror_rows(entry_id):
        if entry_id in rows:
            return rows[entry_id]
        found = values_of(tree, registry, entry_id, registry["secrets"][entry_id], github, grants)
        return [
            {"readerTypes": types_of(registry, v.get("readers", ())), "heldTypes": types_of(registry, v.get("held", ()))}
            for v in found
        ]

    files = sorted({f for entry_rows in rows.values() for r in entry_rows for f in r["files"]})
    return {
        "asOf": as_of.isoformat(),
        "history": tree.history,
        "due": sections["due"],
        "problems": [{"kind": k, "subject": s, "question": q} for k, s, q in problems],
        "uncertainDates": sections["uncertain"],
        "neverDue": sections["never"],
        "eventOnly": sections["event"],
        "notYetDue": sections["later"],
        "splitReencryptions": split_reencryptions(registry, tree, files) if tree.history else [],
        "batches": plan_batches(sections["due"], rows, registry),
        **(
            {"custody": custody(registry, rows), "readerTypes": reader_types(registry, tree, rows)}
            if with_custody
            else {}
        ),
        **({"batch": batch_progress(registry, tree, rows, batch, mirror_rows)} if batch else {}),
    }


PROBLEM_KINDS = {
    "custody": "Custody of a reader key is unrecorded",
    "place": "Place is unrecorded",
    "procedure": "Procedure is unrecorded",
    "date": "Date of the last replacement is not known",
    "ends": "Date the issuer ends the value is not known",
}


def render(report):
    out = []
    never = sum(report["neverDue"].values())
    out.append(f"Secret rotation report as of {report['asOf']}")
    if not report["history"]:
        out.append("No git history: every date is the file's own lastmodified, file-level, not per value.")
    out.append(
        f"Due: {len(report['due'])}. Problems: {len(report['problems'])}. "
        f"Never due: {never}. Due only on an event: {report['eventOnly']}. "
        f"Not yet due: {report['notYetDue']}."
    )
    out.append(
        "Dates: a commit that re-encrypted every value of a multi-value file is not a replacement; "
        f"in a single-value file history cannot tell a replacement from a re-encryption ({report['uncertainDates']} "
        "values are marked so); lastmodified is the encrypting client's clock; "
        "a rotation done only at the issuer is not seen."
    )
    if report["due"]:
        out.append("")
        out.append(f"== Due ({len(report['due'])}), soonest first")
        for row in report["due"]:
            last = row["last"] or "unknown"
            evidence = f" ({row['commit'][:12]})" if row["commit"] else ""
            out.append(f"{row['due']}  {row['id']}")
            out.append(
                f"    {row['class']}; place {row['place']}; procedure {row['procedure']}; "
                f"last replaced {last}{evidence}"
            )
            if row["uncertain"]:
                out.append(f"    that date: {row['uncertain']}")
            out.append(f"    because: {'; '.join(row['reasons'])}")
            if row["removedReaders"]:
                out.append(f"    removed readers: {', '.join(row['removedReaders'])}")
    if report["splitReencryptions"]:
        out.append("")
        out.append(f"== Warnings ({len(report['splitReencryptions'])}): a re-encryption split in two commits")
        for pair in report["splitReencryptions"]:
            out.append(
                f"{pair['file']}: {pair['removedIn'][:12]} only removed readers of a retired type and "
                f"{pair['reencryptedIn'][:12]} then renewed the data key; unless the pair is declared as a "
                "re-encryption, it is counted as a replacement and the value is dated wrongly"
            )
    if report["batches"]:
        out.append("")
        out.append(f"== Batches ({len(report['batches'])}): one sitting per place, soonest first")
        for batch in report["batches"]:
            where = batch["place"] + (f" on {', '.join(batch['hosts'])}" if batch["hosts"] else "")
            out.append(f"-- {where}")
            details = [d for d in (batch["description"], batch["url"]) if d]
            if batch["account"]:
                details.append(f"account {batch['account']}")
            if details:
                out.append(f"   {'; '.join(details)}")
            for entry in batch["entries"]:
                note = f"  ({entry['pulledBy']})" if entry["pulledBy"] else f"  (due {entry['due']})"
                out.append(f"   {entry['id']}{note}")
                out.extend(f"       {step}" for step in entry["steps"])
            if batch["update"]:
                out.append(f"   then: $ {batch['update']}")
    if report["problems"]:
        out.append("")
        out.append(f"== Problems ({len(report['problems'])}): questions to ask")
        for kind, title in PROBLEM_KINDS.items():
            rows = [p for p in report["problems"] if p["kind"] == kind]
            if rows:
                out.append(f"-- {title} ({len(rows)})")
                out.extend(f"    {p['question']}" for p in rows)
    out.append("")
    detail = ", ".join(f"{n} {c}" for c, n in sorted(report["neverDue"].items()))
    out.append(f"== Never due: {never}" + (f" ({detail})" if detail else ""))
    if "custody" in report:
        out.append("")
        out.append("== Custody, as declared: what one stolen copy of each key opens")
        for key in report["custody"]:
            through = f", and through {', '.join(key['through'])}" if key["through"] else ""
            out.append(
                f"-- {key['key']} ({' and '.join(key['custody'])}, held by {key['holder']}): "
                f"{len(key['opens'])} entries{through}"
            )
            out.extend(f"    {entry}" for entry in key["opens"])
        out.append("")
        out.append("== Reader types of the encrypted files")
        for group in report["readerTypes"]:
            out.append(f"-- {', '.join(group['types']) or 'no readers'}: {len(group['files'])} files")
    if "batch" in report:
        batch = report["batch"]
        out.append("")
        out.append(f"== Dated batch {batch['name']} (date {batch['date'] or 'not set'})")
        out.append("   " + ". ".join(f"{kind}: {n}" for kind, n in batch["counts"].items()) + ".")
        for kind, by_risk in batch["values"].items():
            for risk, by_place in by_risk.items():
                for where, ids in by_place.items():
                    out.append(f"-- {kind}, risk {risk}, place {where} ({len(ids)})")
                    out.extend(f"    {i}" for i in ids)
        for title, ids in (("accepted", batch["accepted"]), ("no repository ciphertext", batch["noCiphertext"])):
            if ids:
                out.append(f"-- {title} ({len(ids)})")
                out.extend(f"    {i}" for i in ids)
        out.append(f"-- files with a reader of a retired type ({len(batch['classicalFiles'])})")
        out.extend(f"    {f['file']}: {', '.join(f['readers'])}" for f in batch["classicalFiles"])
    return "\n".join(out) + "\n"


def github_dates():
    result = subprocess.run(
        ["gh", "secret", "list", "--json", "name,updatedAt"],
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        raise SystemExit(f"--github: gh secret list failed: {result.stderr.strip()}")
    return {s["name"]: parse_date(s["updatedAt"]) for s in json.loads(result.stdout)}


def main(argv=None):
    parser = argparse.ArgumentParser(prog="secret-rotation-report")
    parser.add_argument("--registry", required=True, help="the evaluated .#secretRotation as JSON")
    parser.add_argument("--tree", default=".", help="the checkout to read (default: the current directory)")
    parser.add_argument("--as-of", type=datetime.date.fromisoformat, default=datetime.date.today())
    parser.add_argument("--place", help="only entries rotated at this place")
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--github", action="store_true", help="date GitHub Actions secrets with gh secret list")
    parser.add_argument(
        "--omp-grants",
        action="store_true",
        help="date omp grants from the sign-in time in their agent.db, over ssh for another host",
    )
    parser.add_argument("--custody", action="store_true", help="list what one stolen copy of each reader key opens")
    parser.add_argument("--batch", help="classify every value by the progress of this dated batch")
    args = parser.parse_args(argv)
    registry = json.loads(Path(args.registry).read_text())
    github = github_dates() if args.github else None
    report = build(
        registry,
        Tree(args.tree),
        args.as_of,
        args.place,
        github,
        args.custody,
        read_grants if args.omp_grants else None,
        args.batch,
    )
    sys.stdout.write(json.dumps(report, indent=2) + "\n" if args.json else render(report))
    return 0


if __name__ == "__main__":
    sys.exit(main())
