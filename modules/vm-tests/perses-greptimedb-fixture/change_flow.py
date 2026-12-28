# The change-flow view's fixture and the rows each of its queries must
# return over it, read into perses-greptimedb's test script. Times are
# hours after BASE, the UTC midnight three days before the run, so the
# expectation case reads the three days as three daily bins and the views
# case's 30 days hold every row.

V = "cameronraysmith/vanixiets"
I = "sciexp/ironstar"
DAY = 86400


def change_flow_fixture(base):
    """The SQL statements writing the fixture into devloop, as collector.

    The rows tell the view's joins apart:

    - pull-request numbers (50xx), batch numbers (70x) and build ids (9x to
      12x) come from disjoint ranges;
    - an ironstar build carries 5001, a vanixiets pull-request number, at an
      earlier time;
    - batch 701 lands two pull requests together, and batch 702 is bisected,
      landing 5003 and then 5004 and ejecting 5005;
    - 5006 is queued twice, 5007 is held back blocked, and 5008's only build
      carries no number and is found through its queued head;
    - build 115, a merge-queue build, builds 5005's queued head.

    The rows by host:

    - alpha deploys batch 701's commit after 5003 landed, never 5003's own,
      then batch 703's;
    - beta converges, and later rolls back to a closure it had activated
      without attribution and converges on it;
    - nu converges on batch 701's commit only, so 5003 to 5008 are not on
      every converging host;
    - gamma deploys a commit no landing announced, a released hold and an
      expired one;
    - delta activates alpha's closure without a hold of its own and then
      records a convergence on it without a commit;
    - zeta to mu, and beta's rollback, carry the change-failure cases.

    Builds 102 and 108 are stored as before ci_build carried commit_sha
    and merged_pr_number: devloop-classify-builds fills 102's
    merged_pr_number and 108's commit from their attribute rows. Build 103
    carries 5003 only as merged_pr_number, as nixbot leaves a build a push
    took over, and its rerun row carries no number, as after another pull
    request's event cleared both. The commit of 109 is no queued head, so
    109's pr_number alone puts it in the pull-request lane.
    """

    def t(h):
        return "to_timestamp(" + str(base + round(h * 3600)) + ")"

    def null(v):
        if v is None:
            return "NULL"
        if isinstance(v, bool):
            return "true" if v else "false"
        return str(v) if isinstance(v, int) else f"'{v}'"

    def values(rows):
        return ", ".join("(" + ", ".join(t(v[1]) if isinstance(v, tuple) and v[0] == "t" else null(v) for v in row) + ")" for row in rows)

    def at(h):
        return ("t", h)

    builds = [
        # build_id, created, started, finished, status, pr_number, branch, project, commit_sha, merged_pr_number
        (90, at(0.5), at(0.6), at(1.0), "succeeded", 5001, "main", I, "i5001", None),
        (101, at(1.0), at(1.25), at(2.0), "failed", 5001, "main", V, "h5001", None),
        (101, at(1.0), at(2.5), at(3.0), "succeeded", 5001, "main", V, "h5001", None),
        (102, at(1.5), at(1.75), at(2.5), "succeeded", None, "main", V, None, None),
        (103, at(3.0), at(3.5), at(4.0), "succeeded", None, "main", V, "h5003x", 5003),
        (103, at(3.0), at(4.5), at(5.0), "succeeded", None, "main", V, "h5003x", None),
        (105, at(3.0), at(3.25), at(3.9), "succeeded", 5004, "main", V, "h5004", None),
        (106, at(3.0), at(3.1), at(3.8), "succeeded", 5005, "main", V, "h5005", None),
        (111, at(4.0), at(4.1), at(4.8), "succeeded", None, "gitea-mq/batch/701", V, "b701", None),
        (112, at(6.0), at(6.1), at(6.5), "failed", None, "gitea-mq/batch/702", V, "b702", None),
        (113, at(6.0), at(6.1), at(6.6), "cancelled", None, "gitea-mq/batch/702", V, "b702", None),
        (120, at(8.0), at(8.1), at(8.5), "succeeded", None, "main", V, "d120", None),
        (95, at(9.0), at(9.1), at(9.5), "succeeded", None, "main", None, None, None),
        (96, at(9.0), at(9.1), at(9.6), "failed", None, "main", None, None, None),
        (107, at(48.0), at(48.5), at(49.0), "succeeded", 5006, "main", V, "h5006", None),
        (107, at(48.0), at(49.5), at(50.0), "succeeded", 5006, "main", V, "h5006", None),
        (108, at(48.2), at(48.3), at(49.0), "succeeded", None, "main", V, None, None),
        (109, at(48.0), at(48.1), at(48.6), "failed", 5007, "main", V, "h5007x", None),
        (114, at(52.0), at(52.1), at(53.0), "succeeded", None, "gitea-mq/batch/703", V, "b703", None),
        (121, at(56.0), at(56.1), at(56.5), "failed", None, "main", V, "n121", None),
        (115, at(9.2), at(9.3), at(9.6), "succeeded", None, "gitea-mq/batch/704", V, "h5005b", None),
    ]
    attributes = [
        # build_id, attr, status, finished_at, commit_sha, pr_number, project
        (90, "checks.a", "failed", at(1.0), "i5001", 5001, I),
        (101, "checks.a", "failed", at(2.0), "h5001", 5001, V),
        (101, "checks.b", "succeeded", at(2.0), "h5001", 5001, V),
        (101, "checks.a", "succeeded", at(3.0), "h5001", 5001, V),
        (102, "checks.a", "succeeded", at(2.5), "h5002x", 5002, V),
        (103, "checks.a", "succeeded", at(4.0), "h5003x", None, V),
        (105, "checks.a", "succeeded", at(3.9), "h5004", 5004, V),
        (106, "checks.a", "succeeded", at(3.8), "h5005", 5005, V),
        (111, "checks.a", "succeeded", at(4.8), "b701", None, V),
        (112, "checks.c", "failed", at(6.5), "b702", None, V),
        (113, "checks.c", "cancelled", at(6.6), "b702", None, V),
        (120, "checks.a", "succeeded", at(8.5), "d120", None, V),
        (95, "checks.a", "succeeded", at(9.5), "i95", None, I),
        (107, "checks.a", "succeeded", at(49.0), "h5006", 5006, V),
        (108, "checks.a", "succeeded", at(49.0), "h5008", None, V),
        (109, "checks.c", "failed", at(48.6), "h5007x", 5007, V),
        (114, "checks.a", "succeeded", at(53.0), "b703", None, V),
        (121, "checks.c", "dependency_failed", at(56.5), "n121", None, V),
        (115, "checks.a", "succeeded", at(9.6), "h5005b", None, V),
    ]
    queue = [
        # pr, msg, position, head, batch, reason, ts
        (5001, "enqueued PR", 1, "h5001", None, None, at(3.0)),
        (5002, "enqueued PR", 2, "h5002", None, None, at(3.1)),
        (5001, "pr batched", None, None, 701, None, at(3.5)),
        (5002, "pr batched", None, None, 701, None, at(3.5)),
        (5003, "enqueued PR", 1, "h5003", None, None, at(4.5)),
        (5004, "enqueued PR", 2, "h5004", None, None, at(4.6)),
        (5005, "enqueued PR", 3, "h5005", None, None, at(4.7)),
        (5003, "pr batched", None, None, 702, None, at(5.0)),
        (5004, "pr batched", None, None, 702, None, at(5.0)),
        (5005, "pr batched", None, None, 702, None, at(5.0)),
        (5001, "pr dequeued", None, None, 701, "merged", at(5.6)),
        (5002, "pr dequeued", None, None, 701, "merged", at(5.6)),
        (5005, "pr dequeued", None, None, 702, "check_failed", at(7.0)),
        (5003, "pr dequeued", None, None, 702, "merged", at(7.6)),
        (5004, "pr dequeued", None, None, 702, "merged", at(8.6)),
        (5005, "enqueued PR", 1, "h5005b", None, None, at(9.0)),
        (5006, "enqueued PR", 1, "h5006a", None, None, at(49.5)),
        (5006, "pr dequeued", None, None, None, "pushed", at(50.0)),
        (5006, "enqueued PR", 1, "h5006", None, None, at(50.5)),
        (5007, "enqueued PR", 2, "h5007", None, None, at(51.0)),
        (5008, "enqueued PR", 3, "h5008", None, None, at(51.1)),
        (5006, "pr batched", None, None, 703, None, at(51.5)),
        (5007, "pr batched", None, None, 703, None, at(51.5)),
        (5008, "pr batched", None, None, 703, None, at(51.5)),
        (5007, "pr dequeued", None, None, 703, "blocked", at(52.5)),
        (5006, "pr dequeued", None, None, 703, "merged", at(54.6)),
        (5008, "pr dequeued", None, None, 703, "merged", at(54.6)),
    ]
    batches = [
        # batch, msg, build, sha, members, landed, ejected, builds, flaky, ts
        (701, "batch formed", None, None, 2, None, None, None, None, at(3.5)),
        (701, "batch built", 111, "b701", None, None, None, None, None, at(4.8)),
        (701, "batch landed", None, "L701", None, None, None, None, None, at(5.5)),
        (701, "batch done", None, None, None, 2, 0, 1, False, at(5.6)),
        (702, "batch formed", None, None, 3, None, None, None, None, at(5.0)),
        (702, "batch bisecting", 112, None, None, None, None, None, None, at(6.5)),
        (702, "batch landed", None, "L702a", None, None, None, None, None, at(7.5)),
        (702, "batch landed", None, "L702b", None, None, None, None, None, at(8.5)),
        (702, "batch done", None, None, None, 2, 1, 3, False, at(8.6)),
        (703, "batch formed", None, None, 3, None, None, None, None, at(51.5)),
        (703, "batch landed", None, "L703", None, None, None, None, None, at(54.5)),
        (703, "batch done", None, None, None, 2, 1, 1, True, at(54.6)),
    ]
    deploys = [
        # host, kind, closure, previous_closure, commit, hold, release, until, ts
        ("nu", "activation", "cN1", "cN0", None, None, None, None, at(6.0)),
        ("nu", "converged", "cN1", None, "L701", None, None, None, at(6.2)),
        ("alpha", "hold", "cA1", None, "L701", "H1", None, at(12.0), at(8.8)),
        ("alpha", "activation", "cA1", "cA0", None, None, None, None, at(9.0)),
        ("delta", "activation", "cA1", "cD0", None, None, None, None, at(9.5)),
        ("delta", "converged", "cA1", None, None, None, None, None, at(9.7)),
        ("beta", "activation", "cB1", "cB0", None, None, None, None, at(9.8)),
        ("beta", "converged", "cB1", None, "L702b", None, None, None, at(10.0)),
        ("gamma", "hold", "cG1", None, "S900", "H3", None, at(20.0), at(11.0)),
        ("gamma", "activation", "cG1", "cG0", None, None, None, None, at(11.5)),
        ("gamma", "hold", "cG2", None, "L702b", "H4", None, at(30.0), at(12.0)),
        ("gamma", "release", None, None, None, None, "H4", None, at(12.5)),
        ("gamma", "activation", "cG2", "cG1", None, None, None, None, at(13.0)),
        ("gamma", "hold", "cG3", None, "L702b", "H5", None, at(14.0), at(13.5)),
        ("gamma", "activation", "cG3", "cG2", None, None, None, None, at(14.5)),
        ("gamma", "rejected", None, None, "L702b", None, None, None, at(15.0)),
        ("zeta", "activation", "cZ1", "cZ0", None, None, None, None, at(16.0)),
        ("zeta", "activation", "cZ2", "cZ1", None, None, None, None, at(17.0)),
        ("zeta", "activation", "cZ2", "cZ2", None, None, None, None, at(17.2)),
        ("theta", "activation", "cT1", "cT0", None, None, None, None, at(20.0)),
        ("iota", "activation", "cI1", "cI0", None, None, None, None, at(19.0)),
        ("kappa", "activation", "cK1", "cK0", None, None, None, None, at(30.0)),
        ("alpha", "hold", "cA9", None, "L702a", "H6", None, at(60.0), at(50.0)),
        ("lambda", "activation", "cL1", "cL0", None, None, None, None, at(50.0)),
        ("beta", "activation", "cB2", "cB1", None, None, None, None, at(54.8)),
        ("beta", "rejected", None, None, "L703", None, None, None, at(55.0)),
        ("alpha", "hold", "cA2", None, "L703", "H2", None, at(58.0), at(55.5)),
        ("alpha", "activation", "cA2", "cA1", None, None, None, None, at(56.0)),
        ("alpha", "converged", "cA2", None, "L703", None, None, None, at(56.2)),
        ("beta", "activation", "cB3", "cB2", None, None, None, None, at(57.8)),
        ("beta", "converged", "cB3", None, "L703", None, None, None, at(58.0)),
        ("beta", "activation", "cB2", "cB3", None, None, None, None, at(59.0)),
        ("beta", "converged", "cB2", None, "L703", None, None, None, at(59.2)),
        ("delta", "hold", "cD1", None, "P950", "H7", None, at(70.0), at(60.0)),
        ("delta", "activation", "cD1", "cA1", None, None, None, None, at(60.5)),
        ("mu", "activation", "cM1", "cM0", None, None, None, None, at(60.0)),
    ]
    alerts = [
        # rule, instance, host, severity, state, fired_at, ts
        ("HostMemoryPressure", "host_name=zeta", "zeta", "warning", "fired", None, at(17.5)),
        ("HostMemoryPressure", "host_name=zeta", "zeta", "warning", "told", at(17.5), at(17.5 + 1 / 3600)),
        ("HostMemoryPressure", "host_name=zeta", "zeta", "warning", "resolved", at(17.5), at(17.5 + 20 / 60)),
        ("HostMemoryPressure", "host_name=eta", "eta", "warning", "fired", None, at(17.2)),
        ("HostOOMKill", "host_name=theta", "theta", "critical", "fired", None, at(22.0 + 1 / 3600)),
        ("HostOOMKill", "host_name=iota", "iota", "critical", "fired", None, at(18.9)),
        ("LangfuseSendFailing", "host_name=kappa", "kappa", "info", "fired", None, at(30.5)),
        ("FilesystemFull", "host_name=lambda", "lambda", "critical", "fired", None, at(40.0)),
        ("FilesystemFull", "host_name=lambda", "lambda", "critical", "resolved", at(40.0), at(41.0)),
        ("FilesystemFull", "host_name=lambda", "lambda", "critical", "fired", None, at(50.5)),
        ("SystemdUnitFailed", "host_name=alpha,unit=x.service", "alpha", "warning", "fired", None, at(57.0)),
        ("SystemdUnitFailed", "host_name=alpha,unit=x.service", "alpha", "warning", "resolved", at(57.0), at(57.5)),
        ("HostMemoryPressure", "host_name=beta", "beta", "warning", "fired", None, at(59.5)),
        ("HostMemoryPressure", "host_name=beta", "beta", "warning", "resolved", at(59.5), at(60.5)),
        ("RuleSignalMissing", "host_name=mu", "mu", "warning", "fired", None, at(60.5)),
    ]
    evals = [
        # build_id, evaluator, evaluator_version, memory_max_bytes, memory_peak_bytes, wall_ms, exit_status, ts
        (101, "nix-eval-jobs", "2.35.4", 22548578304, 17134026752, 148700, 0, at(1.9)),
        (103, "iets", "0.2.0", 22548578304, 18555000000, 45520, 0, at(3.9)),
        (107, "iets", "0.2.0", 22548578304, 18100000000, 61200, 0, at(48.9)),
    ]
    return [
        'INSERT INTO "ci_build" ("build_id", "created_at", "started_at", "finished_at", "status", "pr_number", "branch", "project", "commit_sha", "merged_pr_number") VALUES ' + values(builds),
        'INSERT INTO "ci_attribute" ("build_id", "attr", "status", "finished_at", "commit_sha", "pr_number", "project") VALUES ' + values(attributes),
        'INSERT INTO "mq_event" ("pr", "msg", "position", "head", "batch", "reason", "ts") VALUES ' + values(queue),
        'INSERT INTO "batch_event" ("batch", "msg", "build", "sha", "members", "landed", "ejected", "builds", "flaky", "ts") VALUES ' + values(batches),
        'INSERT INTO "deploy_record" ("host", "kind", "closure", "previous_closure", "commit", "hold", "release", "until", "ts") VALUES ' + values(deploys),
        'INSERT INTO "alert_event" ("rule", "instance", "host", "severity", "state", "fired_at", "ts") VALUES ' + values(alerts),
        'INSERT INTO "eval_run" ("build_id", "evaluator", "evaluator_version", "memory_max_bytes", "memory_peak_bytes", "wall_ms", "exit_status", "ts") VALUES ' + values(evals),
    ]


