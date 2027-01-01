# The delivery view with the builds of two repositories, whose pull requests
# go through one merge queue and share numbers and check names. The rows lie
# in the day before BASE. They are written after the cases of delivery.py,
# whose rows of the three days after BASE they leave as they are.

O = "sciexp/orbifold"


def two_repositories_fixture(base):
    """The SQL statements writing the second repository's rows, as collector.

    - orbifold's 5001 merges at -18, and vanixiets merges its own 5001 at 5.5;
    - orbifold queues a 5009 three minutes before the batch of vanixiets' 5009
      is formed, and never merges it;
    - checks.a fails in both and later passes in orbifold alone;
    - after orbifold's merge, omega converges on a vanixiets merge, and no
      deployment record names an orbifold commit;
    - no build carries a commit of 5011 or its batch; psi converges on its
      merge commit;
    - checks.t fails and passes at the same moment, in builds 207 and 208;
    - vanixiets merges 5012 at 80, after every deployment.
    """

    def insert(table, columns, rows):
        def cell(column, v):
            if column == "ts" or column.endswith("_at"):
                return f"to_timestamp({base + round(v * 3600)})"
            return "NULL" if v is None else str(v) if isinstance(v, int) else f"'{v}'"

        names = columns.split()
        values = ", ".join("(" + ", ".join(map(cell, names, row)) + ")" for row in rows)
        return f'INSERT INTO "{table}" (' + ", ".join(f'"{name}"' for name in names) + f") VALUES {values}"

    return [
        insert(
            "ci_build",
            "build_id project commit_sha branch pr_number merged_pr_number status created_at started_at finished_at",
            [
                (205, O, "o5009", "pr/5009", 5009, None, "succeeded", -21, -20.9, -20.8),
                (201, O, "o5001", "main", 5001, 5001, "failed", -20, -19.9, -19.5),
                (202, O, "b801", "gitea-mq/batch/801", None, None, "succeeded", -18.8, -18.7, -18.5),
                (204, O, "O801", "main", None, 5001, "succeeded", -17.9, -17.8, -17),
                (203, V, "v5009", "main", None, 5009, "failed", -16, -15.9, -15.5),
                (206, V, "b802", "gitea-mq/batch/802", None, None, "succeeded", -14.8, -14.7, -14.5),
                (207, V, "v5009", "main", None, 5009, "failed", -15.2, -15.2, -15),
                (208, V, "v5009", "main", None, 5009, "succeeded", -15.1, -15.1, -15),
                (209, V, "v5012", "main", 5012, None, "succeeded", 79, 79.1, 79.2),
            ],
        ),
        insert(
            "ci_attribute",
            "build_id project commit_sha attr status finished_at",
            [
                (201, O, "o5001", "checks.a", "failed", -19.5),
                (204, O, "O801", "checks.a", "succeeded", -17),
                (203, V, "v5009", "checks.a", "failed", -15.5),
                (207, V, "v5009", "checks.t", "failed", -15),
                (208, V, "v5009", "checks.t", "succeeded", -15),
            ],
        ),
        insert(
            "mq_event",
            "pr msg head batch reason ts",
            [
                (5001, "enqueued PR", "o5001", None, None, -19),
                (5001, "pr batched", None, 801, None, -18.9),
                (5001, "pr dequeued", None, 801, "merged", -18),
                (5009, "enqueued PR", "v5009", None, None, -15),
                (5009, "enqueued PR", "o5009", None, None, -14.95),
                (5009, "pr batched", None, 802, None, -14.9),
                (5009, "pr dequeued", None, 802, "merged", -14),
                (5011, "enqueued PR", "n5011", None, None, -6 - 50 / 60),
                (5011, "pr batched", None, 803, None, -6 - 49 / 60),
                (5011, "pr dequeued", None, 803, "merged", -6),
                (5012, "enqueued PR", "v5012", None, None, 79.5),
                (5012, "pr batched", None, 804, None, 79.6),
                (5012, "pr dequeued", None, 804, "merged", 80),
            ],
        ),
        insert(
            "batch_event",
            "batch msg sha ts",
            [
                (801, "batch formed", None, -18.9),
                (801, "batch built", "b801", -18.5),
                (801, "batch landed", "O801", -18),
                (802, "batch formed", None, -14.9),
                (802, "batch built", "b802", -14.5),
                (802, "batch landed", "V802", -14),
                (803, "batch formed", None, -6 - 49 / 60),
                (803, "batch landed", "N803", -6),
                (804, "batch formed", None, 79.6),
                (804, "batch landed", "V804", 80),
            ],
        ),
        insert(
            "deploy_record",
            "host kind closure commit ts",
            [("omega", "converged", "cO1", "V802", -13), ("psi", "converged", "cP1", "N803", -5)],
        ),
    ]


