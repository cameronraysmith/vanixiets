# The host-deployments view's fixture and the rows its queries must answer
# over it, read into perses-greptimedb's test script. Each server shows one
# state, and times are in hours before the fixture's `now`.

# Releases 1, 2 and 3 are 50, 9 and 1 hours old. A server that is always on
# has 4 hours to take one and a laptop 24, so the servers should run at least
# release 2 and the laptop release 1.
HD_COMMITS = {n: f"c{n}" * 20 for n in range(1, 4)}
HD_RELEASED = {1: 50, 2: 9, 3: 1}
HD_OTHER_COMMIT = "ab" * 20
HD_LINK = "https://github.com/sciexp/vanixiets/commit/"
# Perses draws a cell without a link when the address has no scheme of the web;
# with an empty address it would link to the page itself.
NO_LINK = "none:"

# host, way, commit, closure, changed, activated, ended at, ended, began
HD_DEPLOYS = (
    ("hd-back", "release", HD_COMMITS[1], "s1", "yes", 49.5, 49.4, "healthy", 49.6),
    ("hd-back", "release", HD_COMMITS[3], "s3", "yes", 0.5, 0.4, "rolled_back", 0.6),
    ("hd-boot", "release", HD_COMMITS[2], "s2", "yes", 7, 6.9, "healthy", 7.1),
    ("hd-boot", "boot", None, "s2", "yes", 2, None, "not_known", 2),
    ("hd-laptop", "release", HD_COMMITS[1], "s1", "yes", 47, 46.9, "healthy", 47.1),
    ("hd-laptop", "release", HD_COMMITS[3], None, "not_known", None, None, None, 0.1),
    ("hd-late", "release", None, None, "no", None, 239.9, "failed", 240),
    ("hd-late", "by_hand", HD_COMMITS[1], "s1", "yes", 49, None, "not_known", 49.1),
    ("hd-new", "release", HD_COMMITS[3], "s3", "yes", 0.75, 0.7, "healthy", 0.8),
    ("hd-other", "by_hand", HD_OTHER_COMMIT, "s9", "yes", 5, 4.9, "unhealthy", 5.1),
    ("hd-same", "release", HD_COMMITS[1], "s1", "yes", 47.4, 47.3, "healthy", 47.5),
    ("hd-silent", "release", HD_COMMITS[1], "s1", "yes", 30, 29.9, "healthy", 30.1),
    ("hd-silent", "way_back", HD_COMMITS[1], "s1", "yes", 28, 27.9, "healthy", 28.1),
    ("hd-turn", "request", HD_COMMITS[2], "s2", "yes", 8, 7.9, "healthy", 8.1),
    ("hd-turn", "by_hand", HD_COMMITS[3], "s3", "no", None, 3, "refused", 3.1),
)
# host, kind, commit, closure, reason, at. Release 3 builds the system that
# hd-same runs already, so its host agent activates nothing and records only
# that it converged. The hold on hd-late names release 3 too, but nothing was
# activated or converged under it.
HD_RECORDS = (
    ("hd-back", "rejected", HD_COMMITS[3], None, "unit demo failed", 0.4),
    ("hd-late", "hold", HD_COMMITS[3], "s1", None, 0.6),
    ("hd-same", "converged", HD_COMMITS[1], "s1", None, 47.3),
    ("hd-same", "converged", HD_COMMITS[3], "s1", None, 0.7),
)
# host, rule, severity, fired at
HD_EPISODES = (
    ("hd-back", "Demo", "critical", 46.5),
    ("hd-new", "Demo", "warning", 0.5),
    ("hd-turn", "Demo", "info", 7.5),
    ("hd-turn", "ConvergenceBehind", "warning", 7.4),
)
# source, subject, covers from, covers to, ended: the table `look`. The rows
# of the source `alerts` say when alert rules were evaluated, here with six
# minutes between two rows that none covers. Those of `alert_event` say only
# that fleet-records could read that table.
HD_LOOKS = (
    ("alerts", "evaluator", 8.5, 7.55, "complete"),
    ("alerts", "evaluator", 7.45, 6.55, "complete"),
    ("alerts", "evaluator", 6.45, 5.55, "complete"),
    ("alerts", "evaluator", 5.45, 4.55, "complete"),
    ("alerts", "evaluator", 30.5, 27.5, "partly"),
    ("alerts", "evaluator", 49, 47.3, "complete"),
    ("alert_event", "fleet-records", 47.2, 44, "complete"),
    ("deploy_record", "fleet-records", 0.5, 0.1, "complete"),
    ("deploy_record", "fleet-records", 0.05, 0.02, "failed"),
)
HD_DAYS = 7


