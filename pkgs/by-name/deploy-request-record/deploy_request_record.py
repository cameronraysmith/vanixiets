"""deploy-request-record: append the fleet deployer's ended deploys to a record file.

  deploy-request-record --requests FILE --out FILE --state FILE

FILE of --requests is the deployer's own record, one JSON line per request. Each
new line that is a deploy of a machine gives one line with the fields of COLUMNS,
which the collector ships to the telemetry store. The reason, the command, the
requester and the session are written nowhere else: they may name a person or
quote what somebody typed.

A release of a hold, and a request that names no machine of the fleet, is no
deploy and is passed over. A line without the expected form is counted and not
written, and the run that meets it exits 1. The next run starts behind it.

A run that is killed before it wrote --state writes the same lines again. They
have the same id and time, so the store keeps each once.
"""

import argparse
import json
import os
import re
import sys
from datetime import datetime

COLUMNS = ("id", "host", "commit", "closure", "outcome", "finished_at", "ts")

ID = re.compile(r"[0-9a-f]{12}")
HOST = re.compile(r"[a-z][a-z0-9-]{0,62}")
COMMIT = re.compile(r"[0-9a-f]{7,40}")
CLOSURE = re.compile(r"/nix/store/[0-9a-z]{32}-[0-9A-Za-z+._?=-]{1,211}")
OUTCOME = re.compile(r"[a-z]{1,16}(-[a-z]{1,16})?")
TIME = "%Y-%m-%dT%H:%M:%SZ"


class Malformed(Exception):
    """The line has not the form the deployer writes."""


def matching(form, value):
    if not isinstance(value, str) or not form.fullmatch(value):
        raise Malformed
    return value


def moment(value):
    if not isinstance(value, str):
        raise Malformed
    try:
        return datetime.strptime(value, TIME).strftime(TIME)
    except ValueError:
        raise Malformed from None


def shipped(line):
    """The fields of one deploy, or None for a request that is none."""
    try:
        request = json.loads(line)
    except ValueError:
        raise Malformed from None
    if not isinstance(request, dict):
        raise Malformed
    # A line without a verb is a deploy: refused before its verb was known, or
    # written before the deployer had a second verb.
    verb = request.get("verb") or "deploy"
    if verb not in ("deploy", "release"):
        raise Malformed
    fields = {
        "id": matching(ID, request.get("id")),
        "outcome": matching(OUTCOME, request.get("outcome")),
        "finished_at": moment(request.get("finished")),
        "ts": moment(request.get("ts")),
    }
    if verb == "release" or request.get("machine") is None:
        return None
    fields["host"] = matching(HOST, request["machine"])
    for name, form in (("commit", COMMIT), ("closure", CLOSURE)):
        if request.get(name) is not None:
            fields[name] = matching(form, request[name])
    return {name: fields[name] for name in COLUMNS if name in fields}


def append(path, records):
    """All lines in one write, on a line of their own after one that was cut off."""
    if not records:
        return
    lines = "".join(json.dumps(record) + "\n" for record in records)
    with open(path, "ab+") as f:
        if f.tell():
            f.seek(-1, os.SEEK_END)
            if f.read(1) != b"\n":
                lines = "\n" + lines
        f.write(lines.encode())


def read_state(path):
    try:
        with open(path) as f:
            state = json.load(f)
        return state["offset"], state["malformed"]
    except FileNotFoundError:
        return 0, 0


def write_state(path, offset, malformed):
    with open(path + ".new", "w") as f:
        json.dump({"offset": offset, "malformed": malformed}, f)
    os.replace(path + ".new", path)


def main():
    parser = argparse.ArgumentParser(prog="deploy-request-record")
    parser.add_argument("--requests", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--state", required=True)
    args = parser.parse_args()
    offset, before = read_state(args.state)
    malformed = before
    # A path unit does not start a service again for a write during its run,
    # so this reads until no whole line is left.
    while True:
        try:
            with open(args.requests, "rb") as f:
                if f.seek(0, os.SEEK_END) < offset:
                    offset = 0
                f.seek(offset)
                new = f.read()
        except FileNotFoundError:
            break
        new = new[:new.rfind(b"\n") + 1]
        if not new:
            break
        records = []
        for line in new.splitlines():
            try:
                record = shipped(line)
            except Malformed:
                malformed += 1
                continue
            if record:
                records.append(record)
        append(args.out, records)
        offset += len(new)
        write_state(args.state, offset, malformed)
        print(f"deploy-request-record: {len(records)} of {len(new.splitlines())} new lines written")
    if malformed > before:
        print(f"deploy-request-record: {malformed - before} new lines have not the expected form and were not written, {malformed} in all", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
