# The fleet-convergence view's fixture and the rows its servers table must
# answer over it, read into perses-greptimedb's test script. Each host shows
# one reason to be on, before or beside the newest release.

CV_COMMITS = {n: f"c{n}" * 20 for n in range(1, 6)}
CV_HOUR = 3600


def cv_store(host, system):
    return f"/nix/store/{system}-{host}"


def cv_minute(now, hours_ago):
    return dt.datetime.fromtimestamp(now - round(hours_ago * CV_HOUR), dt.timezone.utc).strftime("%Y-%m-%d %H:%M UTC")


def cv_text(value):
    if value is None:
        return "NULL"
    return str(value) if isinstance(value, int) else f"'{value}'"


def cv_release(now, position, commit, hours_ago):
    return (
        'INSERT INTO "release" ("release", "commit", "position", "ts") VALUES '
        f"('r{position}', '{CV_COMMITS[commit]}', {position}, to_timestamp({now - round(hours_ago * CV_HOUR)}))"
    )


def fleet_convergence_fixture(now):
    """The statements writing the fixture into devloop, all but its releases.

    main's builds are c1 to c4, 60, 40, 10 and 2 h old, c3 under a
    merge-queue batch's branch. cv-late's system is also the output of a
    pull request's build, of another branch's and of one cancelled inside a
    batch, all an hour old and none of them main's.
    """

    def t(hours_ago):
        return f"to_timestamp({now - round(hours_ago * CV_HOUR)})"

    builds = []
    outputs = []

    def build(number, commit, hours_ago, systems, branch="main", pr=None, status="succeeded"):
        builds.append(
            f"({number}, {t(hours_ago)}, {t(hours_ago)}, {t(hours_ago)}, '{status}', {cv_text(pr)}, '{branch}', '{V}', '{commit}')"
        )
        for host, system in systems.items():
            outputs.append(
                f"({number}, 'checks.x86_64-linux.nixos-{host}', 'succeeded', '{cv_store(host, system)}', "
                f"{t(hours_ago)}, '{commit}', '{branch}', {cv_text(pr)}, '{V}')"
            )

    own = {n: {host: f"s{n}" for host in CV_HOSTS} for n in range(1, 5)}
    # cv-same's system is the same in c1 and c3.
    own[3]["cv-same"] = "s1"
    build(9001, CV_COMMITS[1], 60, own[1])
    build(9002, CV_COMMITS[2], 40, own[2])
    build(9003, CV_COMMITS[3], 10, own[3], branch="gitea-mq/batch/9003")
    build(9004, CV_COMMITS[4], 2, own[4])
    build(9101, "d1" * 20, 1, {"cv-late": "s2"}, pr=4820)
    build(9102, "d2" * 20, 1, {"cv-late": "s2"}, branch="trial")
    build(9103, "d3" * 20, 1, {"cv-late": "s2"}, branch="gitea-mq/batch/9103", status="cancelled")

    record = []

    def line(host, hours_ago, kind, closure=None, commit=None, generation=None, **fields):
        until = fields.get("until")
        record.append(
            f"('{host}', {cv_text(kind)}, {cv_text(closure)}, {cv_text(commit and CV_COMMITS[commit])}, {cv_text(generation)}, "
            f"{cv_text(fields.get('hold'))}, {cv_text(fields.get('release'))}, {cv_text(fields.get('by'))}, {cv_text(fields.get('session'))}, "
            f"{'NULL' if until is None else t(-until)}, {cv_text(fields.get('waiting'))}, {cv_text(fields.get('reason'))}, {t(hours_ago)})"
        )

    running = {"cv-tip": "s4", "cv-late": "s2", "cv-line": "line", "cv-stray": "stray"}
    for host in CV_HOSTS:
        line(host, 4, "activation", closure=cv_store(host, running.get(host, "s1")), generation="42")
    # A line from before `kind` existed is an activation.
    line("cv-now", 3, None, closure=cv_store("cv-now", "s3"), generation="43")
    line("cv-line", 3, "converged", closure=cv_store("cv-line", "line"), commit=3)
    # An older hold stands under a newer, released one.
    line("cv-held", 2, "hold", commit=1, hold="cv-1", by="ada", session="repair 0123456789ab", until=20)
    line("cv-held", 1.5, "hold", commit=2, hold="cv-2", by="bob", until=21)
    line("cv-held", 1, "release", release="cv-2", by="bob")
    line("cv-late", 30, "hold", commit=2, hold="cv-3", by="ada", until=-6)
    line("cv-push", 1, "waiting", commit=3, waiting="needs-push")
    line("cv-key", 1, "waiting", commit=3, waiting="machine-key")
    # A wait its host's next convergence ended.
    line("cv-line", 3.5, "waiting", commit=3, waiting="machine-key")
    line("cv-rejected", 1, "rejected", commit=3, reason="unit demo failed")
    # A rejection of the release before the newest.
    line("cv-late", 45, "rejected", commit=1, reason="an older one")
    return [
        'INSERT INTO "ci_build" ("build_id", "created_at", "started_at", "finished_at", "status", "pr_number", "branch", "project", "commit_sha") VALUES '
        + ", ".join(builds),
        'INSERT INTO "ci_attribute" ("build_id", "attr", "status", "outputs_out", "finished_at", "commit_sha", "branch", "pr_number", "project") VALUES '
        + ", ".join(outputs),
        'INSERT INTO "deploy_record" ("host", "kind", "closure", "commit", "generation", "hold", "release", "by", "session", "until", "waiting", "reason", "ts") VALUES '
        + ", ".join(record),
    ]