def deployments_fixture(now):
    """The statements writing the fixture into devloop."""

    def t(hours_ago):
        return "NULL" if hours_ago is None else f"to_timestamp({now - round(hours_ago * 3600)})"

    def text(value):
        return "NULL" if value is None else f"'{value}'"

    def insert(table, columns, rows):
        names = ", ".join(f'"{c}"' for c in columns.split())
        return f'INSERT INTO "{table}" ({names}) VALUES ' + ", ".join(f"({', '.join(row)})" for row in rows)

    return [
        insert("release", "release commit position ts", [(text(f"r{n}"), text(HD_COMMITS[n]), str(n), t(ago)) for n, ago in HD_RELEASED.items()]),
        insert(
            "deploy",
            "deploy host way commit closure changed activated_at ended_at ended began",
            [
                (text(f"d{i}"), text(host), text(way), text(commit), text(closure), text(changed), t(activated), t(ended_at), text(ended), t(began))
                for i, (host, way, commit, closure, changed, activated, ended_at, ended, began) in enumerate(HD_DEPLOYS)
            ],
        ),
        insert(
            "deploy_record",
            "host kind commit closure reason ts",
            [tuple(map(text, (host, kind, commit, closure, reason))) + (t(at),) for host, kind, commit, closure, reason, at in HD_RECORDS],
        ),
        insert(
            "episode",
            "episode host rule severity fired_at",
            [(text(f"e{i}"), text(host), text(rule), text(severity), t(fired)) for i, (host, rule, severity, fired) in enumerate(HD_EPISODES)],
        ),
        insert(
            "look",
            "source subject covers_from covers_to ended ran_at",
            [(text(source), text(subject), t(first), t(last), text(ended), t(first)) for source, subject, first, last, ended in HD_LOOKS],
        ),
        # The newer state of the branch `deploy` counts.
        insert(
            "deploy_head",
            "head unreleased unreleased_since ts",
            [(text("ee" * 20), "0", "NULL", t(0.3)), (text("r3"), "2", t(24), t(0.1))],
        ),
    ]


def deployments_heard(now):
    """The statement that lets the servers report to the fleet database.

    hd-silent reported last 26 hours ago and hd-never not once.
    """
    heard = {host: 26 if host == "hd-silent" else 0.01 for host, *_ in HD_DEPLOYS}
    return 'INSERT INTO "system_memory_usage_bytes" ("host_name", "greptime_value", "greptime_timestamp") VALUES ' + ", ".join(
        f"('{host}', 1.0, {(now - round(ago * 3600)) * 1000})" for host, ago in heard.items()
    )


def deployment_queries():
    """The view's SQL queries with the fixture's servers in place of the fleet's."""
    queries = {key: text for key, text in queries_of("host-deployments").items() if text.startswith("SELECT ")}
    for key in ("late/0", "servers/0", "unknown/0"):
        for part, committed in DEPLOYMENT_SERVERS["committed"].items():
            assert queries[key].count(committed) == 1, (key, part)
            queries[key] = queries[key].replace(committed, DEPLOYMENT_SERVERS["fixture"][part])
    return queries


def deployments_without_rows(range_end):
    """What the view answers before anything was recorded; `range_end` in ms.

    The chart and the tables of deployments have no row, which Perses shows as
    "No data".
    """
    servers = sorted({host for host, *_ in HD_DEPLOYS} | {"hd-never"})
    return {
        "filled/0": [[range_end, 0, "unknown"]],
        "late/0": [[range_end, -1]],
        "unknown/0": [[range_end, len(servers)]],
        "bad/0": [[range_end, -1]],
        "merges/0": [[range_end, -1]],
        "servers/0": [[range_end, 0, host, *["unknown"] * 3, NO_LINK, *["unknown"] * 3, "over 30 days ago"] for host in servers],
        "release/0": [["none yet", NO_LINK, "-", "unknown", "unknown", "never", 0, range_end]],
        "deploys_bad/0": [[range_end * 1000, 0, "unknown", "", "", "", NO_LINK, "", "", "", ""]],
        "per_day/0": [],
        "per_day/1": [],
        "per_day/2": [],
        "after/0": [],
        "deploys/0": [],
    }


