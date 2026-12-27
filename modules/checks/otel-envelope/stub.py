"""Loopback stand-in for a collector's telemetry endpoint and a scrape target.

checks.x86_64-linux.otel-envelope runs otel-envelope against this stub. On
127.0.0.1:$STUB_PORT it serves GET requests:

- /metrics from the file named in $STUB_FIXTURE, re-read on each request, as
  Prometheus text;
- /ok with 200;
- /slow with 200 after 15 s, longer than the script's 10 s probe limit;
- anything else with 404.

A closed port stands for a stopped exporter, so the check stops the stub instead
of serving an error.

With $STUB_STORE set it also answers POST /v1/sql as GreptimeDB 1.2.1's
HTTP API does, one records result, for each query of otel-envelope's hourly
budget run. The answers are within every limit for host electrum, whose
notifier instance is otel-envelope's and whose fleet ttl is 30d, except that
`breach` stores too many series. `agent2000` and `agent2001` add an `agent`
database (ttl 30d) whose physical table holds that many series in the last
hour, one tag `model` with 3 values. Any other statement is a 400.

A query of fleet.process_memory_usage_bytes is run, by SQLite, over the
points process_points gives the $STUB_STORE, so its window, grouping and
limits are the script's own.
"""

import json
import os
import re
import sqlite3
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs


def agent(store):
    return store.startswith("agent")


# (fragment of the statement, rows), first match wins: the unit query's
# `NOT LIKE` before the notifier query's `LIKE`, and agent's queries before
# fleet's, whose fragments they contain.
ANSWERS = [
    (
        "table_schema = 'agent' AND table_name = 'greptime_physical_table' AND semantic_type = 'TAG'",
        lambda store: [["model"]],
    ),
    (
        "table_schema = 'agent' AND table_name = 'greptime_physical_table'",
        lambda store: [[1 if agent(store) else 0]],
    ),
    ("count(DISTINCT __tsid) FROM agent.", lambda store: [[2001 if store == "agent2001" else 2000]]),
    ('SELECT count(DISTINCT "model") FROM agent.', lambda store: [[3]]),
    ("count(DISTINCT __tsid)", lambda store: [[100000 if store == "breach" else 100]]),
    ("semantic_type = 'TAG'", lambda store: [["host_name"]]),
    ('SELECT count(DISTINCT "host_name")', lambda store: [[3]]),
    ("NOT LIKE 'observability-notify@%'", lambda store: [["electrum", 5]]),
    ("column_name = 'launchd_label'", lambda store: [[0]]),
    (
        "LIKE 'observability-notify@%'",
        lambda store: [["electrum", "observability-notify@otel-envelope.service.service"]],
    ),
    ("FROM devloop.", lambda store: [[0]]),
    (
        "information_schema.schemata",
        lambda store: [["fleet", "'ttl'='30d'\n"]] + ([["agent", "'ttl'='30d'\n"]] if agent(store) else []),
    ),
]


def process_points(store):
    """(process name, seconds before now) of each point stored for electrum."""

    def running(minutes, name, processes=1):
        return [(name, 60 * m + 30) for m in range(minutes) for _ in range(processes)]

    if store in ("build-hour", "desktop-hour"):
        with open(f"{os.environ['STUB_HOURS']}/{store}.json") as f:
            return [p for name, minutes in json.load(f).items() for p in running(minutes, name)]
    if store in ("standing30", "standing31"):
        # Beside 30 names in 30 minutes each, one in 29 with two processes, or
        # in 30.
        last = running(29, "last", 2) if store == "standing30" else running(30, "last")
        return [p for i in range(30) for p in running(30, f"service-{i}")] + last
    points = [p for i in range(5) for p in running(60, f"service-{i}")]
    if store in ("names200", "names201"):
        # One launch each over the day, and one before it.
        points += [(f"launch-{i}", 420 * i + 30) for i in range(int(store[5:]) - 5)]
        points.append(("yesterday", 25 * 3600))
    return points


def query_processes(store, sql):
    db = sqlite3.connect(":memory:")
    db.create_function("date_trunc", 2, lambda unit, t: t // {"minute": 60}[unit])
    db.execute("ATTACH ':memory:' AS fleet")
    db.execute(
        "CREATE TABLE fleet.process_memory_usage_bytes (host_name, process_executable_name, greptime_timestamp)"
    )
    db.executemany(
        "INSERT INTO fleet.process_memory_usage_bytes VALUES ('electrum', ?, ?)",
        [(name, -age) for name, age in process_points(store)],
    )
    # The points' clock has now at 0.
    sql = re.sub(r"now\(\) - INTERVAL '(\d+) hours?'", lambda m: str(-3600 * int(m[1])), sql)
    return db.execute(sql).fetchall()


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/metrics":
            with open(os.environ["STUB_FIXTURE"], "rb") as f:
                self.answer(200, f.read(), "text/plain; version=0.0.4")
        elif self.path == "/ok":
            self.answer(200, b"ok\n")
        elif self.path == "/slow":
            time.sleep(15)
            self.answer(200, b"slow\n")
        else:
            self.answer(404, b"not found\n")

    def do_POST(self):
        store = os.environ.get("STUB_STORE")
        length = int(self.headers.get("Content-Length", 0))
        sql = parse_qs(self.rfile.read(length).decode()).get("sql", [""])[0]
        if store and self.path == "/v1/sql":
            answer = next((rows for fragment, rows in ANSWERS if fragment in sql), None)
            if "fleet.process_memory_usage_bytes" in sql:
                rows = query_processes(store, sql)
            else:
                rows = answer(store) if answer else None
            if rows is not None:
                body = {"output": [{"records": {"schema": {}, "rows": rows}}]}
                self.answer(200, json.dumps(body).encode(), "application/json")
                return
        body = {"code": 4001, "error": f"the stub has no answer for: {sql}"}
        self.answer(400, json.dumps(body).encode(), "application/json")

    def answer(self, status, body, content_type="text/plain"):
        try:
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            # The client gave up first, as the script does on /slow.
            pass

    def log_message(self, format, *args):
        pass


ThreadingHTTPServer.daemon_threads = True
ThreadingHTTPServer(("127.0.0.1", int(os.environ["STUB_PORT"])), Handler).serve_forever()
