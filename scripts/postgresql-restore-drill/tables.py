"""Row counts and checksums of PostgreSQL tables, from a pg_dump file or from
a running server, computed the same way, and their comparison; and the
comparison of two Kanidm backups; and what a copy of Rauthy holds.

  tables.py dump DIR            the nightly *.sql files in DIR, as JSON
  tables.py restored SOCKETDIR PSQL    a scratch server's databases, as JSON
  tables.py pick EXPECTED SNAPSHOTS    the snapshot of the expected night
  tables.py compare EXPECTED RESTORED FILESDIR
  tables.py bucket                     sums an S3 object listing on stdin
  tables.py pick-path SNAPSHOTS PATH   the newest snapshot holding PATH
  tables.py kanidm BACKUP AGAIN        two Kanidm backups' accounts
  tables.py rauthy COPY                a Rauthy copy, its keys on stdin

`dump` runs on magnetite too, fed over ssh on standard input: it opens the
dump files for reading, writes nothing and never contacts PostgreSQL. Its
output holds names, counts, sizes, times and checksums, no row.
`kanidm` and `rauthy` print counts only, no name and no credential.

A table's checksum is the sum, modulo 2^256, of the SHA-256 of each row in
COPY text form, so it does not depend on the order of the rows.
"""

import base64
import contextlib
import gzip
import hashlib
import json
import os
import re
import secrets
import sqlite3
import subprocess
import sys
import threading
from datetime import datetime, timezone

DATABASES = ["gitea", "gitea-mq", "matrix-synapse", "niks3", "nixbot", "omnigent"]
COPY = re.compile(rb"^COPY (.+?) \((.*)\) FROM stdin;$")
ROLE = re.compile(rb"^CREATE ROLE (.+);$")
MOD = 1 << 256


class Digest:
    def __init__(self):
        self.rows = 0
        self.total = 0

    def add(self, row):
        self.rows += 1
        self.total += int.from_bytes(hashlib.sha256(row).digest(), "big")

    def result(self):
        return [self.rows, f"{self.total % MOD:064x}"]


def plain(name):
    return name.replace('"', "")


def read_dump(path):
    before = os.stat(path)
    whole, tables, roles, current = hashlib.sha256(), {}, [], None
    with open(path, "rb") as dump:
        for line in dump:
            whole.update(line)
            row = line.rstrip(b"\n")
            if current is not None:
                if row == b"\\.":
                    current = None
                else:
                    current.add(row)
            elif match := COPY.match(row):
                current = tables[plain(match[1].decode())] = Digest()
            elif match := ROLE.match(row):
                roles.append(plain(match[1].decode()))
    after = os.stat(path)
    if (before.st_mtime_ns, before.st_size) != (after.st_mtime_ns, after.st_size):
        sys.exit(f"{path} changed while it was read; run this again")
    return {
        "size": before.st_size,
        "mtime": before.st_mtime,
        "sha256": whole.hexdigest(),
        "tables": {name: digest.result() for name, digest in sorted(tables.items())},
        "roles": sorted(roles),
    }


def dump(directory):
    files = {name: read_dump(f"{directory}/{name}.sql") for name in [*DATABASES, "globals"]}
    times = [entry["mtime"] for entry in files.values()]
    if max(times) - min(times) > 1800:
        sys.exit("the dump files are not all of one night; run this again after the nightly run")
    night = datetime.fromtimestamp(files["globals"]["mtime"], timezone.utc)
    json.dump(
        {"night": night.isoformat(timespec="seconds"), "directory": directory, "files": files},
        sys.stdout,
        indent=1,
    )


LIST = """
SELECT n.nspname, c.relname, format('%I.%I', n.nspname, c.relname),
       string_agg(quote_ident(a.attname), ', ' ORDER BY a.attnum)
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0
  AND NOT a.attisdropped AND a.attgenerated = ''
WHERE c.relkind = 'r' AND n.nspname <> 'information_schema' AND n.nspname !~ '^pg_'
  AND NOT EXISTS (SELECT FROM pg_depend d WHERE d.classid = 'pg_class'::regclass
                  AND d.objid = c.oid AND d.deptype = 'e')
GROUP BY 1, 2, 3 ORDER BY 1, 2
"""


