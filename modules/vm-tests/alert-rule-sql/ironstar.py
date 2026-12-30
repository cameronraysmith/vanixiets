# ironstar's rules over reports in the database app, read into
# alert-rule-sql's test script. Each environment of the fixture shows one
# state, and a rule is asked about it in the place of its own.

with subtest("ironstar's rules tell its silence and its errors, and nothing before its first report"):
    of_apps = {r["alert"]: r["expr"] for r in SQL_RULES if r["database"] == "app"}
    IRONSTAR = {name: query for name, query in of_apps.items() if name.startswith("Ironstar")}
    assert set(IRONSTAR) == {"IronstarSilent", "IronstarFailing", "IronstarStagingSilent"}, set(IRONSTAR)
    # totum's rules ask the same of totum, so what is shown for ironstar's holds for them.
    own = "service_name = 'ironstar'"
    of_totum = {name.replace("Ironstar", "Totum"): query.replace(own, "service_name = 'totum'") for name, query in IRONSTAR.items()}
    assert all(own in query for query in IRONSTAR.values()) and of_apps == IRONSTAR | of_totum, of_apps
    for name, query in IRONSTAR.items():
        ask_app = ["curl", "-sS", "-o", "/tmp/answer", "-u", f"regulator:{PASSWORDS['regulator']}", "--data-urlencode", f"sql={query}"]
        store.succeed(shlex.join([*ask_app, "http://127.0.0.1:4000/v1/sql?db=app"]))
        answer = json.loads(store.succeed("cat /tmp/answer"))
        assert "Table not found: " in answer.get("error", ""), f"{name} without its table: {answer}"
    KEYS = (
        "deployment_environment_name",
        "http_request_method",
        "http_response_status_code",
        "http_route",
        "service_instance_id",
        "service_name",
        "service_version",
    )
    # As the store makes them of OpenTelemetry's measurements.
    sql(
        "admin",
        "CREATE TABLE totals (greptime_timestamp TIMESTAMP(3) TIME INDEX, greptime_value DOUBLE) ENGINE = metric WITH ('physical_metric_table' = '')",
        "app",
    )
    sql(
        "admin",
        "CREATE TABLE http_server_request_duration_seconds_count (greptime_timestamp TIMESTAMP(3) TIME INDEX, greptime_value DOUBLE, "
        f"{', '.join(k + ' STRING' for k in KEYS)}, PRIMARY KEY ({', '.join(KEYS)})) ENGINE = metric WITH ('on_physical_table' = 'totals')",
        "app",
    )
    # Its rows lie in the physical table, whose region a plan's scan names. A
    # region's number is its table's, shifted by 32 bits.
    regions = {name: str(number << 32) for name, number in rows("SELECT table_name, CAST(table_id AS BIGINT) FROM information_schema.tables WHERE table_schema = 'app'", "app")}
    SCANNED_AS[regions["http_server_request_duration_seconds_count"]] = regions["totals"]
    # The store judges by the time it is asked, minutes after NOW.
    HERE = int(store.succeed("date -u +%s").strip())

    def before(minutes):
        return datetime.datetime.fromtimestamp(HERE - round(minutes * 60), datetime.timezone.utc)

    def reported(environment, minutes, totals, start="a", app="ironstar"):
        """One report so many minutes ago: each total by route and status."""
        values = ", ".join(
            f"('{environment}', 'GET', '{status}', '{route}', '{start}', '{app}', 'v1', {total}, '{before(minutes):%Y-%m-%dT%H:%M:%SZ}')"
            for (route, status), total in {("/health/ready", 200): 1, **totals}.items()
        )
        sql(
            "admin",
            f"INSERT INTO http_server_request_duration_seconds_count ({', '.join(KEYS)}, greptime_value, greptime_timestamp) VALUES {values}",
            "app",
        )

    def of(name, environment, old="", new=""):
        """The rule's answer for this environment, with `old` in it replaced."""
        own = "'staging'" if name == "IronstarStagingSilent" else "'production'"
        query = IRONSTAR[name]
        assert own in query and old in query, f"{name} holds no {own} or no {old}: {query}"
        return rows((query.replace(old, new) if old else query).replace(own, f"'{environment}'"), "app")

    def since(minutes):
        return [["magnetite", f"no report since {before(minutes):%Y-%m-%d %H:%M UTC}"]]

    PAGE, BAD, GONE = ("/", 200), ("/", 500), ("none", 404)
    MONTH = 30 * 24 * 60
    reported("reports", 1, {})
    reported("late", 15, {})
    reported("late", 1, {}, app="other")
    reported("later", 40, {})
    reported("ended", MONTH - 10 * 24 * 60, {})
    reported("forgotten", MONTH + 24 * 60, {})
    # By production's rule, and by staging's.
    silences = {
        "reports": ([], []),
        "late": (since(15), []),
        "later": (since(40), since(40)),
        "ended": (since(MONTH - 10 * 24 * 60), since(MONTH - 10 * 24 * 60)),
        "forgotten": ([], []),
        "never": ([], []),
    }
    for environment, want in silences.items():
        both = (of("IronstarSilent", environment), of("IronstarStagingSilent", environment))
        print(f"ironstar {environment}: {both}", flush=True)
        assert both == want, (environment, both, want)
    # The two rules as they are.
    reported("production", 15, {})
    reported("staging", 40, {})
    assert rows(IRONSTAR["IronstarSilent"], "app") == since(15), rows(IRONSTAR["IronstarSilent"], "app")
    assert rows(IRONSTAR["IronstarStagingSilent"], "app") == since(40), rows(IRONSTAR["IronstarStagingSilent"], "app")
    for mutant, name, environment, old, new in (
        ("ironstarAnyApp", "IronstarSilent", "late", "service_name = 'ironstar' AND ", ""),
        ("ironstarOneDay", "IronstarSilent", "ended", "INTERVAL '30 days'", "INTERVAL '1 day'"),
        ("ironstarEver", "IronstarSilent", "forgotten", "INTERVAL '30 days'", "INTERVAL '60 days'"),
        ("ironstarHalfHour", "IronstarSilent", "late", "INTERVAL '10 minutes'", "INTERVAL '30 minutes'"),
        ("ironstarAtOnce", "IronstarSilent", "reports", "INTERVAL '10 minutes'", "INTERVAL '10 seconds'"),
        ("stagingTenMinutes", "IronstarStagingSilent", "late", "INTERVAL '30 minutes'", "INTERVAL '10 minutes'"),
    ):
        shown = of(name, environment, old, new)
        assert shown != silences[environment][name == "IronstarStagingSilent"], f"mutant {mutant} left the answer {shown}"
        print(f"mutant {mutant} rejected: {shown}", flush=True)

    def failed(errors, requests, share):
        return [["magnetite", f"{errors} of {requests} requests failed in the last 10 min, {share}%"]]

    # Between the reports 20 and 5 minutes ago: 5 errors of 105 requests, 4 of
    # 14 and 5 of 305. What the first report holds is older.
    for environment, first, then in (
        ("fails", {PAGE: 500, BAD: 90}, {PAGE: 600, BAD: 95}),
        ("few", {PAGE: 500, BAD: 90}, {PAGE: 510, BAD: 94}),
        ("rare", {PAGE: 500, BAD: 90}, {PAGE: 800, BAD: 95}),
        ("mended", {PAGE: 500, BAD: 90}, {PAGE: 600, BAD: 90}),
        ("refuses", {PAGE: 500}, {PAGE: 510, GONE: 50}),
        ("unready", {PAGE: 500}, {PAGE: 510, ("/health/ready", 503): 50}),
    ):
        reported(environment, 20, first)
        reported(environment, 5, then)
    # A start under a new id, and one under the same id, which only the pages'
    # total shows.
    reported("starts", 20, {PAGE: 500})
    reported("starts", 5, {PAGE: 20, BAD: 6}, start="b")
    reported("restarts", 20, {PAGE: 500, BAD: 6})
    reported("restarts", 5, {PAGE: 20, BAD: 6})
    # Nothing for three days, then five more.
    reported("returns", 3 * 24 * 60, {PAGE: 500, BAD: 90})
    reported("returns", 5, {PAGE: 500, BAD: 95})
    reported("others", 5, {PAGE: 1, BAD: 50}, app="other")
    failing = {
        "fails": failed(5, 105, "4.8"),
        "few": [],
        "rare": [],
        "mended": [],
        "refuses": [],
        "unready": [],
        "starts": failed(6, 26, "23.1"),
        "restarts": failed(6, 26, "23.1"),
        "returns": failed(5, 5, "100.0"),
        "others": [],
        "never": [],
    }
    for environment, want in failing.items():
        shown = of("IronstarFailing", environment)
        print(f"ironstar {environment}: {shown}", flush=True)
        assert shown == want, (environment, shown, want)
    EARLIER = "greptime_timestamp <= now() - INTERVAL '10 minutes'"
    for mutant, environment, old, new in (
        ("ironstarFourErrors", "few", "errors >= 5", "errors >= 4"),
        ("ironstarSixErrors", "fails", "errors >= 5", "errors >= 6"),
        ("ironstarOnePercent", "rare", "0.02 * requests", "0.01 * requests"),
        ("ironstarFivePercent", "fails", "0.02 * requests", "0.05 * requests"),
        ("ironstarRefusals", "refuses", "LIKE '5%'", "NOT LIKE '2%'"),
        ("ironstarHealth", "unready", " WHERE http_route NOT LIKE '/health%'", ""),
        ("ironstarFirstValue", "starts", "before IS NULL OR ", ""),
        ("ironstarSameId", "restarts", " OR fell = 1", ""),
        ("ironstarNothingBefore", "mended", EARLIER, "greptime_timestamp <= now() - INTERVAL '40 days'"),
        ("ironstarDayBefore", "returns", EARLIER, f"{EARLIER} AND greptime_timestamp > now() - INTERVAL '1 day'"),
        ("ironstarErrorsOfOthers", "others", "service_name = 'ironstar' AND ", ""),
    ):
        shown = of("IronstarFailing", environment, old, new)
        assert shown != failing[environment], f"mutant {mutant} left the answer {shown}"
        print(f"mutant {mutant} rejected: {shown}", flush=True)