def change_flow_expected(encoded, base):
    """change-flow-expected.json's rows at BASE: {"day": n} is the n-th
    daily bin as date_bin returns it (ns), {"at": h} a stored time h hours
    after BASE (us), and {"to": "ms"} the range end a table reads as its ts."""

    def value(v):
        if isinstance(v, dict) and "day" in v:
            return (base + v["day"] * DAY) * 10**9
        if isinstance(v, dict) and "at" in v:
            return (base + round(v["at"] * 3600)) * 10**6
        if isinstance(v, dict) and "to" in v:
            return (base + 3 * DAY) * 1000
        return v

    return {key: [[value(v) for v in row] for row in rows] for key, rows in encoded.items()}


def rows_equal(got, want):
    """Equal row for row; a float within a relative 1e-6 (an absolute
    1e-6 below 1), which admits percentile_cont's estimate and six-digit
    ratios."""

    def same(a, b):
        if isinstance(a, float) or isinstance(b, float):
            return isinstance(a, (int, float)) and isinstance(b, (int, float)) and abs(a - b) <= 1e-6 * max(abs(a), abs(b), 1.0)
        return a == b

    return len(got) == len(want) and all(len(g) == len(w) and all(same(a, b) for a, b in zip(g, w)) for g, w in zip(got, want))


