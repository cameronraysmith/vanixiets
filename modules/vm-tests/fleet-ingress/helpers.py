# Helpers for vmTests.x86_64-linux.fleet-ingress and fleet-ingress-outage.
# The test driver runs this file and then each case of the test's case list
# (`routingCases` or `outageCases` in modules/vm-tests/fleet-ingress.nix),
# in order, each inside a subtest of its name. Every case prints
# `ok: <name>` last and leaves every unit running with no mutant drop-in.
import base64
import datetime as dt
import hashlib  # noqa: F401 -- agentSpans uses it; fleet-ingress-outage's cases do not
import json
import os
import re
import shlex
import time

INGRESS = "opentelemetry-collector"
AGENT = "agent-collector"
INGRESS_PORT = 8888
AGENT_PORT = 8889
SESSION = "otel-agent-session"
SESSION_PORT = 8890
CONFIG = None
COUNTER_TABLES = False


def config():
    """/etc/fleet-ingress/config.json, rendered by the container module."""
    global CONFIG
    if CONFIG is None:
        CONFIG = json.loads(store.succeed("cat /etc/fleet-ingress/config.json"))
    return CONFIG


def _request(path, db, params):
    cmd = [
        "curl", "-sS", "-o", "/tmp/fleet-ingress-response", "-w", "%{http_code}", "--get",
        "--netrc-file", f"{config()['vars']}/regulator.netrc",
        "-H", f"x-greptime-db-name: {db}",
    ]
    for key, value in params:
        cmd += ["--data-urlencode", f"{key}={value}"]
    cmd.append(f"http://127.0.0.1:4000{path}")
    status = int(store.succeed(shlex.join(cmd)))
    return status, store.succeed("cat /tmp/fleet-ingress-response")


def gsql(sql, db="fleet"):
    """A read as the store's `regulator` account; returns records.rows."""
    status, body = _request("/v1/sql", db, [("sql", sql)])
    assert status == 200, (sql, status, body)
    return json.loads(body)["output"][0]["records"]["rows"]


def promql(expr, db="fleet"):
    """An instant PromQL query as `regulator`; returns data.result."""
    status, body = _request("/v1/prometheus/api/v1/query", db, [("query", expr)])
    assert status == 200, (expr, status, body)
    return json.loads(body)["data"]["result"]


def nonce_hits(*nonces):
    """Every string and JSON column of every table of every database, read
    as `regulator`: `<db>.<table>.<column>` -> rows whose value holds any of
    the nonces. A JSON column is read through json_to_string, since a cast
    of its binary value is refused. The per-column queries run inside the
    container, one driver command per scan (/etc/fleet-ingress/nonce_scan.py)."""
    listed_sql = (
        "SELECT count(*) FROM information_schema.columns "
        "WHERE lower(data_type) IN ('string', 'json') AND table_schema NOT IN ('information_schema', 'greptime_private', 'pg_catalog')"
    )
    before = gsql(listed_sql, "agent")[0][0]
    args = [f"{config()['vars']}/regulator.netrc", *nonces]
    scan = json.loads(store.succeed(shlex.join(["python3", "/etc/fleet-ingress/nonce_scan.py", *args])))
    after = gsql(listed_sql, "agent")[0][0]
    hits = scan["hits"]
    print(f"  scanned {scan['columns']} string and JSON columns of {scan['tables']} tables; nonce found in {hits}", flush=True)
    # The scan runs out of the driver's sight, so it must have read every
    # column the driver counts around it (ingest may add tables meanwhile);
    # a scan that skipped columns would otherwise pass unnoticed.
    assert before <= scan["columns"] <= after, ("the scan skipped columns", before, scan["columns"], after)
    return hits


def _metrics_text(port):
    """A collector's telemetry page, or None when the endpoint does not answer."""
    code, text = store.execute(f"curl -sSf --max-time 10 http://127.0.0.1:{port}/metrics")
    return text if code == 0 else None


def metric_or_none(port, name_regex, labels=None):
    """The sum over the series of a collector's telemetry endpoint whose name
    matches name_regex and whose labels include every `labels` pair; 0 when
    no series matches, None when the endpoint does not answer."""
    text = _metrics_text(port)
    if text is None:
        return None
    pattern = re.compile(r"^(" + name_regex + r")\{([^}]*)\} (\S+)$")
    total = 0.0
    for line in text.splitlines():
        match = pattern.match(line)
        if match and all(f'{k}="{v}"' in match.group(2) for k, v in (labels or {}).items()):
            total += float(match.group(3))
    return int(total)