def exports_fixture(base):
    """The rows that connect orbifold's merges with the servers, as collector.

    Servers record the commit of the public repository, and export names it
    for each push to orbifold's main:

    - 5001 changes the servers. None takes its own public commit; omega takes
      a later one, 8 hours after the merge;
    - 5013 changes nothing on them and names the public commit of 5001;
    - 5014 changes them and reaches omega after 1 hour;
    - 5015 changes them after every deployment;
    - 5016 has no row, although omega's commit is newer.
    """
    merges = [
        # pull request, batch, landed commit, hour of the merge
        (5016, 807, "O807", -19),
        (5013, 805, "O805", -17),
        (5014, 806, "O806", -11),
        (5015, 808, "O808", 81),
    ]
    exports = [
        # source_commit, public_commit, changed, hour
        ("O801", "P801", True, -17.9),
        ("O805", "P801", False, -16.9),
        ("O806", "P806", True, -10.9),
        ("O808", "P808", True, 81.1),
    ]

    def t(h):
        return f"to_timestamp({base + round(h * 3600)})"

    def rows(template, items):
        return ", ".join(template(*item) for item in items)

    return [
        'INSERT INTO "ci_build" ("build_id", "project", "commit_sha", "branch", "status", "created_at", "started_at", "finished_at") VALUES '
        + rows(lambda pr, batch, sha, h: f"({pr - 4700}, '{O}', '{sha}', 'main', 'succeeded', {t(h)}, {t(h)}, {t(h + 0.1)})", merges),
        'INSERT INTO "batch_event" ("batch", "msg", "sha", "ts") VALUES ' + rows(lambda pr, batch, sha, h: f"({batch}, 'batch landed', '{sha}', {t(h)})", merges),
        'INSERT INTO "mq_event" ("pr", "msg", "head", "batch", "reason", "ts") VALUES '
        + rows(
            lambda pr, batch, sha, h: f"({pr}, 'enqueued PR', '{sha}', NULL, NULL, {t(h - 0.5)}), "
            f"({pr}, 'pr dequeued', NULL, {batch}, 'merged', {t(h)})",
            merges,
        ),
        'INSERT INTO "export" ("project", "source_commit", "public_commit", "changed", "ts") VALUES '
        + rows(lambda source, public, changed, h: f"('vanixiets', '{source}', '{public}', {str(changed).lower()}, {t(h)})", exports),
        f"""INSERT INTO "deploy_record" ("host", "kind", "closure", "commit", "ts") VALUES ('omega', 'converged', 'cO2', 'P806', {t(-10)})""",
    ]


# The rows once orbifold's merges are connected: the last columns of
# recent-changes/0 for orbifold's merges, newest first, and the other queries.
EXPORTS_CHANGES = [
    ["orbifold #5014", {"ny": -10}, {"ny": -10}, 1],
    ["orbifold #5013", "servers unchanged", "servers unchanged", None],
    ["orbifold #5001", {"ny": -10}, {"ny": -10}, 1],
    ["orbifold #5016", "not recorded", "not recorded", None],
]
EXPORTS_EXPECTED = {
    "lead-land-to-deploy/0": ((-24, 0), [[{"day": -1}, 8.0]]),
    "lead-land-to-converged/1": ((-24, 0), [[{"day": -1}, 5.9]]),
    "tile-deploy/0": ((-24, -16), [[{"to": "ms"}, 28800.0]]),
}
# Hours in which only orbifold's 5015 merged, which no server runs.
EXPORTED_HOURS = (80.5, 82)

EXPORTS_MUTANTS = {
    "publicCommitIgnored": ("lead-land-to-deploy/0", 'coalesce(s."public_commit", b."sha")', 'b."sha"'),
    "ownPublicCommitOnly": ("tile-deploy/0", 'l."ts" >= p."landed_at"', 'l."ts" = p."landed_at"'),
    "unchangedCounted": ("lead-land-to-deploy/0", 'coalesce(p."changed", true) AND ', ""),
    "unchangedConverged": ("lead-land-to-converged/1", 'coalesce(p."changed", true) AND ', ""),
    "unexportedCounted": ("lead-land-to-deploy/0", ' AND l."exported" = (p."changed" IS NOT NULL)', ""),
}


