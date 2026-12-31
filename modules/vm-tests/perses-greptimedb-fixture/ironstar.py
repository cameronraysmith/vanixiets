# The fixture of the ironstar and totum views and what their queries must answer, read
# into perses-greptimedb's test script. Each environment shows one state, and
# times are in minutes before the fixture's `now`.

IRONSTAR_ROUTES = {"answered": ("/", 200), "refused": ("none", 404), "error": ("/", 500)}
# The build with the hash that sorts last is the older one.
IRONSTAR_OLD, IRONSTAR_NEW = "z1h8n6s3y9fl2k4x" * 2, "b7d2p5r0a4cj1m6v" * 2
# totum names a build by the SHA-256 of its store path.
TOTUM_PATH = f"/nix/store/{'c3f6' * 8}-totum"
TOTUM_BUILD = hashlib.sha256(TOTUM_PATH.encode()).hexdigest()

# Commits of main by the hours since their push. All but the last gave the new
# build, and the check of the program itself exists since the third.
BUILD_COMMITS = {letter * 40: hours for letter, hours in (("5", 30), ("9", 20), ("2", 10), ("7", 5))}
# It gave the new build before them all and was never pushed to main.
BUILD_REQUEST = "1" * 40
# By build: the cell with its first commit, and the cell's link.
BUILD_ORIGINS = {
    IRONSTAR_NEW: (f"{'5' * 12} and 2 more", f"https://github.com/sciexp/orbifold/commit/{'5' * 40}"),
    IRONSTAR_OLD: ("not known", NO_LINK),
    TOTUM_BUILD: ("7" * 12, f"https://github.com/sciexp/orbifold/commit/{'7' * 40}"),
}


def ironstar_series():
    """app, environment, build, id of the start, and its reports: each total
    as (minute, name in IRONSTAR_ROUTES, total). A total is reported in every
    report after its first request, and begins at 0 with each start."""

    def start(minutes, requests):
        """The reports of one start; `requests` gives what came before each."""
        totals = {}
        for minute in minutes:
            for name, count in requests(minute).items():
                totals[name] = totals.get(name, 0) + count
            yield from ((minute, name, total) for name, total in totals.items())

    def answered(count, **others):
        """`count` answers before each report; others by name, at these minutes."""
        return lambda minute: {"answered": count} | {name: 1 for name, at in others.items() if minute in at}

    def none(minute):
        return {}

    return [
        # A new id for the new build, and an error before its first report.
        ("ironstar", "staging", IRONSTAR_OLD, "first", start(range(40, 20, -1), answered(1, refused=[30]))),
        ("ironstar", "staging", IRONSTAR_NEW, "second", start(range(20, -1, -1), answered(1, error=[20, 5]))),
        # Another app in the same database.
        ("other", "staging", "o0", "other", start(range(10, -1, -1), answered(3, error=range(11)))),
        # What totum's page shows, which asks the same of totum.
        ("totum", "staging", TOTUM_BUILD, "totum", start(range(20, -1, -1), answered(4, error=[12]))),
        # The id stays over a restart 3 minutes ago, with an error on either side.
        ("ironstar", "kept", IRONSTAR_NEW, "kept", start(range(20, 3, -1), answered(2, error=[10]))),
        ("ironstar", "kept", IRONSTAR_NEW, "kept", start(range(3, -1, -1), answered(2, error=[3]))),
        ("ironstar", "silent", IRONSTAR_NEW, "silent", start(range(30, 9, -1), answered(1))),
        ("ironstar", "unvisited", IRONSTAR_NEW, "unvisited", start(range(20, -1, -1), none)),
        # Older than the range, and silent for two days in between.
        (
            "ironstar",
            "old",
            IRONSTAR_NEW,
            "old",
            start([3000, 2999, *range(8, -1, -1)], lambda minute: {"answered": 1 if minute < 9 else 500, "error": 0 if minute < 9 else 50}),
        ),
    ]