def metric(port, name_regex, labels=None):
    """metric_or_none for a collector that must be up: an endpoint that does
    not answer fails the case rather than reading as 0."""
    value = metric_or_none(port, name_regex, labels)
    assert value is not None, f"the telemetry endpoint on 127.0.0.1:{port} does not answer"
    return value


def settled(read, what, timeout=30):
    """read()'s value once two reads one second apart agree."""
    deadline = time.monotonic() + timeout
    last = read()
    while True:
        time.sleep(1)
        now = read()
        if now == last:
            return now
        assert time.monotonic() < deadline, f"{what} still changing after {timeout} s: {last} then {now}"
        last = now


def send_failed():
    """Every exporter's send_failed on both collectors."""
    return {
        port: metric(port, r"otelcol_exporter_send_failed_[a-z_]+")
        for port in (INGRESS_PORT, AGENT_PORT)
    }


def agent_sent():
    return metric(AGENT_PORT, "otelcol_exporter_sent_metric_points", {"exporter": "otlp_http/ingress"})


def mesh_accepted():
    return metric(INGRESS_PORT, "otelcol_receiver_accepted_metric_points", {"receiver": "otlp/mesh"})


def stable_pair(timeout=60):
    """The agent's sent and the ingress's accepted totals on otlp/mesh, read
    while the agent sends nothing in between."""
    pair = []

    def read(_last):
        before = agent_sent()
        accepted = mesh_accepted()
        pair[:] = [before, accepted]
        return agent_sent() == before

    retry(read, timeout=dt.timedelta(seconds=timeout))
    return tuple(pair)


def agent_queue():
    return metric(AGENT_PORT, "otelcol_exporter_queue_size", {"exporter": "otlp_http/ingress"})


def envelope(unit):
    """Start the envelope unit once; return its exit code and the
    `otel-envelope:` lines of that run."""
    store.execute(f"systemctl start {unit}.service")
    code = int(store.succeed(f"systemctl show -p ExecMainStatus --value {unit}.service"))
    invocation = store.succeed(f"systemctl show -p InvocationID --value {unit}.service").strip()
    lines = [
        line
        for line in store.succeed(f"journalctl _SYSTEMD_INVOCATION_ID={invocation} -o cat").splitlines()
        if line.startswith("otel-envelope:")
    ]
    for line in lines:
        print(f"  {unit}: {line}", flush=True)
    print(f"  {unit}: exit {code}", flush=True)
    return code, lines


def failing(lines):
    """The clauses a run failed, e.g. ["C1 telemetry"]."""
    return [m.group(1) for m in (re.match(r"otel-envelope: (C[1-4] [a-z]+): FAIL", l) for l in lines) if m]


def wait_telemetry(port, timeout=120):
    store.wait_until_succeeds(
        f"curl -sSf -o /dev/null http://127.0.0.1:{port}/metrics", timeout=timeout
    )
    # The agent-session collector serves its telemetry before otlp/local.
    if port == SESSION_PORT:
        store.wait_until_succeeds("bash -c 'echo > /dev/tcp/127.0.0.1/4318'", timeout=60)


def collector_with(unit, mutant, wait=True):
    """Install /etc/fleet-ingress/mutants/<mutant>.conf as the unit's
    zz-mutant.conf drop-in, or remove it when mutant is None; reload and
    restart, then wait for the unit's telemetry; with wait False the start
    may fail, as a mutant meant to fail it does."""
    drop_in = f"/run/systemd/system/{unit}.service.d/zz-mutant.conf"
    if mutant is None:
        store.succeed(f"rm -f {drop_in}")
    else:
        store.succeed(f"install -D -m 0444 /etc/fleet-ingress/mutants/{mutant}.conf {drop_in}")
    store.succeed("systemctl daemon-reload")
    if wait:
        store.succeed(f"systemctl restart {unit}.service")
        wait_telemetry({INGRESS: INGRESS_PORT, AGENT: AGENT_PORT, SESSION: SESSION_PORT}[unit])
    else:
        store.execute(f"systemctl restart {unit}.service")