def deployments_expected(now):
    """Each query's rows over the seven days up to `now`."""
    end = now * 1000

    def ny(hours_ago):
        return new_york(now - round(hours_ago * 3600))

    def version(release):
        """A release's number and commit as a cell, and the cell's link."""
        return f"release {release} · {HD_COMMITS[release][:12]}", HD_LINK + HD_COMMITS[release]

    def deploy(began, host, how, what, changed, ended, minutes, why=""):
        return [(now - round(began * 3600)) * 1_000_000, 0, ny(began), host, how, *what, changed, ended, minutes, why]

    def days(*counts):
        return [[end - (HD_DAYS - i) * DAY * 1000, count] for i, count in enumerate(counts)]

    rolled_back = deploy(0.6, "hd-back", "automatic", version(3), "yes", "rolled back", "12.0", "unit demo failed")
    refused = deploy(3.1, "hd-turn", "manual", version(3), "no", "refused", "6.0")
    unhealthy = deploy(5.1, "hd-other", "manual", (f"main {HD_OTHER_COMMIT[:12]}", HD_LINK + HD_OTHER_COMMIT), "yes", "unhealthy", "12.0")
    return {
        "filled/0": [[end, 0, ny(0.1)]],
        # hd-back and hd-late run release 1.
        "late/0": [[end, 2]],
        # A laptop that is behind counts as unknown too: the view does not
        # know how long it was switched on.
        "unknown/0": [[end, 4]],
        "bad/0": [[end, 2]],
        "merges/0": [[end, 2]],
        "servers/0": [
            [end, 0, "hd-back", "no", "yes", *version(1), ny(49.6), "automatic", "healthy", ny(0.01)],
            [end, 0, "hd-boot", "no", "no", *version(2), ny(2), "reboot", "not a deployment", ny(0.01)],
            [end, 0, "hd-laptop", "no", "unknown", *version(1), ny(47.1), "automatic", "healthy", ny(0.01)],
            [end, 0, "hd-late", "no", "yes", *version(1), ny(49.1), "manual", "not recorded", ny(0.01)],
            [end, 0, "hd-never", *["unknown"] * 3, NO_LINK, *["unknown"] * 3, "over 30 days ago"],
            [end, 0, "hd-new", "yes", "no", *version(3), ny(0.8), "automatic", "healthy", ny(0.01)],
            [end, 0, "hd-other", "unknown", "unknown", "unknown", NO_LINK, ny(5.1), "manual", "unhealthy", ny(0.01)],
            [end, 0, "hd-same", "yes", "no", *version(3), ny(47.5), "automatic", "healthy", ny(0.01)],
            [end, 0, "hd-silent", "no", "unknown", *version(1), ny(28.1), "rollback", "not a deployment", ny(26)],
            [end, 0, "hd-turn", "no", "no", *version(2), ny(8.1), "requested by an agent", "healthy", ny(0.01)],
        ],
        "release/0": [[*version(3), ny(1), f"2, oldest merged {ny(24)}", "a signed release", ny(0.1), 0, end]],
        "deploys_bad/0": [rolled_back, refused, unhealthy],
        # Days end at the hour of `now`: the last holds what began less than
        # 24 hours ago, the one before 30.1, 47.1 and 47.5, and the one before
        # that 49.1 and 49.6.
        "per_day/0": days(0, 0, 0, 0, 1, 3, 3),
        "per_day/1": days(0, 0, 0, 0, 1, 0, 1),
        "per_day/2": days(0, 0, 0, 0, 0, 0, 1),
        # deployments, failed, alert, no alert, no data, blocked. Rules were
        # evaluated for 108 of the 120 minutes after hd-boot's and hd-turn's
        # deployment, for 102 after hd-late's and 90 after hd-back's first,
        # for 6 after hd-same's and only partly after hd-silent's. After
        # hd-laptop's, the table `look` records only that fleet-records read
        # alert_event.
        "after/0": [
            [end, 0, "hd-back", 2, 1, 0, 0, 1, 0],
            [end, 0, "hd-boot", 1, 0, 0, 1, 0, 0],
            [end, 0, "hd-laptop", 1, 0, 0, 0, 1, 0],
            [end, 0, "hd-late", 1, 0, 0, 0, 1, 0],
            [end, 0, "hd-new", 1, 0, 1, 0, 0, 0],
            [end, 0, "hd-other", 1, 1, 0, 0, 0, 0],
            [end, 0, "hd-same", 1, 0, 0, 0, 1, 0],
            [end, 0, "hd-silent", 1, 0, 0, 0, 1, 0],
            [end, 0, "hd-turn", 2, 0, 0, 1, 0, 1],
        ],
        "deploys/0": [
            deploy(0.1, "hd-laptop", "automatic", version(3), "not known", "in progress", ""),
            rolled_back,
            deploy(0.8, "hd-new", "automatic", version(3), "yes", "healthy", "6.0"),
            refused,
            unhealthy,
            deploy(7.1, "hd-boot", "automatic", version(2), "yes", "healthy", "12.0"),
            deploy(8.1, "hd-turn", "requested by an agent", version(2), "yes", "healthy", "12.0"),
            deploy(30.1, "hd-silent", "automatic", version(1), "yes", "healthy", "12.0"),
            deploy(47.1, "hd-laptop", "automatic", version(1), "yes", "healthy", "12.0"),
            deploy(47.5, "hd-same", "automatic", version(1), "yes", "healthy", "12.0"),
            deploy(49.1, "hd-late", "manual", version(1), "yes", "not recorded", ""),
            deploy(49.6, "hd-back", "automatic", version(1), "yes", "healthy", "12.0"),
        ],
    }