def fleet_convergence_switched_build(now):
    """A build of main by the repository nixbot builds after a switch.

    It holds cv-stray's system and a new one for cv-held, under the names that
    repository's flake gives the checks.
    """
    ts = f"to_timestamp({now - CV_HOUR})"
    commit = "e5" * 20
    return [
        'INSERT INTO "ci_build" ("build_id", "created_at", "started_at", "finished_at", "status", "branch", "project", "commit_sha") VALUES '
        f"(9201, {ts}, {ts}, {ts}, 'succeeded', 'main', 'example/builder', '{commit}')",
        'INSERT INTO "ci_attribute" ("build_id", "attr", "status", "outputs_out", "finished_at", "commit_sha", "branch", "project") VALUES '
        + ", ".join(
            f"(9201, 'checks.x86_64-linux.member-nixos-{host}', 'succeeded', '{cv_store(host, system)}', {ts}, '{commit}', 'main', 'example/builder')"
            for host, system in (("cv-stray", "stray"), ("cv-held", "s5"))
        ),
    ]


def fleet_convergence_expected(now):
    """Host to on_newest, runs, why, main_commit and builds_behind, release 2 being newest."""
    c = {n: sha[:12] for n, sha in CV_COMMITS.items()}
    first = f"release 1, main {c[1]}"
    second = f"release 2, main {c[3]}"
    stray = "a system no recorded build of main made"
    late = "late: released 5.0 h ago, due within 4 h, and nothing recorded explains it"
    return {
        "cv-tip": ("newer", f"no release, main {c[4]}", "", c[4], "0"),
        "cv-now": ("yes", second, "", c[3], "1"),
        "cv-same": ("yes", second, "", c[1], "1"),
        "cv-line": ("yes", second, "", "unknown", "unknown"),
        "cv-late": ("no", f"no release, main {c[2]}", late, c[2], "2"),
        "cv-stray": ("no", stray, late, "unknown", "unknown"),
        "cv-held": ("no", first, f"held by ada on a repair by hand of 0123456789ab, at main {c[1]} until {cv_minute(now, -20)}", c[1], "3"),
        "cv-push": ("no", first, f"waits for a push deploy of main {c[3]}", c[1], "3"),
        "cv-key": ("no", first, f"waits for its machine key, named by main {c[3]}", c[1], "3"),
        "cv-rejected": ("no", first, "rejected it: unit demo failed", c[1], "3"),
        "cv-turn": ("no", first, "released 5.0 h ago; due within 8 h", c[1], "3"),
        "cv-laptop": (
            "no",
            first,
            "released 5.0 h ago; a laptop takes it on mains power while nobody uses it, and is late after 24 h switched on",
            c[1],
            "3",
        ),
        "cv-watch": ("no", first, "watches releases and takes none", c[1], "3"),
        "cv-apart": ("no", first, "does not follow releases yet", c[1], "3"),
    }


# name -> text of the servers query, its replacement, the host whose row changes
FLEET_CONVERGENCE_MUTANTS = {
    "batchNotMain": (""" OR l."branch" LIKE 'gitea-mq/batch/%'""", "", "cv-now"),
    "anyBranch": ("""(l."branch" = 'main' OR l."branch" LIKE 'gitea-mq/batch/%')""", "true", "cv-late"),
    "pullRequestCounted": (""" AND l."pr_number" IS NULL""", "", "cv-late"),
    "cancelledCounted": (""" AND l."status" = 'succeeded'""", "", "cv-late"),
    "newestBuildNamed": ('ORDER BY y."finished_at") AS "rn"', 'ORDER BY y."finished_at" DESC) AS "rn"', "cv-same"),
    "legacyLineIgnored": ("""coalesce("kind", 'activation') IN""", '"kind" IN', "cv-now"),
    "convergedLineIgnored": ('coalesce(c."position" >= n."position", false)', "false", "cv-line"),
    "releasedHoldCounted": (' AND e."host" IS NULL', "", "cv-held"),
    "expiredHoldCounted": (' AND d."until" > now()', "", "cv-late"),
    "repairUnnamed": ("""WHEN o."session" LIKE 'repair %' THEN""", "WHEN false THEN", "cv-held"),
    "endedWaitCounted": (' AND v."host" IS NULL', "", "cv-line"),
    "anyRejection": (' ON n."commit" = d."commit"', " ON true", "cv-late"),
    "turnIgnored": ('z."age_h" < z."hours"', "false", "cv-turn"),
}