def ironstar_payloads(now):
    """One OTLP request for each start, in JSON."""

    def attributes(pairs):
        return [{"key": k, "value": {"intValue": v} if isinstance(v, int) else {"stringValue": v}} for k, v in pairs.items()]

    def point(minute, method, route, status, total):
        return {
            "timeUnixNano": str((now - 60 * minute) * 1_000_000_000),
            "count": total,
            "sum": 0.02 * total,
            "bucketCounts": [total],
            "attributes": attributes({"http.request.method": method, "http.route": route, "http.response.status_code": status}),
        }

    payloads = []
    for app, environment, build, start, reports in ironstar_series():
        reports = list(reports)
        # The health check that ironstar's own start makes, in every report.
        minutes = sorted({minute for minute, _, _ in reports}, reverse=True) or list(range(20, -1, -1))
        points = [point(minute, "GET", "/health/ready", 200, 1) for minute in minutes]
        points += [point(minute, "GET", *IRONSTAR_ROUTES[name], total) for minute, name, total in reports]
        payloads.append(
            {
                "resourceMetrics": [
                    {
                        "resource": {
                            "attributes": attributes(
                                {
                                    "service.name": app,
                                    "deployment.environment.name": environment,
                                    "service.version": build,
                                    "service.instance.id": start,
                                }
                            )
                        },
                        "scopeMetrics": [
                            {
                                "scope": {"name": "ironstar"},
                                "metrics": [
                                    {
                                        "name": "http.server.request.duration",
                                        "unit": "s",
                                        "histogram": {"aggregationTemporality": 2, "dataPoints": points},
                                    }
                                ],
                            }
                        ],
                    }
                ]
            }
        )
    return payloads


def build_records(now):
    """The statements writing into devloop which commit gave which build."""
    ours = {"ironstar": (f"/nix/store/{IRONSTAR_NEW}-ironstar", {"5", "9", "2"}, {"2"}), "totum": (TOTUM_PATH, {"7"}, {"7"})}
    checks, pushes = [], []
    for number, (commit, hours) in enumerate({BUILD_REQUEST: 40, **BUILD_COMMITS}.items()):
        at = f"to_timestamp({now - hours * 3600})"
        kind = "stepped" if commit == BUILD_REQUEST else "judged"
        pushes.append(f"('sciexp/orbifold', '{kind}', '{commit}', {at}, {at})")
        for app, (path, folders, programs) in ours.items():
            of_new = commit[0] in folders or commit == BUILD_REQUEST and app == "ironstar"
            outputs = {f"stage-{app}": f"/nix/store/{'a' if of_new else 'e'}{app}-stage"}
            if commit[0] in programs:
                outputs[f"stage-program-{app}"] = path
            checks += [
                f"({9100 + number}, 'checks.x86_64-linux.{check}', 'succeeded', '{output}', {at}, '{commit}', 'main', 'sciexp/orbifold')"
                for check, output in outputs.items()
            ]
    return [
        'INSERT INTO "ci_attribute" ("build_id", "attr", "status", "outputs_out", "finished_at", "commit_sha", "branch", "project") VALUES ' + ", ".join(checks),
        'INSERT INTO "main_event" ("project", "kind", "commit_sha", "pushed_at", "ts") VALUES ' + ", ".join(pushes),
    ]


