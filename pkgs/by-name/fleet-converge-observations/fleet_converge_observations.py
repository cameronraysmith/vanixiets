"""fleet-converge-observations: advance-waves' observations from the store.

Usage: fleet-converge-observations CONFIG

CONFIG (flake.lib.fleetConvergeObservationsConfigOf) names the store's
HTTP API, its read-only account, the two SQL queries with their databases
and answer columns, the hosts listed under `reporting`, the sentinel host
and the output file. The password is $CREDENTIALS_DIRECTORY/regulator-password,
sent in a header only.

It takes `asOf` from the clock before the first query, then writes
  {"asOf", "records": [convergence and rejection lines],
   "reporting": {"<host>": newest report or null}}
through a temporary file renamed over the output in its own directory, so a
reader sees the previous file or the new one whole. Every listed host has a
key, null when the store holds no report within the query's window. The
sentinel, the host the store runs on, must have reported within its maximum
age, else the store is not current and the answer is not trusted.

Exit 1, writing nothing, on a failed or malformed answer, an unknown time
unit, a stale sentinel or a failed write.
"""

import base64
import json
import os
import sys
import tempfile
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone

EPOCH = datetime(1970, 1, 1, tzinfo=timezone.utc)
# GreptimeDB answers a timestamp as an integer in its column's unit, named
# by the column's data_type.
UNITS = {
    "TimestampSecond": 1,
    "TimestampMillisecond": 10**3,
    "TimestampMicrosecond": 10**6,
    "TimestampNanosecond": 10**9,
}


class Failure(Exception):
    pass


def iso(moment):
    return moment.astimezone(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def ask(config, password, name):
    """The rows of one query's answer as dicts, timestamps as datetimes."""
    query = config["queries"][name]
    credential = base64.b64encode(f"{config['user']}:{password}".encode()).decode()
    request = urllib.request.Request(
        f"{config['storeUrl']}/v1/sql?{urllib.parse.urlencode({'db': query['database']})}",
        data=urllib.parse.urlencode({"sql": query["sql"]}).encode(),
        headers={"Authorization": f"Basic {credential}"},
    )
    try:
        with urllib.request.urlopen(request, timeout=config["queryTimeoutSec"]) as response:
            answer = json.load(response)
    except (OSError, ValueError) as e:
        raise Failure(f"the {name} query failed: {e}")
    output = answer.get("output") if isinstance(answer, dict) else None
    if not isinstance(output, list) or len(output) != 1 or "records" not in output[0]:
        raise Failure(f"the {name} query's answer is not one records output")
    records = output[0]["records"]
    schema = records["schema"]["column_schemas"]
    if [c["name"] for c in schema] != query["columns"]:
        raise Failure(f"the {name} query answered the columns {[c['name'] for c in schema]}")
    units = {}
    for column in query["timestamps"]:
        data_type = next(c["data_type"] for c in schema if c["name"] == column)
        if data_type not in UNITS:
            raise Failure(f"the {name} query's {column} has the type {data_type}")
        units[column] = UNITS[data_type]
    rows = []
    for values in records["rows"]:
        row = dict(zip(query["columns"], values))
        for column, unit in units.items():
            if not isinstance(row[column], int):
                raise Failure(f"the {name} query answered {column} {row[column]!r}")
            row[column] = EPOCH + timedelta(microseconds=row[column] * 10**6 // unit)
        rows.append(row)
    return rows


def observe(config, password, as_of):
    records = []
    for row in ask(config, password, "records"):
        line = {"host": row["host"], "kind": row["kind"]}
        for key in (row["kind"], "commit"):
            if row.get(key) is not None:
                line[key] = row[key]
        line["ts"] = iso(row["ts"])
        records.append(line)
    newest = {row["host"]: row["ts"] for row in ask(config, password, "reporting")}
    sentinel = config["sentinel"]
    seen = newest.get(sentinel["host"])
    if seen is None or (as_of - seen).total_seconds() > sentinel["maxAgeSeconds"]:
        raise Failure(f"the store holds no report of {sentinel['host']} from the last {sentinel['maxAgeSeconds']} s, so it is not current")
    reporting = {host: iso(newest[host]) if host in newest else None for host in config["queries"]["reporting"]["hosts"]}
    return {"asOf": iso(as_of), "records": records, "reporting": reporting}


def write_atomically(path, mode, data):
    fd, temporary = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".observations.")
    try:
        with os.fdopen(fd, "w") as f:
            json.dump(data, f, indent=1, sort_keys=True)
            f.write("\n")
            f.flush()
            os.fsync(f.fileno())
        os.chmod(temporary, mode)
        os.replace(temporary, path)
    except BaseException:
        os.unlink(temporary)
        raise


def main():
    if len(sys.argv) != 2:
        print("usage: fleet-converge-observations CONFIG", file=sys.stderr)
        return 2
    try:
        with open(sys.argv[1]) as f:
            config = json.load(f)
        with open(os.path.join(os.environ["CREDENTIALS_DIRECTORY"], "regulator-password")) as f:
            password = f.read().strip()
        as_of = datetime.now(timezone.utc)
        data = observe(config, password, as_of)
        write_atomically(config["output"], int(config["mode"], 8), data)
    except (Failure, OSError, KeyError, TypeError, ValueError, StopIteration) as e:
        print(f"fleet-converge-observations: {e if isinstance(e, Failure) else repr(e)}; nothing written", file=sys.stderr)
        return 1
    print(f"fleet-converge-observations: {len(data['records'])} records, {sum(v is not None for v in data['reporting'].values())} of {len(data['reporting'])} hosts reporting, as of {data['asOf']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