# name -> query, text of it and its replacement
DEPLOYMENT_MUTANTS = {
    "failedLookCounted": ("filled/0", """ AND k."ended" <> 'failed'""", ""),
    "oldLookNotMarked": ("filled/0", "INTERVAL '30 minutes'", "INTERVAL '3 minutes'"),
    "dueAtOnce": ("servers/0", """p."position" < l."due" THEN""", """p."position" < n."newest" THEN"""),
    "silentTrusted": ("servers/0", """ OR s."heard" < now() - INTERVAL '1 day'""", ""),
    "laptopLikeServer": ("servers/0", """WHEN h."laptop" THEN 'unknown' """, ""),
    "rolledBackRuns": ("servers/0", """ AND x."ended" <> 'rolled_back'""", ""),
    "convergedLeftOut": ("servers/0", """WHERE "kind" = 'converged'""", "WHERE false"),
    "convergedOverdue": ("late/0", """WHERE "kind" = 'converged'""", "WHERE false"),
    "holdCounted": ("servers/0", """WHERE "kind" = 'converged'""", ""),
    "silentNotUnknown": ("unknown/0", """ OR s."heard" < now() - INTERVAL '1 day'""", ""),
    "lateAtOnce": ("late/0", """p."position" < l."due" THEN""", """p."position" < n."newest" THEN"""),
    "badBeforeRange": ("bad/0", "to_timestamp_millis($__from)", "to_timestamp_millis(0)"),
    "oldestHead": ("merges/0", """(ORDER BY h."ts" DESC)""", """(ORDER BY h."ts")"""),
    "oldestRelease": ("release/0", """(ORDER BY "position" DESC)""", """(ORDER BY "position")"""),
    "linkOfNewest": ("servers/0", """c."position" = p."position\"""", """c."position" = n."newest\""""),
    "blockedLeftOut": ("deploys_bad/0", ", 'refused', 'unreachable', 'busy'", ""),
    "unhealthyPerDay": ("per_day/0", """ AND d."ended" = 'healthy'""", ""),
    "inProgressLeftOut": ("per_day/1", """d."ended" IS NULL OR """, ""),
    "rebootListed": ("deploys/0", """d."way" <> 'boot' AND """, ""),
    "anyReason": ("deploys/0", """ AND j."ts" = d."ended_at\"""", ""),
    "tableReadCounted": ("after/0", """k."source" = 'alerts' AND k."subject" = 'evaluator' AND """, ""),
    "partLooked": ("after/0", """ AND k."ended" = 'complete'""", ""),
    "wholeTwoHours": ("after/0", ">= 6300000000", ">= 7200000000"),
    "hundredMinutes": ("after/0", ">= 6300000000", ">= 6000000000"),
    "releaseAlertCounted": ("after/0", """ AND y."rule" NOT IN ('ConvergenceBehind', 'ConvergenceHeldOrWaiting')""", ""),
    "infoCounted": ("after/0", """y."severity" IN ('warning', 'critical')""", "true"),
    "laterAlertCounted": ("after/0", """e."fired_at" < d."activated_at" + INTERVAL '2 hours'""", "true"),
}