def wait_drained(timeout=600):
    """Wait until the agent's metrics queue is empty; an agent whose
    telemetry does not answer is not drained."""
    store.wait_until_succeeds(
        "size=$(set -o pipefail; curl -sSf --max-time 10 http://127.0.0.1:%d/metrics | "
        "{ grep -E '^otelcol_exporter_queue_size\\{[^}]*exporter=\"otlp_http/ingress\"' || true; } | "
        "awk '{ s += $2 } END { print s + 0 }') && test \"$size\" = 0" % AGENT_PORT,
        timeout=timeout,
    )


# What GreptimeDB notes on a table it creates about where the data came from.
ORIGIN_OPTIONS = {
    "comment",
    "greptime.semantic.metric.metadata_quality",
    "greptime.semantic.metric.original_name",
    "greptime.semantic.metric.temporality",
    "greptime.semantic.metric.type",
    "greptime.semantic.metric.unit",
    "greptime.semantic.signal_type",
    "greptime.semantic.source",
}


def metric_table_form(table):
    """The table's SHOW CREATE TABLE as a set of lines, without what may
    differ between two metric tables: the name, the labels' names, which
    are the primary key, and ORIGIN_OPTIONS."""
    create = gsql(f'SHOW CREATE TABLE "{table}"')[0][1]
    key = re.search(r"PRIMARY KEY \((.*)\)", create)
    assert key, f"{table} has no primary key: {create}"
    labels = key[1]
    form = set()
    for line in create.replace(f"PRIMARY KEY ({labels})", "PRIMARY KEY (labels)").splitlines():
        line = line.strip().rstrip(",")
        name = re.match(r"""['"]?([\w.]+)['"]? """, line)
        if name and f'"{name[1]}"' in labels.split(", "):
            line = line.replace(name[0], "label ", 1)
        elif "=" in line and name and name[1] in ORIGIN_OPTIONS:
            continue
        form.add(line.replace(f'"{table}"', "table"))
    return form


def counter_tables():
    """Create the tables of the collectors' own counters with every label
    they carry, as a running fleet's store has them. When two first writes
    of a table meet, GreptimeDB creates it for one of them. If the other
    has a further label, it gets a 400, which the exporter does not retry.
    The two collectors' counters differ in `transport`, and their first
    scrapes can be 2 s apart, so a slow flush of the store's would fail the
    case.

    The option `otlp_metric_compat` is on every table GreptimeDB creates
    for a metric. Without it, GreptimeDB takes the table for one of an
    older layout and writes the whole request that way, with timestamps in
    nanoseconds, which these tables refuse with a 400.

    Each table must have the form of one that GreptimeDB created itself, so
    an option that a later release adds fails here and not in a case."""
    keep = config()["otelcolKeep"]
    tables = [n if n.startswith("otelcol_exporter_queue_") else f"{n}_total" for n in keep]
    labels = ["host_name", "receiver", "transport", "exporter", "data_type"]
    columns = ", ".join(f"{label} STRING" for label in labels)
    statements = []
    for table in tables:
        statements.append(
            f"CREATE TABLE IF NOT EXISTS {table} (greptime_timestamp TIMESTAMP(3) TIME INDEX, greptime_value DOUBLE, "
            f"{columns}, PRIMARY KEY ({', '.join(labels)})) ENGINE=metric "
            "WITH ('on_physical_table'='greptime_physical_table', 'otlp_metric_compat'='prom')"
        )
        # For a table a scrape has created already.
        statements += [f"ALTER TABLE {table} ADD COLUMN IF NOT EXISTS {label} STRING PRIMARY KEY" for label in labels]
    # The ingress's first metric write creates the physical table.
    wait_for(
        lambda: gsql(
            "SELECT count(*) FROM information_schema.tables "
            "WHERE table_schema = 'fleet' AND table_name = 'greptime_physical_table'"
        )[0][0] == 1,
        "the physical metric table",
        180,
    )
    curl = f"curl -sSf -o /dev/null --netrc-file {config()['vars']}/admin.netrc 'http://127.0.0.1:4000/v1/sql?db=fleet'"
    store.succeed("\n".join(["set -e"] + [f"{curl} --data-urlencode {shlex.quote('sql=' + s)}" for s in statements]))
    listed = ", ".join(f"'{t}'" for t in tables)
    found = gsql(
        "SELECT count(*) FROM information_schema.columns "
        f"WHERE table_schema = 'fleet' AND column_name = 'transport' AND table_name IN ({listed})"
    )[0][0]
    assert found == len(tables), (found, tables)
    others = (
        "SELECT table_name FROM information_schema.tables WHERE table_schema = 'fleet' AND engine = 'metric' "
        f"AND table_name NOT IN ('greptime_physical_table', {listed}) ORDER BY table_name LIMIT 1"
    )
    wait_for(lambda: len(gsql(others)) == 1, "a metric table of the store's own", 180)
    own = gsql(others)[0][0]
    expected = metric_table_form(own)
    for table in tables:
        differing = sorted(metric_table_form(table) ^ expected)
        assert not differing, f"{table}, created here, and {own}, created by GreptimeDB, differ in {differing}"
    print(f"  {found} counter tables created, each in the form of {own}", flush=True)