# The bound on ci_attribute: the lanes read ci_build's commit_sha and
# merged_pr_number, so the only query reading ci_attribute is
# failing-checks/0, which lists attributes, and it reads them only between
# the range's start and end.
ATTRIBUTE_READER = "failing-checks/0"
ATTRIBUTE_BOUND = '"finished_at" BETWEEN to_timestamp_millis($__from) AND to_timestamp_millis($__to)'


def attribute_bound_broken(queries):
    """The queries, by <panel>/<index>, that break the bound: any but
    failing-checks/0 reading ci_attribute, or failing-checks/0 without both
    $__from and $__to on its scan."""
    return sorted(key for key, text in queries.items() if '"ci_attribute"' in text and (key != ATTRIBUTE_READER or ATTRIBUTE_BOUND not in text))


# One mutant per join or predicate: the query it changes, the text it
# replaces and the replacement. Each must change that query's rows.
CHANGE_FLOW_MUTANTS = {
    "oldestLanding": ("lead-build-to-land/1", 'ORDER BY l."ts" DESC', 'ORDER BY l."ts" ASC'),
    "firstBuildAnyProject": ("lead-build-to-land/0", '\n         WHERE b."project" = \'cameronraysmith/vanixiets\') AS k', ') AS k'),
    "queueWaitAnyProject": ("queue-wait/4", '\n  AND c."project" = \'cameronraysmith/vanixiets\'', ''),
    "queueWaitOldPredicate": ("queue-wait/4", 'b."pr_number" IS NOT NULL OR b."merged_pr_number" IS NOT NULL OR e."head" IS NOT NULL', 'b."pr_number" IS NOT NULL'),
    "queueWaitBatchBuild": ("queue-wait/4", '\n  AND coalesce(c."branch", \'\') NOT LIKE \'gitea-mq/batch/%\'', ''),
    "firstBuildNoHead": ("recent-changes/0", 'b."merged_pr_number", e."pr"))', 'b."merged_pr_number"))'),
    "firstBuildNoMergedNumber": ("recent-changes/0", 'b."pr_number", b."merged_pr_number", e."pr"', 'b."pr_number", e."pr"'),
    "laneNoBuildNumber": ("ci-failure-ratio/0", 'b."pr_number" IS NOT NULL OR b."merged_pr_number"', 'b."merged_pr_number"'),
    "laneNoMergedNumber": ("ci-failure-ratio/0", ' OR b."merged_pr_number" IS NOT NULL', ''),
    "laneNoQueuedHead": ("ci-failure-ratio/0", ' OR e."head" IS NOT NULL', ''),
    "laneNoBatchBranch": ("ci-failure-ratio/0", "LIKE 'gitea-mq/batch/%'", "LIKE 'gitea-mq/none/%'"),
    "laneRowOnly": ("ci-failure-ratio/0", 'OVER (PARTITION BY b."build_id") AS "numbered"', 'OVER (PARTITION BY b."build_id", b."finished_at") AS "numbered"'),
    "attributionAnyHost": ("recent-changes/0", 'h."host" = a."host" AND h."kind" = \'hold\'', 'h."kind" = \'hold\''),
    "attributionAfterRelease": ("recent-changes/0", 'x."ts" <= a."ts"', 'x."ts" < h."ts"'),
    "attributionAfterExpiry": ("recent-changes/0", ' AND a."ts" < h."until"', ""),
    "sameLandingOnly": ("recent-changes/0", 'l."ts" >= p."landed_at"', 'l."sha" = p."sha"'),
    "everyActivation": ("deploys/0", 'a."closure" <> coalesce(a."previous_closure", \'\')', "true"),
    "windowPlusOneSecond": ("change-failure-rate/0", "<= 7200000000", "<= 7201000000"),
    "anyEarlierDeploy": ("change-failure-rate/0", 'WHERE b."rn" = 1', 'WHERE b."rn" >= 1'),
    "noPriorFiring": ("change-failure-rate/0", 'AND CAST(b."deployed_at" AS BIGINT) - CAST(o."ts" AS BIGINT) <= 86400000000', "AND false"),
    "alertingPathCounted": ("change-failure-rate/0", "NOT IN ('RuleSignalMissing', 'AlertEvaluatorSilent', 'StoreQueryFailing')", "NOT IN ('none')"),
    "infoCounted": ("change-failure-rate/0", "IN ('warning', 'critical')", "IN ('warning', 'critical', 'info')"),
    "laneBatchAfterPr": ("ci-failure-ratio/0", 'WHEN c."branch" LIKE \'gitea-mq/batch/%\' THEN \'merge queue\'\n            WHEN c."numbered" = 1 THEN \'pull request\'', 'WHEN c."numbered" = 1 THEN \'pull request\'\n            WHEN c."branch" LIKE \'gitea-mq/batch/%\' THEN \'merge queue\''),
    "convergedAfterNextActivation": (
        "deploys/1",
        '\n     AND NOT EXISTS (SELECT 1 FROM "devloop"."deploy_record" AS y WHERE y."host" = b."host" AND y."kind" = \'activation\' AND y."ts" > b."ts" AND y."ts" <= v."ts")',
        "",
    ),
    "convergedNullCommit": ("deploys/1", 'v."kind" = \'converged\' AND v."commit" IS NOT NULL', 'v."kind" = \'converged\''),
    "convergedEveryHost": (
        "lead-land-to-converged/1",
        'GROUP BY t."pr", t."landed_at") AS z',
        'CROSS JOIN (SELECT count(DISTINCT "host") AS "hosts" FROM "devloop"."deploy_record" WHERE "kind" = \'converged\' AND "commit" IS NOT NULL '
        'AND "ts" BETWEEN to_timestamp_millis($__from) AND to_timestamp_millis($__to)) AS n\n'
        '      GROUP BY t."pr", t."landed_at", n."hosts"\n      HAVING count(*) = n."hosts") AS z',
    ),
    "convergingNullCommit": ("lead-land-to-converged/2", '"kind" = \'converged\' AND "commit" IS NOT NULL', '"kind" = \'converged\''),
    "convergedQuantileSwap": ("lead-land-to-converged/0", '0.5) AS "p50_s"', '0.9) AS "p50_s"'),
    "deployQuantileSwap": ("lead-land-to-deploy/0", '0.5) AS "p50_s"', '0.9) AS "p50_s"'),
    "restoreQuantileSwap": ("time-to-restore/0", '0.5) AS "p50_s"', '0.9) AS "p50_s"'),
}