# The range of each query, in hours after BASE, and its rows in the encoding
# of delivery-expected.json. In the day before BASE omega deploys vanixiets'
# 5009 after 1 hour, and nu, alpha and beta after 20.2, 23 and 24. The merge
# of 5011 reaches psi after 1 hour. The table's range also holds the first
# day's merges up to 6.
TWO_REPOSITORIES_EXPECTED = {
    "recent-changes/0": (
        (-24, 6),
        [
            [{"at": 5.5}, 0, "vanixiets #5001", {"ny": 1}, {"ny": 3}, {"ny": 5.5}, "L701", {"ny": 6.2}, {"ny": 10}, 3, {"to": "ms"}],
            [{"at": 5.5}, 0, "vanixiets #5002", {"ny": 1.5}, {"ny": 3.1}, {"ny": 5.5}, "L701", {"ny": 6.2}, {"ny": 10}, 3, {"to": "ms"}],
            [{"at": -6}, 0, "#5011", "not recorded", {"ny": -6.8333333}, {"ny": -6}, "N803", {"ny": -5}, {"ny": -5}, 1, {"to": "ms"}],
            [{"at": -14}, 0, "vanixiets #5009", {"ny": -16}, {"ny": -15}, {"ny": -14}, "V802", {"ny": -13}, {"ny": 10}, 4, {"to": "ms"}],
            [{"at": -18}, 0, "orbifold #5001", {"ny": -20}, {"ny": -19}, {"ny": -18}, "O801", "not recorded", "not recorded", None, {"to": "ms"}],
        ],
    ),
    "failing-checks/0": (
        (-24, 0),
        [
            [0, "checks.a", "vanixiets", "failed", 1, {"ny": -15.5}, "no", {"to": "ms"}],
            [0, "checks.a", "orbifold", "failed", 1, {"ny": -19.5}, "yes", {"to": "ms"}],
            [0, "checks.t", "vanixiets", "failed", 1, {"ny": -15}, "yes", {"to": "ms"}],
        ],
    ),
    "lead-build-to-land/1": ((-24, 0), [[{"day": -1}, 2.0]]),
    "lead-enqueue-to-land/0": ((-24, 0), [[{"day": -1}, 60.0]]),
    "merge-queue-wait/0": ((-24, 0), [[{"day": -1}, 6.0]]),
    "requeues/0": ((-24, 0), [[{"day": -1}, 0]]),
    "lead-land-to-deploy/0": ((-24, 0), [[{"day": -1}, 20.2]]),
    "lead-land-to-converged/0": ((-24, 0), [[{"day": -1}, 1.0]]),
    "tile-build/0": ((-16, 0), [[{"to": "ms"}, 7200.0]]),
    "tile-deploy/0": ((-24, 0), [[{"to": "ms"}, 72720.0]]),
}
# Hours in which only orbifold's 5001 merged: its deployment is unknown, not
# missing.
UNLINKED_HOURS = (-24, -16)
# Hours in which only vanixiets' 5012 merged, which no server runs.
UNDEPLOYED_HOURS = (78, 82)

TWO_REPOSITORIES_MUTANTS = {
    "firstBuildByNumber": ("recent-changes/0", ' AND b."project" = p."project"', ""),
    "queuedByNumber": ("recent-changes/0", ' AND e."project" = p."project"', ""),
    "deployedByNumber": ("recent-changes/0", ' AND h."project" = p."project"', ""),
    "deployedByAnyMerge": ("recent-changes/0", '(l."project" = p."project" OR ', "(true OR "),
    "ownBatchLeftOut": ("recent-changes/0", ' OR l."batch" = p."batch"', ""),
    "unlinkedNotYet": ("recent-changes/0", "THEN 'not recorded' ELSE", "THEN 'not yet' ELSE"),
    "checksOfBoth": ("failing-checks/0", 'CAST(a."project" AS STRING) AS "project", last_value(', f"'{O}' AS \"project\", last_value("),
    "checkTieToEarlierBuild": ("failing-checks/0", 'a."finished_at", a."build_id")', 'a."finished_at", a."build_id" DESC)'),
    "checkByName": ("failing-checks/0", ' AND m."project" = f."project"', ""),
    "leadByNumber": ("lead-build-to-land/1", ' AND b."project" = p."project"', ""),
    "enqueueByNumber": ("lead-enqueue-to-land/0", ' AND e."project" = p."project"', ""),
    "waitByNumber": ("merge-queue-wait/0", ' AND e."project" = b."project"', ""),
    "requeuedByNumber": ("requeues/0", 'DESC), \'\') AS "project"', 'DESC), \'\') = \'\' AS "project"'),
    "deployLeadAnyMerge": ("lead-land-to-deploy/0", '(l."project" = p."project" OR ', "(true OR "),
    "convergedAnyMerge": ("lead-land-to-converged/0", '(l."project" = p."project" OR ', "(true OR "),
    "tileBuildByNumber": ("tile-build/0", ' AND b."project" = p."project"', ""),
    "tileDeployAnyMerge": ("tile-deploy/0", '(l."project" = p."project" OR ', "(true OR "),
    "tileOwnBatchLeftOut": ("tile-deploy/0", ' OR l."batch" = p."batch"', ""),
}