# By environment, 20 seconds after `now` and over the hour before: the tiles;
# the sums of the chart's three lines and its number of points at most, None
# where there is no line; and the table's builds with the minutes of the first
# and the last report. -1 stands for "no reports", or for none in 7 days, and
# -2 for "no visitors".
IRONSTAR_EXPECTED = {
    "staging": (
        {"tile-sign": 20, "tile-requests": 16, "tile-errors": 1 / 16},
        (41, 1, 2),
        [(IRONSTAR_NEW, "8.7%", 20, 0, "23", "2"), (IRONSTAR_OLD, "0.0%", 40, 21, "21", "0")],
    ),
    "kept": (
        {"tile-sign": 20, "tile-requests": 32, "tile-errors": 2 / 32},
        (42, 0, 2),
        [(IRONSTAR_NEW, "4.5%", 20, 0, "44", "2")],
    ),
    "silent": (
        {"tile-sign": 620, "tile-requests": -1, "tile-errors": -1},
        (21, 0, 0),
        [(IRONSTAR_NEW, "0.0%", 30, 10, "21", "0")],
    ),
    "unvisited": (
        {"tile-sign": 20, "tile-requests": 0, "tile-errors": -2},
        (0, 0, 0),
        [(IRONSTAR_NEW, "no visitors", 20, 0, "0", "0")],
    ),
    "old": (
        {"tile-sign": 20, "tile-requests": 9, "tile-errors": 0},
        (9, 0, 0),
        [(IRONSTAR_NEW, "9.0%", 3000, 0, "1109", "100")],
    ),
    "absent": ({"tile-sign": -1, "tile-requests": -1, "tile-errors": -1}, None, []),
}
TOTUM_EXPECTED = {
    "staging": (
        {"tile-sign": 20, "tile-requests": 61, "tile-errors": 1 / 61},
        (84, 0, 1),
        [(TOTUM_BUILD, "1.2%", 20, 0, "85", "1")],
    ),
}

# By name: an environment, and a change to the queries that must alter what the view shows for it.
IRONSTAR_MUTANTS = {
    "anyApp": ("staging", "c.\"service_name\" = 'ironstar' AND ", ""),
    "firstValueIgnored": ("staging", 's."before" IS NULL OR ', 's."before" IS NOT NULL AND '),
    "fallOfAnotherTotalIgnored": ("kept", 'THEN 1 ELSE 0 END) OVER', "THEN 0 ELSE 0 END) OVER"),
    "valueBeforeRangeIgnored": ("old", " <= to_timestamp_millis($__to - 900000)\n                        GROUP BY", " < to_timestamp_millis(0)\n                        GROUP BY"),
    "silenceIgnored": ("silent", "> 180 THEN -1.0", "> 9999 THEN -1.0"),
    "healthChecksCounted": ("unvisited", "'/health%'", "'/nowhere%'"),
    "originIsNewest": ("staging", 'ORDER BY m."pushed_at")', 'ORDER BY m."pushed_at" DESC)'),
    "originOffMain": ("staging", """ AND e."kind" = 'judged'""", ""),
    "originSinceTheCheck": ("staging", 'o."folder" = w."folder"', 'o."folder" = w."folder" AND o."commit" >= \'7\''),
    "buildsByHash": ("staging", 'ORDER BY b."first" DESC', 'ORDER BY b."service_version" DESC'),
}


def ironstar_seen(rows_of, queries, environment, now):
    """What the view shows for the environment, in the form of IRONSTAR_EXPECTED.
    `rows_of(text)` returns the columns' types and the rows of a query."""

    def rows(key):
        text = queries[key].replace("$environment", environment)
        return rows_of(text.replace("$__from", str((now + 20 - 3600) * 1000)).replace("$__to", str((now + 20) * 1000)))

    tiles = {key.split("/")[0]: rows(key)[1][0][1] for key in queries if key.startswith("tile-")}
    lines = [rows(f"answers/{i}")[1] for i in range(3)]
    types, table = rows("builds/0")
    # Without a time the plugin draws the table's rows empty.
    assert types[0].startswith("Timestamp"), types
    return tiles, tuple(sum(row[1] for row in line) for line in lines) if lines[0] else None, [tuple(row[2:]) for row in table]


def ironstar_expected(environment, now, expected=IRONSTAR_EXPECTED):
    tiles, lines, builds = expected[environment]
    return (
        tiles,
        lines,
        [(build[:12], *BUILD_ORIGINS[build], share, new_york(now - 60 * first), new_york(now - 60 * last), *rest) for build, share, first, last, *rest in builds],
    )


def ironstar_same(got, want):
    return (
        got[0].keys() == want[0].keys()
        and all(abs(got[0][name] - value) < 1e-6 for name, value in want[0].items())
        and got[1:] == want[1:]
    )
