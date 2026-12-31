# The fixture of the requests and request-steps views and what their queries
# must answer, read into perses-greptimedb's test script.

# app, environment, minutes before the fixture's `now`, span name, method,
# route, status, outcome, milliseconds. Those above the line belong to
# totum's staging and to the range; each below it is left out for one reason.
REQUESTS = {
    "page": ("totum", "staging", 10, "GET /", "GET", "/", 200, "done", 20),
    "sign-in": ("totum", "staging", 9, "POST /sign-in", "POST", "/sign-in", 303, "done", 231),
    "failed": ("totum", "staging", 8, "GET /q/{code}", "GET", "/q/{code}", 500, "failed", 410),
    "refused": ("totum", "staging", 7, "HEAD /", "HEAD", "/", 401, "refused", 2),
    "refused-by-rule": ("totum", "staging", 6, "POST /q/{code}", "POST", "/q/{code}", 200, "refused", 30),
    # ----
    "waited-in-vain": ("totum", "staging", 6, "GET /agent/record", "GET", "/agent/record", 200, "nothing", 25000),
    "health": ("totum", "staging", 6, "GET /health", "GET", "/health", 503, "failed", 900),
    "no-outcome": ("totum", "staging", 5, "http.request", "GET", "/", None, None, 800),
    "other-app": ("ironstar", "staging", 4, "GET /", "GET", "/", 500, "failed", 700),
    "other-environment": ("totum", "production", 3, "GET /", "GET", "/", 500, "failed", 600),
    "before-the-range": ("totum", "staging", 25 * 60, "GET /", "GET", "/", 500, "failed", 999),
}
REQUEST_TRACES = {name: f"{index:032x}" for index, name in enumerate(REQUESTS, 1)}
REQUEST_BUILD = "4f1c09ab72de" + "0" * 20


def requests_payload(now):
    """The spans as one OTLP request in JSON; `failed` has two queries below it."""

    def attributes(pairs):
        kind = {bool: "boolValue", int: "intValue", str: "stringValue"}
        return [{"key": k, "value": {kind[type(v)]: v}} for k, v in pairs.items() if v is not None]

    # protobuf's JSON gives ids in base64.
    def span(trace, number, name, start_ms, length_ms, error, pairs, parent=None):
        return {
            "traceId": base64.b64encode(bytes.fromhex(trace)).decode(),
            "spanId": base64.b64encode(number.to_bytes(8, "big")).decode(),
            **({"parentSpanId": base64.b64encode(parent.to_bytes(8, "big")).decode()} if parent else {}),
            "name": name,
            "kind": 2,
            "startTimeUnixNano": str(start_ms * 1_000_000),
            "endTimeUnixNano": str((start_ms + length_ms) * 1_000_000),
            "status": {"code": 2} if error else {},
            "attributes": attributes(pairs),
        }

    resources = []
    for name, (app, environment, minutes, title, method, route, status, outcome, length) in REQUESTS.items():
        trace, start = REQUEST_TRACES[name], (now - 60 * minutes) * 1000
        spans = [
            span(trace, 1, title, start, length, outcome == "failed", {
                "http.request.method": method,
                "http.route": route,
                "http.response.status_code": status,
                "app.outcome": outcome,
                "app.requests.open": 1,
                "request_id": f"request-{name}",
            })
        ]
        if name == "failed":
            spans += [span(trace, 2 + i, "query", start + 5 + 200 * i, 190, False, {"rows": 3}, parent=1) for i in range(2)]
        resources.append({
            "resource": {"attributes": attributes({
                "service.name": app,
                "service.version": REQUEST_BUILD,
                "deployment.environment.name": environment,
            })},
            "scopeSpans": [{"scope": {"name": "perses-greptimedb"}, "spans": spans}],
        })
    return {"resourceSpans": resources}


REQUESTS_EXPECTED = {
    "spread": ["failed", "sign-in", "refused-by-rule", "page", "refused"],
    "failed": [
        ("refused-by-rule", "POST /q/{code}", "200", "refused", "30.0", "1", "4f1c09ab72de"),
        ("refused", "HEAD /", "401", "refused", "2.0", "1", "4f1c09ab72de"),
        ("failed", "GET /q/{code}", "500", "failed", "410.0", "1", "4f1c09ab72de"),
    ],
    "slow": [
        ("failed", "GET /q/{code}", "500", "failed", "410.0", "1", "4f1c09ab72de"),
        ("sign-in", "POST /sign-in", "303", "done", "231.0", "1", "4f1c09ab72de"),
        ("refused-by-rule", "POST /q/{code}", "200", "refused", "30.0", "1", "4f1c09ab72de"),
        ("page", "GET /", "200", "done", "20.0", "1", "4f1c09ab72de"),
        ("refused", "HEAD /", "401", "refused", "2.0", "1", "4f1c09ab72de"),
    ],
    # The request, then its queries: name, milliseconds, whether below another.
    "steps": [("GET /q/{code}", 410, False), ("query", 190, True), ("query", 190, True)],
}


def requests_seen(rows, texts, now):
    """What the panels show of totum's staging over the last 24 h, and of the
    request `failed`. `rows` gives a query's rows by column."""
    names = {trace: name for name, trace in REQUEST_TRACES.items()}
    ends = {
        "$app": "totum",
        "$environment": "staging",
        "$trace": REQUEST_TRACES["failed"],
        "$__from": str((now - 86400) * 1000),
        "$__to": str(now * 1000),
    }

    def ask(panel):
        text = texts[panel]
        for name, value in ends.items():
            text = text.replace(name, value)
        return rows(text)

    def table(panel):
        return [(names[r["trace"]], *(r[c] for c in ("request", "status", "outcome", "took", "open", "build"))) for r in ask(panel)]

    return {
        "spread": [names[r["trace_id"]] for r in ask("spread")],
        "failed": table("failed"),
        "slow": table("slow"),
        "steps": [(r["span_name"], r["duration_nano"] // 1_000_000, bool(r["parent_span_id"])) for r in ask("steps")],
    }


# By name: the panel, and what is replaced in its query.
REQUESTS_MUTANTS = {
    "countHealthChecks": ("failed", "NOT LIKE '/health%'", "NOT LIKE '/nothing%'"),
    "countWithoutOutcome": ("slow", "s.\"span_attributes.app.outcome\" <> 'nothing'", "coalesce(s.\"span_attributes.app.outcome\", 'none') <> 'nothing'"),
    "listWaitsInVain": ("slow", '"span_attributes.app.outcome" <> \'nothing\'', '"span_attributes.app.outcome" IS NOT NULL'),
    "drawWaitsInVain": ("spread", '"span_attributes.app.outcome" <> \'nothing\'', '"span_attributes.app.outcome" IS NOT NULL'),
    "everyApp": ("spread", "s.\"service_name\" = '$app'", "s.\"service_name\" <> '$trace'"),
    "everyEnvironment": ("failed", "= '$environment'", "<> '$app'"),
    "ignoreRange": ("slow", '"timestamp" >= to_timestamp_millis($__from)', '"timestamp" >= to_timestamp_millis(0)'),
    "newestAsSlowest": ("slow", 'ORDER BY s."duration_nano" DESC', 'ORDER BY s."timestamp" DESC'),
    "failedOnly": ("failed", "IN ('failed', 'refused')", "IN ('failed')"),
    "everyTrace": ("steps", "trace_id = '$trace'", "trace_id <> '$app'"),
}