def restored(socket, psql):
    env = dict(
        os.environ,
        PGOPTIONS="-c default_transaction_read_only=on -c timezone=UTC -c datestyle=ISO"
        " -c intervalstyle=postgres -c extra_float_digits=3",
        PGCLIENTENCODING="UTF8",
    )
    base = [psql, "-X", "-q", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-h", socket, "-U", "postgres"]

    def query(database, sql):
        run = subprocess.run(
            [*base, "-F", "\t", "-d", database, "-c", sql], env=env, check=True, capture_output=True, text=True
        )
        return [line.split("\t") for line in run.stdout.splitlines()]

    roles = [r[0] for r in query("postgres", "SELECT rolname FROM pg_roles WHERE rolname !~ '^pg_' ORDER BY 1")]
    names = [r[0] for r in query("postgres", "SELECT datname FROM pg_database WHERE NOT datistemplate AND datname <> 'postgres' ORDER BY 1")]
    databases = {}
    for database in names:
        listed = query(database, LIST)
        mark = secrets.token_hex(16)
        script = "".join(
            f"\\echo {mark}\nSELECT count(*) FROM {ident};\nCOPY {ident} ({columns}) TO STDOUT;\n"
            for _, _, ident, columns in listed
        )
        process = subprocess.Popen([*base, "-d", database], env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        # A thread feeds the script while the output is read, or both pipes
        # could fill and wait on each other.
        def feed():
            process.stdin.write(script.encode())
            process.stdin.close()

        threading.Thread(target=feed, daemon=True).start()
        tables, index, digest, count = {}, -1, None, None
        marker = mark.encode()

        def close():
            if digest is not None:
                schema, table = listed[index][:2]
                rows, checksum = digest.result()
                if rows != count:
                    sys.exit(f"{database}.{table}: count(*) and COPY disagree")
                tables[f"{schema}.{table}"] = [rows, checksum]

        for line in process.stdout:
            row = line.rstrip(b"\n")
            if row == marker:
                close()
                index, digest, count = index + 1, Digest(), None
            elif count is None:
                count = int(row)
            else:
                digest.add(row)
        close()
        if process.wait() != 0 or len(tables) != len(listed):
            sys.exit(f"{database}: the tables could not all be read")
        databases[database] = tables
    json.dump({"roles": roles, "databases": databases}, sys.stdout)


def pick(expected, snapshots):
    expected, snapshots = json.load(open(expected)), json.load(open(snapshots))
    written = expected["files"]["globals"]["mtime"]
    for snapshot in snapshots:
        taken = datetime.fromisoformat(snapshot["time"]).timestamp()
        if 0 <= taken - written <= 600:
            present = {os.path.basename(path) for path in snapshot["paths"]}
            missing = sorted({f"{name}.sql" for name in expected["files"]} - present)
            print(snapshot["id"], snapshot["time"][:19], ",".join(missing) or "-", len(snapshots))
            return
    sys.exit(f"none of the {len(snapshots)} snapshots was taken within 10 minutes after the dumps of {expected['night']}")


def pick_path(snapshots, path):
    holding = [s for s in json.load(open(snapshots)) if path in s["paths"]]
    if not holding:
        sys.exit(f"no snapshot holds {path}")
    newest = max(holding, key=lambda s: datetime.fromisoformat(s["time"]))
    print(newest["id"], newest["time"][:19])


def kanidm(backup, again):
    def entries(path):
        with gzip.open(path, "rt") as handle:
            found = [entry["ent"]["V3"]["attrs"] for entry in json.load(handle)["entries"]]
        # Each attribute is {type: values}, and a set's values have no order.
        return {json.dumps(e["uuid"]): {name: values(e, name) for name in e} for e in found}

    def values(entry, name):
        (held,) = entry[name].values()
        return sorted(json.dumps(v, sort_keys=True) for v in held) if isinstance(held, list) else held

    def of(all_entries, kind):
        return {
            uuid: entry
            for uuid, entry in all_entries.items()
            if json.dumps(kind) in entry["class"] and '"recycled"' not in entry["class"]
        }

    want, have = entries(backup), entries(again)
    failures = 0
    for kind, text in [("person", "people"), ("oauth2_resource_server", "OAuth2 clients"), ("group", "groups")]:
        expected, got = of(want, kind), of(have, kind)
        wrong = sum(expected.get(uuid) != got.get(uuid) for uuid in expected.keys() | got.keys())
        good = bool(expected) and not wrong
        failures += not good
        members = f" with {sum(len(e.get('member', [])) for e in got.values())} memberships" if kind == "group" else ""
        print(f"{'pass ' if good else 'FAIL '} Kanidm: {len(got)} {text}{members}, {len(expected)} in the copy; {wrong} differ")
    sys.exit(1 if failures else 0)


def rauthy(copy):
    # Not at the top: magnetite's Python, which runs `dump`, lacks it.
    from cryptography.exceptions import InvalidTag
    from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305

    keys = {name: base64.b64decode(key) for name, key in (line.split() for line in sys.stdin if line.strip())}

    def opens(sealed):
        # cryptr's value: version, algorithm, two bytes for the header's
        # length, two for a chunk size, the key's name; then nonce and text.
        length = int.from_bytes(sealed[2:4], "big")
        key = keys.get(sealed[6:length].decode(errors="replace"))
        try:
            return bool(key and ChaCha20Poly1305(key).decrypt(sealed[length : length + 12], sealed[length + 12 :], None))
        except InvalidTag:
            return False

    failures = 0

    def judge(good, text):
        nonlocal failures
        failures += not good
        print(("pass  " if good else "FAIL  ") + text)

    listed = os.path.join(os.path.dirname(copy), "deletions.txt")
    try:
        with contextlib.closing(sqlite3.connect(f"file:{copy}?mode=ro&immutable=1", uri=True)) as connection:
            whole = connection.execute("PRAGMA integrity_check").fetchone()[0] == "ok"
            (accounts,) = connection.execute("SELECT count(*) FROM users").fetchone()
            (holders, passkeys) = connection.execute("SELECT count(DISTINCT user_id), count(*) FROM passkeys").fetchone()
            signing = [row[0] for row in connection.execute("SELECT jwk FROM jwks")]
            clients = [row[0] for row in connection.execute("SELECT secret FROM clients WHERE secret IS NOT NULL")]
    except sqlite3.Error as error:
        judge(False, f"Rauthy: the copy cannot be read: {error}")
        sys.exit(1)
    judge(
        whole and accounts > 0 and os.path.isfile(listed),
        f"Rauthy: the copy is {'whole' if whole else 'damaged'} and holds {accounts} accounts;"
        f" the list of deletions is {'beside it' if os.path.isfile(listed) else 'missing'}",
    )
    opened = sum(map(opens, signing + clients))
    judge(
        bool(signing) and opened == len(signing + clients),
        f"Rauthy: the repository's key opens {opened} of {len(signing)} signing keys and {len(clients)} client secrets",
    )
    judge(passkeys > 0, f"Rauthy: {holders} accounts have {passkeys} passkeys")
    sys.exit(1 if failures else 0)


def compare(expected, restored_, directory):
    expected, got = json.load(open(expected)), json.load(open(restored_))
    failures = 0

    def judge(good, text):
        nonlocal failures
        failures += not good
        print(("pass  " if good else "FAIL  ") + text)

    for name, entry in expected["files"].items():
        path = f"{directory}/{name}.sql"
        if not os.path.exists(path):
            judge(False, f"{name}.sql: not in the restored files")
            continue
        with open(path, "rb") as handle:
            same = hashlib.file_digest(handle, "sha256").hexdigest() == entry["sha256"]
        judge(same, f"{name}.sql: SHA-256 {'equals' if same else 'differs from'} magnetite's file")
    roles = expected["files"]["globals"]["roles"]
    judge(set(roles) == set(got["roles"]), f"roles: {len(got['roles'])} restored, {len(roles)} expected")
    extra = sorted(set(got["databases"]) - set(DATABASES))
    judge(not extra, f"no unexpected database{': ' + ', '.join(extra) if extra else ''}")
    for name in DATABASES:
        want, have = expected["files"][name]["tables"], got["databases"].get(name)
        if have is None:
            judge(False, f"{name}: DATABASE MISSING ({len(want)} tables, {sum(t[0] for t in want.values())} rows expected)")
            continue
        wrong = []
        for table in sorted(set(want) | set(have)):
            if table not in have:
                wrong.append(f"{table}: table missing")
            elif table not in want:
                wrong.append(f"{table}: table not expected")
            elif want[table][0] != have[table][0]:
                wrong.append(f"{table}: {have[table][0]} rows, {want[table][0]} expected")
            elif want[table][1] != have[table][1]:
                wrong.append(f"{table}: {have[table][0]} rows as expected, but the checksum differs")
        rows = sum(t[0] for t in have.values())
        judge(not wrong, f"{name}: {len(have)} tables, {rows} rows; {len(wrong)} tables with a wrong count or checksum")
        for line in wrong:
            print(f"        {line}")
    sys.exit(1 if failures else 0)


def bucket():
    text = sys.stdin.read()
    sizes = [int(size) for size in re.findall(r"<Size>(\d+)</Size>", text)]
    more = "at least " if "<IsTruncated>true" in text else ""
    print(f"{more}{len(sizes)} objects, {sum(sizes)} bytes")


if __name__ == "__main__":
    commands = {
        "dump": dump,
        "restored": restored,
        "pick": pick,
        "pick-path": pick_path,
        "compare": compare,
        "kanidm": kanidm,
        "rauthy": rauthy,
        "bucket": bucket,
    }
    commands[sys.argv[1]](*sys.argv[2:])