def fresh_start():
    """The store, its schema job and both collectors running with no mutant
    drop-in, freshly started; each collector's first send succeeds and no
    exporter has a send_failed."""
    store.succeed(
        f"rm -f /run/systemd/system/{INGRESS}.service.d/zz-mutant.conf "
        f"/run/systemd/system/{AGENT}.service.d/zz-mutant.conf",
        "systemctl daemon-reload",
        "systemctl start greptimedb.service prometheus-node-exporter.service",
    )
    store.wait_until_succeeds("curl -sf http://127.0.0.1:4000/health", timeout=120)
    store.succeed(f"systemctl restart greptimedb-schema.service {INGRESS}.service")
    wait_telemetry(INGRESS_PORT)
    global COUNTER_TABLES
    if not COUNTER_TABLES:
        counter_tables()
        COUNTER_TABLES = True
    store.wait_until_succeeds("bash -c 'echo > /dev/tcp/127.0.0.1/4319'", timeout=60)
    store.succeed(f"systemctl restart {AGENT}.service")
    wait_telemetry(AGENT_PORT)
    wait_for(lambda: agent_sent() > 0, "the agent's first send", 180)
    wait_for(
        lambda: metric(INGRESS_PORT, "otelcol_exporter_sent_metric_points", {"exporter": "otlp_http/fleet"}) > 0,
        "the ingress's first send to the store",
        180,
    )
    failed = send_failed()
    assert failed == {INGRESS_PORT: 0, AGENT_PORT: 0}, failed
    print(f"  fresh start: send_failed {failed}", flush=True)


def wait_for(predicate, what, timeout):
    """Poll predicate with the driver's retry until it holds, failing after
    timeout s."""
    print(f"  waiting up to {timeout} s for {what}", flush=True)
    retry(lambda _last: predicate(), timeout=dt.timedelta(seconds=timeout))


# Langfuse Cloud's stand-in.
def sink_mode(mode):
    """Set the sink's answer: ok, 403, 429 or 413."""
    store.succeed(f"printf %s {mode} > {config()['sinkDir']}/mode")


def sink_records(marker=None):
    """The sink's recorded requests, those whose text holds marker if given."""
    code, text = store.execute(f"cat {config()['sinkDir']}/requests.jsonl")
    if code != 0:
        return []
    return [json.loads(line) for line in text.splitlines() if line.strip() and (marker is None or marker in line)]


def sink_spans(records):
    """{span id (hex): (resource attributes, span attributes, span)} over
    the records' decoded requests; AnyValues as MessageToDict renders them."""
    spans = {}
    for record in records:
        for rs in record["request"].get("resourceSpans", []):
            resource = {a["key"]: a.get("value", {}) for a in rs.get("resource", {}).get("attributes", [])}
            for ss in rs.get("scopeSpans", []):
                for span in ss.get("spans", []):
                    attributes = {a["key"]: a.get("value", {}) for a in span.get("attributes", [])}
                    spans[base64.b64decode(span["spanId"]).hex()] = (resource, attributes, span)
    return spans


def langfuse_basic():
    """The Basic credential of the test's Langfuse key pair."""
    public = store.succeed(f"cat {config()['vars']}/langfuse-public-key")
    secret = store.succeed(f"cat {config()['vars']}/langfuse-secret-key")
    return "Basic " + base64.b64encode(f"{public}:{secret}".encode()).decode()


start_all()
store.wait_for_unit("multi-user.target")
