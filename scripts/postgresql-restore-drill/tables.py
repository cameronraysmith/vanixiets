"""Row counts and checksums of PostgreSQL tables, from a pg_dump file or from
a running server, computed the same way, and their comparison.

  tables.py dump DIR            the nightly *.sql files in DIR, as JSON
  tables.py restored SOCKETDIR PSQL    a scratch server's databases, as JSON
  tables.py pick EXPECTED SNAPSHOTS    the snapshot of the expected night
  tables.py compare EXPECTED RESTORED FILESDIR
  tables.py bucket                     sums an S3 object listing on stdin

`dump` runs on magnetite too, fed over ssh on standard input: it opens the
dump files for reading, writes nothing and never contacts PostgreSQL. Its
output holds names, counts, sizes, times and checksums, no row.

A table's checksum is the sum, modulo 2^256, of the SHA-256 of each row in
COPY text form, so it does not depend on the order of the rows.
"""

import hashlib
import json
import os
import re
import secrets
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
    {"dump": dump, "restored": restored, "pick": pick, "compare": compare, "bucket": bucket}[sys.argv[1]](*sys.argv[2:])
