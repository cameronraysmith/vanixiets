"""Rows for the telemetry store, written and read as its clients do.

    probe.py write <start> <batch>   three parts of rows, two of them flushed
    probe.py read <start>            {table: [rows, sha256 of the rows]}

`write` sends what the collector sends, with the headers of its exporters:
metrics, spans and log records over OTLP. It also inserts into tables with a
TTL of their own. <start> is the time of the first row in nanoseconds, so
two runs with the same arguments write the same rows. Two parts are flushed and
compacted; the third stays in the write-ahead log. Each batch after the first
also overwrites TEXTS rows of the previous batch with a different text.

`read` covers every table except the physical tables of the metric engine,
whose rows are read through the logical tables.
"""

import base64
import hashlib
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request

from opentelemetry.proto.collector.logs.v1.logs_service_pb2 import ExportLogsServiceRequest
from opentelemetry.proto.collector.metrics.v1.metrics_service_pb2 import ExportMetricsServiceRequest
from opentelemetry.proto.collector.trace.v1.trace_service_pb2 import ExportTraceServiceRequest

STORE = os.environ["STORE_URL"]
PASSWORDS = os.environ["STORE_PASSWORDS"]
EXPORTERS = json.load(open(os.environ["STORE_EXPORTERS"]))
DATABASES = ("agent", "app", "devloop", "fleet")
PARTS = 3
SERIES = 20
POINTS = 50
SPANS = 200
EVENTS = 300
TEXTS = 100
SECOND = 1_000_000_000
PHYSICAL = "greptime_physical_table"
TTL_TABLES = {"rollback_days": "14d", "rollback_append": "3months"}


def post(path, body, user, headers):
    password = open(f"{PASSWORDS}/{user}-password").read()
    headers = {"Authorization": "Basic " + base64.b64encode(f"{user}:{password}".encode()).decode(), **headers}
    try:
        with urllib.request.urlopen(urllib.request.Request(STORE + path, body, headers), timeout=90) as answer:
            return answer.read()
    except urllib.error.HTTPError as e:
        raise SystemExit(f"{path} as {user} answered {e.code}: {e.read().decode()}")


def sql(database, statement, user="admin"):
    body = urllib.parse.urlencode({"sql": statement}).encode()
    answer = json.loads(post(f"/v1/sql?db={database}", body, user, {"Content-Type": "application/x-www-form-urlencoded"}))
    output = answer["output"][0]
    return output["records"]["rows"] if "records" in output else output["affectedrows"]


def send(signal, exporter, request):
    headers = {"Content-Type": "application/x-protobuf", **EXPORTERS[exporter]}
    post(f"/v1/otlp/v1/{signal}", request.SerializeToString(), "collector", headers)


def attributes(target, values):
    for key, value in values.items():
        held = target.add(key=key).value
        if isinstance(value, bool):
            held.bool_value = value
        elif isinstance(value, int):
            held.int_value = value
        else:
            held.string_value = value


def metrics(exporter, start, batch, part):
    request = ExportMetricsServiceRequest()
    resource = request.resource_metrics.add()
    attributes(resource.resource.attributes, {"host.name": "rollback", "service.name": "probe"})
    scope = resource.scope_metrics.add()
    gauge = scope.metrics.add(name="rollback_level").gauge
    total = scope.metrics.add(name="rollback_requests", unit="1").sum
    total.is_monotonic = True
    total.aggregation_temporality = 2
    spread = scope.metrics.add(name="rollback_duration", unit="s").histogram
    spread.aggregation_temporality = 2
    for point in range(POINTS):
        at = start + (part * POINTS + point) * 15 * SECOND
        for series in range(SERIES):
            labels = {"series": f"s{series}", "batch": str(batch)}
            attributes(gauge.data_points.add(time_unix_nano=at, as_double=series + point / 7).attributes, labels)
        attributes(total.data_points.add(time_unix_nano=at, start_time_unix_nano=start, as_int=point).attributes, {"batch": str(batch)})
        held = spread.data_points.add(
            time_unix_nano=at, start_time_unix_nano=start, count=point + 3, sum=point / 3, bucket_counts=[point, 1, 2], explicit_bounds=[0.1, 1]
        )
        attributes(held.attributes, {"batch": str(batch)})
    send("metrics", exporter, request)


def spans(exporter, start, batch, part, values):
    request = ExportTraceServiceRequest()
    resource = request.resource_spans.add()
    attributes(resource.resource.attributes, {"host.name": "rollback", "service.name": f"probe-{batch}", "service.version": "1"})
    scope = resource.scope_spans.add()
    for number in range(SPANS):
        key = f"{batch}/{part}/{number}".encode()
        at = start + (part * SPANS + number) * SECOND
        span = scope.spans.add(
            trace_id=hashlib.sha256(key).digest()[:16],
            span_id=hashlib.sha256(key).digest()[16:24],
            name=f"step {number % 7}",
            kind=2,
            start_time_unix_nano=at,
            end_time_unix_nano=at + number * 1_000_003,
        )
        attributes(span.attributes, values(number))
    send("traces", exporter, request)


def logs(exporter, records):
    request = ExportLogsServiceRequest()
    resource = request.resource_logs.add()
    attributes(resource.resource.attributes, {"host.name": "rollback", "service.name": "claude-code"})
    scope = resource.scope_logs.add()
    for at, values in records:
        attributes(scope.log_records.add(time_unix_nano=at, observed_time_unix_nano=at).attributes, values)
    send("logs", exporter, request)


def prompt(start, number, text):
    """One prompt of the table agent.session_event, whose key is the session and the number."""
    return start + number * SECOND, {
        "event.name": "user_prompt",
        "event.sequence": number,
        "session.id": "rollback",
        "prompt": f"{text} number{number}",
        "prompt_length": len(text),
    }


def stamp(at):
    return f"{at // 1000}::TIMESTAMP(6)"


def write_part(start, batch, part):
    # Six hours for each batch, so no two rows of one series share a time.
    here = start + (batch - 1) * 6 * 3600 * SECOND
    for exporter in ("otlp_http/fleet", "otlp_http/app", "otlp_http/agent"):
        metrics(exporter, here, batch, part)
    spans("otlp_http/app_span", here, batch, part, lambda n: {"http.route": f"/page/{n % 5}", "http.response.status_code": 200 + n % 3})
    spans("otlp_http/agent_span", here, batch, part, lambda n: {"session.id": f"s{n % 4}", "user_prompt": f"span number{n}", "input_tokens": n})
    first = ((batch - 1) * PARTS + part) * EVENTS
    logs("otlp_http/agent_session_event", [prompt(start, n, "first text") for n in range(first, first + EVENTS)])
    if batch > 1 and part == 0:
        logs("otlp_http/agent_session_event", [prompt(start, n, f"text of batch {batch}") for n in range(first - TEXTS, first)])
    logs(
        "otlp_http/devloop_login_event",
        [
            (start + n * SECOND, {"host": "rollback", "account": f"a{n % 3}", "method": "publickey", "pid": n, "source_port": 1024 + n})
            for n in range(first, first + EVENTS)
        ],
    )
    for table in TTL_TABLES:
        rows = ", ".join(f"({stamp(start + n * SECOND)}, 'k{n % 9}', {n / 3!r})" for n in range(first, first + EVENTS))
        sql("fleet", f"INSERT INTO {table} (ts, item, v) VALUES {rows}")


def own_tables(database):
    names = sql("public", f"SELECT table_name FROM information_schema.tables WHERE table_schema = '{database}' ORDER BY table_name")
    return [name for [name] in names if name != PHYSICAL]


def settle(function):
    """Call an ADMIN function on every mito table and on the physical metric tables."""
    names = sql("public", "SELECT table_schema, table_name FROM information_schema.tables WHERE engine = 'mito' AND table_schema <> 'greptime_private'")
    names += sql("public", f"SELECT table_schema, table_name FROM information_schema.tables WHERE table_name = '{PHYSICAL}'")
    for database, name in names:
        sql(database, "ADMIN " + function.format(name))


def files():
    [[count]] = sql("public", "SELECT count(*) FROM information_schema.ssts_manifest WHERE visible")
    return count


def write(start, batch):
    for table, ttl in TTL_TABLES.items():
        append = ", 'append_mode' = 'true'" if table == "rollback_append" else ""
        sql(
            "fleet",
            f"CREATE TABLE IF NOT EXISTS {table} (ts TIMESTAMP(6) TIME INDEX, item STRING, v DOUBLE, PRIMARY KEY (item)) WITH ('ttl' = '{ttl}'{append})",
        )
    for part in range(PARTS):
        write_part(start, batch, part)
        if part < PARTS - 1:
            settle("flush_table('{}')")
        if part == PARTS - 2:
            # Compact the SST files of each day into one.
            apart = files()
            settle("compact_table('{}', 'swcs', '86400')")
            assert files() < apart, f"compaction did not reduce the file count: {files()} files, {apart} before"


def read(start):
    found = {}
    for database in DATABASES:
        for name in own_tables(database):
            columns = sorted(row[0] for row in sql(database, f'DESC TABLE "{name}"'))
            listed = ", ".join(f'"{column}"' for column in columns)
            rows = sorted(json.dumps(row, sort_keys=True) for row in sql(database, f'SELECT {listed} FROM "{name}"'))
            digest = hashlib.sha256("\n".join([listed, *rows]).encode()).hexdigest()
            found[f"{database}.{name}"] = [len(rows), digest]
    kept = [sql("public", f"SHOW CREATE DATABASE {database}")[0][1] for database in DATABASES]
    kept += sql("public", "SELECT table_name, create_options FROM information_schema.tables WHERE table_name LIKE 'rollback%' AND engine = 'mito' ORDER BY table_name")
    found["retention"] = kept
    # Two typical client queries: a full-text search for three events, and a
    # PromQL query that counts the samples of a metric. Batch 2 overwrites
    # event 899.
    [[newest]] = sql("agent", "SELECT max(event_sequence) FROM session_event")
    words = " OR ".join(f"matches_term(prompt, 'number{n}')" for n in (250, 899, newest))
    found["full text"] = sorted(sql("agent", f"SELECT event_sequence, prompt FROM session_event WHERE {words}"))
    query = urllib.parse.urlencode({"query": "sum(count_over_time(rollback_level[30d]))", "time": start // SECOND + 5 * 86400})
    answer = json.loads(post("/v1/prometheus/api/v1/query", query.encode(), "regulator", {"x-greptime-db-name": "fleet"}))
    found["PromQL"] = [float(series["value"][1]) for series in answer["data"]["result"]]
    print(json.dumps(found, sort_keys=True))


if sys.argv[1] == "write":
    write(int(sys.argv[2]), int(sys.argv[3]))
else:
    read(int(sys.argv[2]))
