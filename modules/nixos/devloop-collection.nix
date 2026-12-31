# Dev-loop collection on magnetite (S2). One allow-list,
# flake.lib.otelCollectorSchema.devloop.tables (schema.nix, design D3),
# decides every stored column; this module renders from it the store's
# table statements and ingest pipelines (D5) and nixbot's export queries
# and column grants (D6, D10), and flake.modules.nixos.devloop-collection
# hands the statements and pipelines to greptimedb-schema
# (modules/nixos/greptimedb.nix). abandonMarker is the error nixbot's local
# patch wrote for an abandoned attribute (D13) until 2026-11-25, when the
# patch was removed with best-effort Mac checks; the attribute query derives
# `abandoned` from it so that rows written before then still read as
# abandoned if exported again. It can go once nixbot's retention (90 days by
# default) has deleted those rows. checks.x86_64-linux.devloop-queries runs
# the queries and grants against the nixbot input's migrations (D14, D15).
# The NixOS module also creates the two readers' roles and their column
# grants, and the collector's six source receivers, each stamping its rows
# for the ingress role's `routing/logs` (D4, D6, D7, D9, D10);
# vmTests.x86_64-linux.devloop-ingest and devloop-ingest-flow run them
# against a real store.
# It also runs release-record, which reads the releases on the `deploy`
# branch and its head from the forge into two files the collector ships.
{ config, lib, ... }:
let
  inherit (config.flake.lib.otelCollectorSchema.devloop) tables;
  inherit (config.flake.lib) fleetConvergence;

  abandonMarker = "not finished when the required attributes had settled";

  # The PostgreSQL major nixbot runs on magnetite (16.15, read 2026-10-21 by
  # `nix eval --raw .#nixosConfigurations.magnetite.config.services.postgresql.package.version`).
  # checks.x86_64-linux.devloop-queries runs nixpkgs' postgresql_<major>, so it
  # reads no NixOS configuration, and the assertion below binds the constant
  # to the package of every host importing this module.
  # Held back: PostgreSQL stays at 16, which magnetite's stateVersion selects,
  # because a new major cannot read the data directory of the old one.
  # Open: whether a dump of magnetite's databases restores into 18.
  # Next: rehearse it with vmTests.x86_64-linux.postgresql-backup-restore, then
  # change this constant, the service's package and the data together. 16 is
  # supported until November 2028.
  postgresqlMajor = "16";

  # Every identifier is double-quoted: `status` is a reserved word in
  # GreptimeDB 1.2.1's parser (logs/s2/spike-dedup.md, DDL), and quoting all
  # of them removes the class.
  quote = name: ''"${name}"'';
  sqlLiteral = text: "'${lib.replaceStrings [ "'" ] [ "''" ] text}'";

  # The bytes Nix's shortest announcement of a build adds to the store path it
  # names. nixbot's log of an attribute opens with one when Nix had anything
  # to build for it, and holds only the upload's line when Nix fetched the
  # output; checks.x86_64-linux.devloop-queries compares it with Nix's own.
  buildNoticeBytes = builtins.stringLength "this derivation will be built:\n  \n";

  # Columns taken from the OTLP record's Timestamp, nanoseconds since the
  # epoch (src/servers/src/otlp/logs.rs:153-156), rather than from a string
  # attribute: the journal's __REALTIME_TIMESTAMP (design D7).
  recordTimestamps = {
    batch_event = [ "ts" ];
    mq_event = [ "ts" ];
    login_event = [ "ts" ];
  };

  # The table statements and ingest pipelines, rendered by
  # flake.lib.greptimedbLogTable (modules/lib/greptimedb-log-table.nix), the
  # renderer agent.session_event shares.
  rendered = lib.mapAttrs (
    name: table:
    config.flake.lib.greptimedbLogTable {
      inherit name table;
      recordTimestamps = recordTimestamps.${name} or [ ];
    }
  ) tables;
  ddl = lib.mapAttrs (_: table: table.ddl) rendered;
  # CREATE TABLE IF NOT EXISTS leaves an existing table as it is, so each
  # table's ALTERs follow it and add a column the allow-list gained.
  statements = lib.mapAttrs (_: table: [ table.ddl ] ++ table.alters) rendered;
  pipelines = lib.mapAttrs (_: table: table.pipeline) rendered;

  # The nixbot side (design D6): the SQL expression behind each alias of the
  # tables read from it, over nixbot's schema at the pinned input.
  sources = {
    ci_attribute = {
      from = "build_attributes a JOIN builds b ON b.id = a.build_id JOIN projects p ON p.id = b.project_id";
      selects = {
        build_id = "b.id";
        attr = "a.attr";
        system = "a.system";
        status = "a.status";
        cached = "a.cached";
        abandoned = "(a.status = 'ignored_failure' AND a.error IS NOT DISTINCT FROM ${sqlLiteral abandonMarker})";
        # A heuristic on the length of nixbot's log: whether it is long
        # enough to name the attribute's derivation as one to build. A fetch
        # that Nix announces is as long, so a query for builds also excludes
        # `cached`. nixbot stores 0 for a log it has no size of, so a build
        # whose log it lost reads false, as a download. Null, never false,
        # where a length to compare is missing, and such a row is not judged.
        built = "(a.log_size >= octet_length(a.drv_path) + ${toString buildNoticeBytes})";
        drv_path = "a.drv_path";
        outputs_out = "a.outputs ->> 'out'";
        started_at = "a.started_at";
        finished_at = "a.finished_at";
        eval_wall_ms = "a.eval_wall_ms";
        eval_alloc_bytes = "a.eval_alloc_bytes";
        commit_sha = "b.commit_sha";
        branch = "b.branch";
        pr_number = "b.pr_number";
        project = "p.owner || '/' || p.name";
      };
    };
    # nixbot reuses a build for an identical tree; a push (to main or a
    # batch branch) that takes over a pull request's build clears
    # pr_number, keeps the number in merged_pr_number and replaces branch
    # (Mic92/nixbot@f15752b7:nixbot/nixbot/queries/builds.sql:13-22). With
    # commit_sha it classifies the build's lane without ci_attribute.
    ci_build = {
      from = "builds b JOIN projects p ON p.id = b.project_id";
      selects = {
        build_id = "b.id";
        created_at = "b.created_at";
        started_at = "b.started_at";
        finished_at = "b.finished_at";
        eval_duration_ms = "b.eval_duration_ms";
        status = "b.status";
        pr_number = "b.pr_number";
        branch = "b.branch";
        project = "p.owner || '/' || p.name";
        commit_sha = "b.commit_sha";
        merged_pr_number = "b.merged_pr_number";
      };
    };
    # The builds cannot say what main's state is. A push whose files nixbot
    # has built already gets no build of its own. A second pull request
    # with the content of an older one takes over that one's build, which then
    # reads as a build of a push to main. The work queue names every push that
    # GitHub reported, and, for each finished build, every commit it stands
    # for (`rev` of a `build_finished` delivery).
    #
    # The ten newest pushes are enough. A row is never changed later: a build
    # that runs, or runs again, has no `judged` row, and its next one has a
    # later time. nixbot builds no commit marked [skip ci].
    #
    # A step is an effect of kind `push` that ran for the default branch: a
    # `check` of the same name only shows that it can be built. One that was
    # skipped, cancelled or waited for a failed one has no row. `texts`,
    # `findings` and `brought_by` are what a failed check of texts reported.
    main_event = {
      from = ''
        (WITH event AS MATERIALIZED (
          SELECT * FROM ${queueView}
        ), push AS (
          SELECT p.id AS project_id, p.default_branch, p.owner || '/' || p.name AS project, w.*
          FROM projects p CROSS JOIN LATERAL (
            SELECT created_at AS pushed_at, commit_sha, subject, actor
            FROM event
            WHERE kind = 'change' AND forge = p.forge AND forge_repo_id = p.forge_repo_id AND branch = p.default_branch
              AND NOT of_request AND NOT of_tag AND NOT skip_ci
            ORDER BY created_at DESC, id DESC LIMIT 10
          ) w
          WHERE p.enabled
        ), finished AS (
          SELECT build_id, commit_sha, max(created_at) AS told_at
          FROM event
          WHERE kind = 'build_finished' AND NOT of_request
          GROUP BY 1, 2
        ), verdict AS (
          SELECT DISTINCT ON (s.project_id, s.commit_sha) s.*, b.id AS build_id, b.number, b.status,
            b.effects_branch = s.default_branch AND b.effects_pr_number IS NULL AS steps_ran,
            greatest(s.pushed_at, b.finished_at, f.told_at) AS ts
          FROM push s
          JOIN builds b ON b.project_id = s.project_id
          LEFT JOIN finished f ON f.build_id = b.id AND f.commit_sha = s.commit_sha
          WHERE b.commit_sha = s.commit_sha OR f.build_id IS NOT NULL
          ORDER BY s.project_id, s.commit_sha, s.pushed_at DESC, b.id DESC
        )
        SELECT 'moved' AS kind, project, commit_sha, NULL AS step, subject, actor, pushed_at, NULL AS status,
          NULL::bigint AS number, NULL::bigint AS checks, NULL::bigint AS failed, NULL AS failing,
          NULL AS texts, NULL::bigint AS findings, NULL AS brought_by, pushed_at AS ts
        FROM push
        UNION ALL
        SELECT 'judged', v.project, v.commit_sha, NULL, v.subject, v.actor, v.pushed_at, v.status, v.number, n.checks, n.failed, n.failing, NULL, NULL, NULL, v.ts
        FROM verdict v CROSS JOIN LATERAL (
          SELECT count(*) AS checks, count(*) FILTER (WHERE a.bad) AS failed,
            string_agg(regexp_replace(a.attr, '^checks\.[^.]+\.', '''), ', ' ORDER BY a.attr) FILTER (WHERE a.bad AND a.place <= 5) AS failing
          FROM (
            SELECT attr, bad, row_number() OVER (PARTITION BY bad ORDER BY attr) AS place
            FROM (
              SELECT attr, status IN ('failed', 'failed_eval', 'dependency_failed', 'cached_failure') AS bad
              FROM build_attributes WHERE build_id = v.build_id
            ) x
          ) a
        ) n
        WHERE v.status IN ('succeeded', 'failed')
        UNION ALL
        SELECT 'stepped', v.project, v.commit_sha, e.name, v.subject, v.actor, v.pushed_at, e.status, v.number, NULL, NULL, NULL,
          t.texts, t.findings, t.brought_by, greatest(v.pushed_at, e.finished_at)
        FROM verdict v JOIN effect_runs e ON e.build_id = v.build_id
        LEFT JOIN ${textsView} t ON t.build_id = e.build_id AND t.step = e.name AND e.status = 'failed'
        WHERE v.status = 'succeeded' AND v.steps_ran AND e.kind = 'push' AND e.status IN ('succeeded', 'failed')) m'';
      selects = {
        project = "m.project";
        kind = "m.kind";
        commit_sha = "m.commit_sha";
        step = oneLine "m.step";
        subject = "m.subject";
        actor = "m.actor";
        pushed_at = "m.pushed_at";
        status = "m.status";
        build_number = "m.number";
        checks = "m.checks";
        failed = "m.failed";
        failing = "left(${oneLine "m.failing"}, 300)";
        texts = "m.texts";
        findings = "m.findings";
        brought_by = "m.brought_by";
        ts = "m.ts";
      };
    };
    # The runs a repository's own schedule started. nixbot closes a run that
    # its restart cut off as failed. effect_runs keeps every run, and only
    # effect_runs_project_idx (project_id, started_at DESC) finds the recent
    # ones: hence the bound on `started_at`, and OFFSET 0, without which
    # PostgreSQL may join the other way round and read all of another index.
    # nixbot stops a step after 3 h. A run that started over 2 days before
    # the collector reads it is lost.
    scheduled_run = {
      from = ''
        projects p CROSS JOIN LATERAL (
          SELECT schedule_name, name, status, finished_at
          FROM effect_runs
          WHERE project_id = p.id AND kind = 'schedule' AND started_at >= now() - interval '2 days'
          OFFSET 0
        ) e'';
      selects = {
        project = "p.owner || '/' || p.name";
        schedule = oneLine "e.schedule_name";
        step = oneLine "e.name";
        status = "e.status";
        ts = "e.finished_at";
      };
    };
  };

  # Text that somebody else wrote, fit for a line of a post: control
  # characters and those that turn the reading direction become spaces.
  oneLine =
    expression:
    "regexp_replace(${expression}, '[\\u0001-\\u001f\\u007f-\\u009f\\u200b-\\u200f\\u2028-\\u202e\\u2060-\\u206f\\ufeff]', ' ', 'g')";

  # Every value is text with a null as '', and every timestamp the cursor's
  # text form, so neither the cursor nor the pipeline's input depends on how
  # the receiver's driver stringifies a column type.
  asText =
    column: expression:
    if column.type == "timestamp" then
      "coalesce(to_char(${expression} AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS.US\"Z\"'), '')"
    else
      "coalesce((${expression})::text, '')";

  queries = lib.mapAttrs (
    name: source:
    lib.concatStringsSep "\n" [
      "SELECT '' AS ${quote "body"},"
      (lib.concatMapStringsSep ",\n" (
        column: "  ${asText column source.selects.${column.name}} AS ${quote column.name}"
      ) tables.${name}.columns)
      "FROM ${source.from}"
      "WHERE ${
        source.selects.${tables.${name}.timeIndex}
      } >= least($1::timestamptz, now() - interval '5 minutes')"
      "ORDER BY ${source.selects.${tables.${name}.timeIndex}}"
      "LIMIT 10000"
    ]
  ) sources;

  # Column grants (design D10). build_attributes.error is granted to the
  # collector because `abandoned` reads it; the SELECT list, regulated by
  # devloop-queries, keeps it out of the store.
  grants = {
    opentelemetry-collector = {
      builds = [
        "id"
        "project_id"
        "number"
        "commit_sha"
        "branch"
        "pr_number"
        "merged_pr_number"
        "status"
        "created_at"
        "started_at"
        "finished_at"
        "eval_duration_ms"
        "effects_branch"
        "effects_pr_number"
      ];
      build_attributes = [
        "build_id"
        "attr"
        "system"
        "status"
        "cached"
        "error"
        "drv_path"
        "outputs"
        "started_at"
        "finished_at"
        "eval_wall_ms"
        "eval_alloc_bytes"
        "log_size"
      ];
      projects = [
        "id"
        "forge"
        "forge_repo_id"
        "owner"
        "name"
        "default_branch"
        "enabled"
      ];
      effect_runs = [
        "project_id"
        "build_id"
        "kind"
        "schedule_name"
        "name"
        "status"
        "started_at"
        "finished_at"
      ];
    };
    devloop-reconcile = {
      builds = [
        "id"
        "branch"
        "finished_at"
      ];
      build_attributes = [
        "build_id"
        "attr"
        "finished_at"
      ];
    };
  };

  # What the collector may know of nixbot's work queue and of the ends of its
  # steps' logs. nixbot decides what `payload` holds, and a log may hold
  # anything, so the role reads these views and never the columns.
  #
  # PostgreSQL refuses to change a column or drop a table that a view reads,
  # and nixbot migrates its tables as it starts. So the view reads a function,
  # whose text PostgreSQL does not bind to its table: a migration always
  # passes, and one that takes a column away breaks this reading alone.
  # The function runs with the rights of the table's owner, not of postgres,
  # because whoever owns the table can make reading it run code.
  queueView = "devloop.work_queue_event";
  textsView = "devloop.text_check";
  viewColumns = [
    "effect_runs.error"
    "work_queue.created_at"
    "work_queue.id"
    "work_queue.kind"
    "work_queue.payload"
  ];
  ownedView =
    {
      view,
      function,
      table,
      returns,
      query,
    }:
    ''
      CREATE FUNCTION ${function}()
      RETURNS TABLE (
        ${returns}
      )
      LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp
      AS $function$
      ${query}$function$;
      DO $do$ BEGIN
        EXECUTE format('ALTER FUNCTION ${function}() OWNER TO %I',
          (SELECT tableowner FROM pg_tables WHERE schemaname = 'public' AND tablename = '${table}'));
      END $do$;
      REVOKE ALL ON FUNCTION ${function}() FROM PUBLIC;
      CREATE VIEW ${view} AS SELECT * FROM ${function}();
      GRANT EXECUTE ON FUNCTION ${function}() TO "opentelemetry-collector";
      GRANT SELECT ON ${view} TO "opentelemetry-collector";
    '';
  queueViewSql = ownedView {
    view = queueView;
    function = "devloop.read_work_queue";
    table = "work_queue";
    returns = ''
      kind text, id bigint, created_at timestamptz, commit_sha text, of_request boolean, of_tag boolean,
      forge text, forge_repo_id text, branch text, actor text, subject text, skip_ci boolean, build_id bigint
    '';
    query = ''
      SELECT 'change', id, created_at, payload ->> 'commit_sha', payload ->> 'pr_number' IS NOT NULL, payload ->> 'tag' IS NOT NULL,
        payload ->> 'forge', payload ->> 'forge_repo_id', payload ->> 'branch',
        regexp_replace(${oneLine "payload ->> 'actor'"}, '^[a-z]+:', '''),
        nullif(trim(left(${oneLine "split_part(payload ->> 'commit_message', chr(10), 1)"}, 100)), '''),
        coalesce(payload ->> 'commit_message', ''') ~* '\[(skip ci|ci skip)\]', NULL
      FROM public.work_queue
      WHERE kind = 'change'
      UNION ALL
      SELECT 'build_finished', id, created_at, payload ->> 'rev', payload ->> 'pr_number' IS NOT NULL, NULL,
        NULL, NULL, NULL, NULL, NULL, NULL, (payload ->> 'build_id')::bigint
      FROM public.work_queue
      WHERE kind = 'deliver' AND payload ->> 'kind' = 'build_finished'
    '';
  };

  # What a failed check of the texts on main reported: its name, the kind of
  # result, the number of findings and the commit that brought them, and
  # nothing else of the log. nixbot keeps at most the last eight different
  # lines of a failed step's log in `error`, and writes its own line on the
  # exit code behind them. The step's last line counts only when it is the
  # report, whole and under the step's own name: the texts it quotes before
  # that may hold such a line too.
  textsViewSql = ownedView {
    view = textsView;
    function = "devloop.read_text_checks";
    table = "effect_runs";
    returns = "build_id bigint, step text, texts text, findings bigint, brought_by text";
    query = ''
      SELECT r.build_id, r.name, CASE WHEN m.report[4] IS NULL THEN 'findings' ELSE m.report[4] END,
        m.report[2]::bigint, m.report[3]
      FROM public.effect_runs r CROSS JOIN LATERAL (
        SELECT regexp_match(r.error, '(?:^|\n)texts-of-main: ([a-z0-9][a-z0-9-]{0,39}) (?:findings=([1-9][0-9]{0,5}) commit=([0-9a-f]{40})|(not-judged))(?:\nerror: [^\n]* failed with exit code -?[0-9]+)?$') AS report
      ) m
      WHERE r.kind = 'push' AND r.status = 'failed' AND r.name LIKE '%check-texts-of-%'
        AND (r.name = 'check-texts-of-' || m.report[1] OR r.name LIKE '%.check-texts-of-' || m.report[1])
    '';
  };

  viewsSql = ''
    BEGIN;
    DROP SCHEMA IF EXISTS devloop CASCADE;
    CREATE SCHEMA devloop;
    GRANT USAGE ON SCHEMA devloop TO "opentelemetry-collector";
    ${queueViewSql}
    ${textsViewSql}
    COMMIT;
  '';

  grantSql =
    lib.concatStringsSep "\n" (
      lib.concatLists (
        lib.mapAttrsToList (
          role:
          lib.mapAttrsToList (
            table: columns:
            "GRANT SELECT (${lib.concatMapStringsSep ", " quote columns}) ON ${quote table} TO ${quote role};"
          )
        ) grants
      )
    )
    + "\n"
    + viewsSql;

  # The keys gitea-mq's batch lines keep (design D7): batch_event's columns
  # other than its time index, which is the journal's timestamp.
  batchEventKeys = lib.filter (name: name != tables.batch_event.timeIndex) (
    map (column: column.name) tables.batch_event.columns
  );

  # The keys gitea-mq's queue records keep (gitea-mq-queue-records.patch):
  # mq_event's columns other than its time index, the journal's timestamp.
  mqEventKeys = lib.filter (name: name != tables.mq_event.timeIndex) (
    map (column: column.name) tables.mq_event.columns
  );

  # The queue records' messages; in the grep the closing quote leaves out the
  # poller's `enqueued PR from <source>`.
  mqEventMessages = lib.concatStringsSep "|" [
    "enqueued PR"
    "pr batched"
    "pr dequeued"
  ];
  mqEventGrep = ''msg="(${mqEventMessages})"'';

  # The keys nixbot's `evaluation finished` lines keep
  # (nixbot-evaluation-record.patch): every eval_run column, ts included,
  # which is the record's own `ts`, nixbot's JSON formatter's timestamp.
  evalRunKeys = map (column: column.name) tables.eval_run.columns;

  # The three questions devloop answers for the past week (design D8), run in
  # devloop-ingest's documentedQueries case and at acceptance.
  # percentile_cont is DataFusion's exact, interpolating percentile.
  # A timestamp cast to BIGINT is its microseconds.
  questions = {
    # Seconds from `batch formed` to `batch done` per batch; a bisected
    # batch's repeated `batch landed` rows are not the endpoint.
    formationToLand = ''
      SELECT f."batch" AS "batch",
             CAST(CAST(d."ts" AS BIGINT) - CAST(f."ts" AS BIGINT) AS DOUBLE) / 1000000.0 AS "formation_to_land_s"
      FROM "batch_event" AS f
      JOIN "batch_event" AS d ON d."batch" = f."batch"
      WHERE f."msg" = 'batch formed'
        AND d."msg" = 'batch done'
        AND d."ts" >= now() - INTERVAL '7 days'
      ORDER BY f."batch"
    '';
    # The CI queue wait of pull-request builds, in seconds, over each
    # build's first attempt: nixbot's restart resets started_at and
    # finished_at and keeps created_at (Mic92/nixbot@d020013fa:
    # nixbot/nixbot/db_gen/maintenance.py:96-123), so a rerun is a second row
    # of the build, the one with the later finished_at, whose wait is inflated.
    # A pull-request build is one the delivery view puts in its
    # pull-request lane: not on a merge-queue batch branch, with pr_number
    # or merged_pr_number on any of its rows, or building a queued head.
    queueWait = ''
      SELECT percentile_cont(CAST(CAST(c."started_at" AS BIGINT) - CAST(c."created_at" AS BIGINT) AS DOUBLE) / 1000000.0, 0.5) AS "p50_s",
             percentile_cont(CAST(CAST(c."started_at" AS BIGINT) - CAST(c."created_at" AS BIGINT) AS DOUBLE) / 1000000.0, 0.9) AS "p90_s",
             percentile_cont(CAST(CAST(c."started_at" AS BIGINT) - CAST(c."created_at" AS BIGINT) AS DOUBLE) / 1000000.0, 0.99) AS "p99_s",
             count(*) AS "builds"
      FROM (SELECT b."created_at", b."started_at", b."finished_at", b."branch",
                   row_number() OVER (PARTITION BY b."build_id" ORDER BY b."finished_at") AS "attempt",
                   max(CASE WHEN b."pr_number" IS NOT NULL OR b."merged_pr_number" IS NOT NULL OR e."head" IS NOT NULL THEN 1 ELSE 0 END) OVER (PARTITION BY b."build_id") AS "numbered"
            FROM "ci_build" AS b
            LEFT JOIN (SELECT DISTINCT "head" FROM "mq_event" WHERE "msg" = 'enqueued PR') AS e ON e."head" = b."commit_sha") AS c
      WHERE c."attempt" = 1
        AND coalesce(c."branch", ''') NOT LIKE 'gitea-mq/batch/%'
        AND c."numbered" = 1
        AND c."started_at" IS NOT NULL
        AND c."created_at" IS NOT NULL
        AND c."finished_at" >= now() - INTERVAL '7 days'
    '';

    # Per build, `failed` when any row that is neither abandoned nor of a
    # flaky drv_path is an own failure or dependency_failed; a drv_path is
    # flaky when it has a pass row and an own-fail row in the window.
    # A build with no outcome row (only cancelled, pending, building or
    # abandoned rows) is left out (plan review F21).
    # Once magnetite runs nixbot without the patches for best-effort Mac
    # checks (removed 2026-11-25), no vanixiets build writes abandoned or
    # ignored_failure rows; the condition stays so that a window reaching
    # back over earlier rows still reads them right.
    # Limitation: a dependency_failed row cannot be attributed to the flaky
    # derivation under it, because nixbot names it only in error text.
    buildOutcome = ''
      WITH "attempt" AS (
        SELECT "build_id", "drv_path", "status",
               "status" IN ('succeeded', 'skipped_local') AS "pass",
               ("status" IN ('failed', 'failed_eval') OR ("status" = 'ignored_failure' AND "abandoned" = false)) AS "own_fail"
        FROM "ci_attribute"
        WHERE "finished_at" >= now() - INTERVAL '7 days'
      ),
      "flaky_drv" AS (
        SELECT "drv_path"
        FROM "attempt"
        WHERE "drv_path" IS NOT NULL
        GROUP BY "drv_path"
        HAVING max(CASE WHEN "pass" THEN 1 ELSE 0 END) = 1
           AND max(CASE WHEN "own_fail" THEN 1 ELSE 0 END) = 1
      )
      SELECT a."build_id" AS "build_id",
             CASE WHEN max(CASE WHEN (a."own_fail" OR a."status" = 'dependency_failed') AND f."drv_path" IS NULL THEN 1 ELSE 0 END) = 1
                  THEN 'failed' ELSE 'passed' END AS "outcome"
      FROM "attempt" AS a
      LEFT JOIN "flaky_drv" AS f ON f."drv_path" = a."drv_path"
      GROUP BY a."build_id"
      HAVING max(CASE WHEN a."pass" OR a."own_fail" OR a."status" = 'dependency_failed' THEN 1 ELSE 0 END) = 1
      ORDER BY a."build_id"
    '';
  };

  # The receiver that feeds each table on magnetite (design D6, D7, D9).
  # deploy_record's file_log/deploy-record runs in the otel-collector agent
  # on every agent host, from deployRecordFile, keepAttributes and dropBody
  # below (S4 design D5).
  sourceReceivers = {
    ci_attribute = "sqlquery/ci_attribute";
    ci_build = "sqlquery/ci_build";
    main_event = "sqlquery/main_event";
    scheduled_run = "sqlquery/scheduled_run";
    batch_event = "journald/gitea-mq";
    mq_event = "journald/gitea-mq-queue";
    main_head = "journald/gitea-mq-main";
    eval_run = "journald/nixbot-eval";
  };

  # The darwin clone tests' records root on stibnite and the directory of
  # their passing records, which pkgs/by-name/test-account-reset-gate reads
  # before it runs the test account's reset; the root's owner is stibnite's
  # deploy account (pkgs/by-name/darwin-vm-test).
  darwinVmTestRecordsRoot = "/Users/Shared/vanixiets";
  darwinVmTestPassedDir = "${darwinVmTestRecordsRoot}/darwin-vm-test/passed";

  # The file flake.modules.nixos.deploy-record appends to (design D9).
  deployRecordFile = "/var/log/deploy-record.jsonl";

  # The file pyrite's enormous-tests.service appends one result per runtime
  # test to each week, which the agent role ships into
  # devloop.runtime_test_result (declare-test-size-classes design D11).
  runtimeTestResultFile = "/var/log/runtime-test-result.jsonl";

  # The file darwin-vm-test appends one row per darwin clone test run to on
  # stibnite (pkgs/by-name/darwin-vm-test), which stibnite's collector ships
  # into devloop.runtime_test_result.
  darwinRuntimeTestResultFile = "${darwinVmTestRecordsRoot}/darwin-vm-test/runtime-test-result.jsonl";

  # The file commit-title-record appends the score of each commit title of main
  # to on stibnite (modules/machines/darwin/stibnite/commit-title-record.nix),
  # which stibnite's collector ships into devloop.commit_title. The job runs as
  # the owner of this directory, and the collector's account reads it there.
  commitTitleFile = "${darwinVmTestRecordsRoot}/commit-title-record/commit-title.jsonl";

  # The file fleet-alert.service appends one line per alert transition to,
  # which the agent role ships into devloop.alert_event where the evaluator
  # runs (modules/nixos/fleet-alert.nix).
  alertTransitionFile = "/var/log/fleet-alert/transitions.jsonl";

  # The span in which fleet-alert.service judged every rule at each run, which
  # fleet-records.service copies to devloop.look (modules/nixos/fleet-records.nix).
  alertEvaluatedFile = "/var/lib/fleet-alert/evaluated";

  # The files release-record.service appends the releases on `deploy` and
  # that branch's head to, which magnetite's collector ships into
  # devloop.release and devloop.deploy_head.
  releaseRecordDir = "/var/log/release-record";
  releaseFile = "${releaseRecordDir}/releases.jsonl";
  deployHeadFile = "${releaseRecordDir}/deploy-heads.jsonl";

  # The keep-list and the body removal are defence in depth: the
  # pre-created tables and each pipeline's VRL reset decide the stored
  # columns, and no test can see either operator fail (plan review F15).
  keepAttributes = names: {
    type = "retain";
    id = "keep-list";
    fields = map (name: "attributes.${name}") names;
  };
  dropBody = {
    type = "remove";
    id = "drop-body";
    field = "body";
  };

  # Each column becomes an attribute only through attribute_columns
  # (open-telemetry/opentelemetry-collector-contrib@aaf5045a2:
  # receiver/sqlqueryreceiver/logs_receiver.go:364-382); the body is the
  # constant '' the query selects. The receiver stores the last row's
  # finished_at as its cursor while it builds the batch, before the batch is
  # consumed (logs_receiver.go:200-211, :337-346), so rows the pipeline
  # refuses are lost unless the five-minute overlap re-reads them; C1 and C2
  # report the gap and a cursor reset replays it. The cursor's storage key
  # embeds the SQL text (logs_receiver.go:123, :276), so any later edit of a
  # query restarts it from tracking_start_value and re-reads nixbot's
  # retained history, about 200,000 attribute rows, once.
  sqlqueryReceiver = table: {
    driver = "postgres";
    datasource = "host=/run/postgresql dbname=nixbot user=opentelemetry-collector sslmode=disable";
    collection_interval = "60s";
    storage = "file_storage";
    queries = [
      {
        sql = queries.${table};
        tracking_column = tables.${table}.timeIndex;
        tracking_start_value = "1970-01-01T00:00:00.000000Z";
        logs = [
          {
            body_column = "body";
            attribute_columns = map (column: column.name) tables.${table}.columns;
          }
        ];
      }
    ];
  };

  # `<table>.<column>` for every granted column of both roles and those the
  # views read, sorted bytewise.
  grantColumns = lib.sort lib.lessThan (
    lib.unique (
      lib.concatMap (
        roleGrants:
        lib.concatLists (lib.mapAttrsToList (table: map (column: "${table}.${column}")) roleGrants)
      ) (lib.attrValues grants)
      ++ viewColumns
    )
  );

  # The reconcile's nixbot side (design D11), run by devloop-reconcile as
  # the role devloop-reconcile under its column grants (design D10), each
  # prepared over the window [$1, $2) as timestamptz. currentFinish also
  # takes $3, a jsonb array of { build_id, attr (null for a build),
  # finished_at_us }: the stored keys nixbot's window lacks; it returns
  # those nixbot does not explain, a key being explained when nixbot has
  # it with a null or later finished_at (a restart), or, for an attribute
  # nixbot no longer has, when its build's current finished_at is null or
  # later (a restarted build drops attributes for systems it no longer
  # builds, Mic92/nixbot@d020013fa:nixbot/nixbot/rerun_exec.py:83-92; S2
  # review F3). Times are epoch microseconds, the form the store returns
  # for TIMESTAMP(6).
  # checks.x86_64-linux.devloop-queries runs all four as devloop-reconcile.
  reconcileQueries =
    let
      us = expression: "((extract(epoch FROM ${expression}) * 1000000)::bigint)";
    in
    {
      attributes = lib.concatStringsSep "\n" [
        "SELECT a.build_id::text AS build_id, a.attr AS attr, ${us "a.finished_at"}::text AS finished_at_us"
        "FROM build_attributes a"
        "WHERE a.finished_at >= $1 AND a.finished_at < $2"
        "ORDER BY a.build_id, a.attr"
      ];
      builds = lib.concatStringsSep "\n" [
        "SELECT b.id::text AS build_id, ${us "b.finished_at"}::text AS finished_at_us"
        "FROM builds b"
        "WHERE b.finished_at >= $1 AND b.finished_at < $2"
        "ORDER BY b.id"
      ];
      batchBuilds = lib.concatStringsSep "\n" [
        "SELECT count(*)::text AS batch_builds"
        "FROM builds b"
        "WHERE starts_with(b.branch, 'gitea-mq/batch/') AND b.finished_at >= $1 AND b.finished_at < $2"
      ];
      currentFinish = lib.concatStringsSep "\n" [
        "WITH k AS ("
        "  SELECT r.build_id, r.attr, r.finished_at_us"
        "  FROM jsonb_to_recordset($3) AS r(build_id bigint, attr text, finished_at_us bigint)"
        "  WHERE r.finished_at_us >= ${us "$1"} AND r.finished_at_us < ${us "$2"}"
        "), c AS ("
        "  SELECT k.build_id, k.attr, k.finished_at_us,"
        "    coalesce(a.build_id, b.id) IS NOT NULL AS present,"
        "    ${us "coalesce(a.finished_at, b.finished_at)"} AS current_us,"
        "    rb.id IS NOT NULL AND (rb.finished_at IS NULL OR ${us "rb.finished_at"} > k.finished_at_us) AS restarted"
        "  FROM k"
        "  LEFT JOIN build_attributes a ON k.attr IS NOT NULL AND a.build_id = k.build_id AND a.attr = k.attr"
        "  LEFT JOIN builds b ON k.attr IS NULL AND b.id = k.build_id"
        "  LEFT JOIN builds rb ON k.attr IS NOT NULL AND a.build_id IS NULL AND rb.id = k.build_id"
        ")"
        "SELECT coalesce(c.build_id::text, 'NULL') AS build_id, coalesce(c.attr, '') AS attr,"
        "  c.finished_at_us::text AS stored_us,"
        "  CASE WHEN NOT c.present THEN 'absent' ELSE coalesce(c.current_us::text, 'null') END AS current_us"
        "FROM c"
        "WHERE (NOT c.present AND NOT c.restarted) OR (c.current_us IS NOT NULL AND c.current_us <= c.finished_at_us)"
        "ORDER BY 1, 2, 3"
      ];
    };

  # The transition file's lines whose ts lies in [$from, $to) microseconds,
  # one line each in alert_event's column order, times as microseconds. NULL
  # stands for an absent field and for an empty one, which alert_event's
  # pipeline also stores as null (modules/lib/greptimedb-log-table.nix): an
  # alert without labels, a fleet-wide one, has the empty instance.
  alertTransitionLines = ''
    def us: capture("^(?<s>[^.Z]+)(\\.(?<f>[0-9]+))?Z$") as $c
      | (($c.s + "Z") | fromdateiso8601) * 1000000 + ((($c.f // "") + "000000")[0:6] | tonumber);
    fromjson?
    | select(type == "object")
    | (.ts | us) as $t
    | select($t >= $from and $t < $to)
    | [.rule, .instance, .host, .severity, .state, (.fired_at, .told_person_at | if . == null then null else us end), .audience, $t]
    | map(if . == null or . == "" then "NULL" else tostring end)
    | join("\t")
  '';

  # flake.lib.devloopReconcile (design D11): devloop-reconcile.service's
  # ExecStart. Over one UTC day, [DEVLOOP_RECONCILE_DAY 00:00, +1 day)
  # (default yesterday), it compares each table of DEVLOOP_RECONCILE_DATABASE
  # (default devloop) with its source and prints one line per clause,
  # `devloop-reconcile: C<n> <name>: ok` or `... FAIL <detail>`:
  #   C1 attributes, C2 builds: nixbot's keys in the window against the
  #     table's, compared as multisets, so a duplicated row is an extra key;
  #     an extra key is explained only when nixbot's current finished_at for
  #     it is null or later (a restart), or, for an attribute nixbot no
  #     longer has, its build's is (a restarted build's dropped attribute),
  #     and any other fails, as does a missing key;
  #   C3 batch-lines: per-msg counts of the gitea-mq.service journal lines
  #     matching design D7's pattern, by __REALTIME_TIMESTAMP, against
  #     batch_event's rows;
  #   C4 batch-liveness: a gitea-mq/batch/ build finished in the window and
  #     no batch built row;
  #   C5 batch-fields: a batch done row with a null landed, ejected, builds
  #     or flaky;
  #   C6 deploys: the deploy record's lines with ts in the window against
  #     the host's deploy_record rows;
  #   C7 current-system: the current system against the closure of the
  #     host's latest stored row carrying one; when the deploy record's
  #     newest line carrying a closure names the current system and the
  #     store's does not, the store is read again every 10 s for up to 120 s
  #     first, because that line may not be shipped yet (a deploy just before
  #     the run, or the timer's Persistent catch-up at boot). Hold, release
  #     and other lines without a closure may follow it;
  #   C8 eval-runs: the nixbot.service journal's `evaluation finished`
  #     lines whose own ts lies in the window, as (build_id, ts) keys,
  #     against eval_run's, compared as multisets;
  #   C9 queue-events: the gitea-mq.service journal's queue records in the
  #     window, by __REALTIME_TIMESTAMP, against mq_event's rows, every
  #     column compared, as multisets;
  #   C10 alert-transitions: the transition file's lines whose ts lies in
  #     the window against alert_event's rows, every column compared, as
  #     multisets, an empty field as the null the store holds for it.
  # nixbot is read by peer as devloop-reconcile through
  # devloopCollection.reconcileQueries; the store as `regulator` through
  # greptimedbSql (modules/lib/greptimedb-envelope.nix), which reads
  # $CREDENTIALS_DIRECTORY/regulator-password into `curl --config -` and
  # fails on an empty answer, so every store query here counts first and
  # reads keys only after a non-zero count (S1 review F3). Exit 1 when a
  # clause fails; exit 2, naming the source on stderr, when nixbot, the
  # journal, the deploy record, the transition file, the current system or
  # the store cannot be read, or an environment value is malformed.
  devloopReconcile =
    pkgs:
    {
      psql,
      journalctl ? "journalctl",
      storeUrl ? "http://127.0.0.1:4000",
      hostName,
      deployRecord ? "/var/log/deploy-record.jsonl",
      alertTransitions ? alertTransitionFile,
      currentSystem ? "/run/current-system",
      alertLines ? alertTransitionLines,
    }:
    let
      queries = reconcileQueries;
      sqlFile = name: pkgs.writeText "devloop-reconcile-${name}.sql" queries.${name};
      attributesSql = sqlFile "attributes";
      buildsSql = sqlFile "builds";
      batchBuildsSql = sqlFile "batchBuilds";
      currentFinishSql = sqlFile "currentFinish";
      storeSql = config.flake.lib.greptimedbSql pkgs {
        url = storeUrl;
        user = "regulator";
      };
      # The extra stored keys, one `build_id<TAB>attr<TAB>finished_at` (C1)
      # or `build_id<TAB>finished_at` (C2) line each, as currentFinish's $3;
      # a NULL or non-numeric field reads as null, which nixbot never has.
      extraKeysJq = pkgs.writeText "devloop-reconcile-extra-keys.jq" ''
        split("\n")
        | map(select(length > 0) | split("\t"))
        | map(
            if length == 3 then
              { build_id: (.[0] | tonumber? // null), attr: .[1], finished_at_us: (.[2] | tonumber? // null) }
            else
              { build_id: (.[0] | tonumber? // null), attr: null, finished_at_us: (.[1] | tonumber? // null) }
            end
          )
      '';
      # The slurped journal entries in [$from, $to) microseconds of
      # __REALTIME_TIMESTAMP whose MESSAGE carries one of design D7's five
      # messages, the closing quote making each match exact, counted per
      # message as `<msg><TAB><count>` lines.
      batchLinesJq = pkgs.writeText "devloop-reconcile-batch-lines.jq" ''
        [ .[]
          | select(.MESSAGE | type == "string")
          | select((.__REALTIME_TIMESTAMP | tonumber) as $t | $t >= $from and $t < $to)
          | .MESSAGE
          | capture("msg=\"(?<msg>batch (?:formed|built|landed|bisecting|done))\"")
          | .msg ]
        | group_by(.)
        | .[]
        | "\(.[0])\t\(length)"
      '';
      # The deploy record's lines whose ts lies in [$from, $to). ts carries
      # milliseconds or, on lines written before them, none, and the window's
      # bounds are whole seconds, so ts compares truncated to the second.
      deployLinesJq = pkgs.writeText "devloop-reconcile-deploy-lines.jq" ''
        (.ts // "" | sub("\\.[0-9]+Z$"; "Z")) as $s | select($s >= $from and $s < $to) | .ts
      '';
      newestClosureJq = pkgs.writeText "devloop-reconcile-newest-closure.jq" config.flake.lib.deployRecordNewestClosure;
      # The `evaluation finished` lines of the slurped nixbot.service journal
      # whose own ts lies in [$from, $to) microseconds, one
      # `build_id<TAB>ts_us` line each. nixbot's JSON formatter writes ts
      # with milliseconds and a Z (Mic92/nixbot@171a8c77:nixbot/nixbot/log.py:27-30).
      evalRunLinesJq = pkgs.writeText "devloop-reconcile-eval-run-lines.jq" ''
        .[]
        | .MESSAGE
        | strings
        | fromjson?
        | select(type == "object" and .msg == "evaluation finished")
        | (.ts | capture("^(?<s>[^.Z]+)(\\.(?<f>[0-9]+))?Z$")) as $c
        | ((($c.s + "Z") | fromdateiso8601) * 1000000 + ((($c.f // "") + "000000")[0:6] | tonumber)) as $us
        | select($us >= $from and $us < $to)
        | "\(.build_id // "NULL")\t\($us)"
      '';
      # The slurped gitea-mq.service journal entries in [$from, $to)
      # microseconds whose MESSAGE is a queue record, one
      # `pr<TAB>msg<TAB>ts<TAB>position<TAB>head<TAB>batch<TAB>reason` line
      # each in mq_event's column order, NULL for an absent key.
      queueLinesJq = pkgs.writeText "devloop-reconcile-queue-lines.jq" ''
        def kv($m; $k): ([$m | capture("(?:^| )\($k)=(?<v>[^ \"]+)") | .v] | first) // "NULL";
        .[]
        | select(.MESSAGE | type == "string")
        | (.__REALTIME_TIMESTAMP | tonumber) as $t
        | select($t >= $from and $t < $to)
        | .MESSAGE as $m
        | ($m | capture("msg=\"(?<msg>${mqEventMessages})\"") | .msg) as $msg
        | [kv($m; "pr"), $msg, ($t | tostring), kv($m; "position"), kv($m; "head"), kv($m; "batch"), kv($m; "reason")]
        | join("\t")
      '';
      alertLinesJq = pkgs.writeText "devloop-reconcile-alert-lines.jq" alertLines;
    in
    pkgs.writeShellApplication {
      name = "devloop-reconcile";
      # diffutils for C3's cmp: a unit's PATH has no cmp.
      runtimeInputs = [
        pkgs.coreutils
        pkgs.diffutils
        pkgs.jq
      ];
      text = ''
        tab=$'\t'
        failed=0
        host=${lib.escapeShellArg hostName}
        unreadable() {
          printf 'devloop-reconcile: cannot read %s\n' "$1" >&2
          exit 2
        }
        ok() {
          printf 'devloop-reconcile: %s: ok\n' "$1"
        }
        fail() {
          printf 'devloop-reconcile: %s: FAIL %s\n' "$1" "$2"
          failed=1
        }
        # sample FILE: FILE's line count and its first three lines, tabs as "/".
        sample() {
          printf '%s (first: %s)' "$(wc -l < "$1")" "$(head -n 3 "$1" | tr '\t' '/' | paste -s -d ',' -)"
        }

        day=''${DEVLOOP_RECONCILE_DAY:-$(date -u -d yesterday +%F)}
        db=''${DEVLOOP_RECONCILE_DATABASE:-devloop}
        [[ $day =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || unreadable "DEVLOOP_RECONCILE_DAY=$day: not YYYY-MM-DD"
        [[ $db =~ ^[a-z_][a-z0-9_]*$ ]] || unreadable "DEVLOOP_RECONCILE_DATABASE=$db: not a database name"
        from_s=$(date -u -d "$day" +%s 2>/dev/null) || unreadable "DEVLOOP_RECONCILE_DAY=$day: not a date"
        to_s=$((from_s + 86400))
        from_iso=$(date -u -d "@$from_s" +%Y-%m-%dT%H:%M:%SZ)
        to_iso=$(date -u -d "@$to_s" +%Y-%m-%dT%H:%M:%SZ)
        [ "$from_iso" = "''${day}T00:00:00Z" ] || unreadable "DEVLOOP_RECONCILE_DAY=$day: not a calendar day"
        work=$(mktemp -d)
        trap 'rm -rf "$work"' EXIT

        # pg QUERY [KEYS_FILE]: one reconcileQueries text as devloop-reconcile,
        # prepared over the window as $1 and $2 and, with KEYS_FILE, its JSON as
        # $3; psql reads that file itself (\set with a backquoted cat), so no key
        # list is on an argument list. Prints the rows, tab-separated, no header.
        pg() {
          local keys="" types="timestamptz, timestamptz" args=":'from', :'to'"
          if [ "$#" -eq 2 ]; then
            keys="\\set keys \`cat $2\`"
            types="$types, jsonb"
            args="$args, :'keys'"
          fi
          printf '%s\nPREPARE q(%s) AS %s;\nEXECUTE q(%s);\n' "$keys" "$types" "$1" "$args" |
            ${psql} -X -q -A -t -v ON_ERROR_STOP=1 -F "$tab" -v from="$from_iso" -v to="$to_iso" \
              "host=/run/postgresql dbname=nixbot user=devloop-reconcile"
        }
        # storeq SQL: one statement as `regulator`; greptimedbSql fails on an
        # empty answer, so callers count first and read keys only after a
        # non-zero count.
        storeq() {
          ${lib.getExe storeSql} "$1"
        }
        # win COLUMN: the window predicate over a store column.
        win() {
          printf '%s' "\"$1\" >= '$from_iso' AND \"$1\" < '$to_iso'"
        }
        # tbl TABLE: the table in the reconciled database.
        tbl() {
          printf '%s' "\"$db\".\"$1\""
        }

        # keyed CLAUSE TABLE COLUMNS QUERY: C1 and C2. Keys are compared as
        # multisets (sorted, not made unique), so a duplicated stored row is an
        # extra key; an extra key is explained only when nixbot's current
        # finished_at for it, or for a dropped attribute its build's, is null
        # or later than the stored one (a restart).
        keyed() {
          local clause=$1 table=$2 columns=$3 query=$4 n detail=""
          pg "$(< "$query")" > "$work/source.raw" || unreadable "nixbot's $table keys as devloop-reconcile"
          n=$(storeq "SELECT count(*) FROM $(tbl "$table") WHERE $(win finished_at)") || unreadable "$db.$table in the store"
          if [ "$n" -gt 0 ]; then
            storeq "SELECT $columns FROM $(tbl "$table") WHERE $(win finished_at)" > "$work/store.raw" ||
              unreadable "$db.$table keys in the store"
          else
            : > "$work/store.raw"
          fi
          LC_ALL=C sort "$work/source.raw" > "$work/source"
          LC_ALL=C sort "$work/store.raw" > "$work/store"
          LC_ALL=C comm -23 "$work/source" "$work/store" > "$work/missing"
          LC_ALL=C comm -13 "$work/source" "$work/store" > "$work/extra"
          : > "$work/unexplained"
          if [ -s "$work/extra" ]; then
            jq -R -s -f ${extraKeysJq} "$work/extra" > "$work/extra.json" || unreadable "the stored $table keys"
            pg "$(< ${currentFinishSql})" "$work/extra.json" > "$work/unexplained" ||
              unreadable "nixbot's current finished_at as devloop-reconcile"
          fi
          if [ -s "$work/missing" ]; then
            detail="missing from $db.$table: $(sample "$work/missing")"
          fi
          if [ -s "$work/unexplained" ]; then
            detail="''${detail:+$detail; }unexplained in $db.$table: $(sample "$work/unexplained")"
          fi
          if [ -n "$detail" ]; then
            fail "$clause" "$detail"
          else
            ok "$clause"
          fi
        }

        keyed "C1 attributes" ci_attribute '"build_id", "attr", "finished_at"' ${attributesSql}
        keyed "C2 builds" ci_build '"build_id", "finished_at"' ${buildsSql}

        # C3: the journal is readable only if PID 1's entries are visible, so an
        # empty gitea-mq answer below means a quiet day, not a missing group.
        seen=$(${journalctl} --quiet --no-pager --lines=1 --output=cat _PID=1) || unreadable "the journal"
        [ -n "$seen" ] || unreadable "the journal: no entry of PID 1 is visible to this user"
        ${journalctl} --quiet --no-pager --output=json --unit=gitea-mq.service --since="@$from_s" --until="@$to_s" \
          > "$work/journal.json" || unreadable "the gitea-mq.service journal"
        jq -r -s --argjson from "$((from_s * 1000000))" --argjson to "$((to_s * 1000000))" -f ${batchLinesJq} \
          "$work/journal.json" > "$work/journal.raw" || unreadable "the gitea-mq.service journal entries"
        n=$(storeq "SELECT count(*) FROM $(tbl batch_event) WHERE $(win ts)") || unreadable "$db.batch_event in the store"
        if [ "$n" -gt 0 ]; then
          storeq "SELECT \"msg\", count(*) FROM $(tbl batch_event) WHERE $(win ts) GROUP BY \"msg\"" > "$work/batch.raw" ||
            unreadable "$db.batch_event counts in the store"
        else
          : > "$work/batch.raw"
        fi
        LC_ALL=C sort "$work/journal.raw" > "$work/journal.counts"
        LC_ALL=C sort "$work/batch.raw" > "$work/batch.counts"
        if cmp -s "$work/journal.counts" "$work/batch.counts"; then
          ok "C3 batch-lines"
        else
          fail "C3 batch-lines" "journal {$(tr '\t' '=' < "$work/journal.counts" | paste -s -d ',' -)} store {$(tr '\t' '=' < "$work/batch.counts" | paste -s -d ',' -)}"
        fi

        batch_builds=$(pg "$(< ${batchBuildsSql})") || unreadable "nixbot's gitea-mq/batch/ builds as devloop-reconcile"
        built=$(storeq "SELECT count(*) FROM $(tbl batch_event) WHERE \"msg\" = 'batch built' AND $(win ts)") ||
          unreadable "$db.batch_event in the store"
        if [ "$batch_builds" -gt 0 ] && [ "$built" -eq 0 ]; then
          fail "C4 batch-liveness" "nixbot finished $batch_builds gitea-mq/batch/ builds and $db.batch_event has no batch built row"
        else
          ok "C4 batch-liveness"
        fi

        nulls=$(storeq "SELECT count(*) FROM $(tbl batch_event) WHERE \"msg\" = 'batch done' AND $(win ts) AND (\"landed\" IS NULL OR \"ejected\" IS NULL OR \"builds\" IS NULL OR \"flaky\" IS NULL)") ||
          unreadable "$db.batch_event in the store"
        if [ "$nulls" -eq 0 ]; then
          ok "C5 batch-fields"
        else
          fail "C5 batch-fields" "$nulls batch done rows have a null landed, ejected, builds or flaky"
        fi

        # C7 reads the store first, because its wait also lets C6 count the rows
        # the collector ships meanwhile. When the deploy record's newest line
        # with a closure names the current system and the store's latest such
        # row does not, that line may not be shipped yet (a deploy just before
        # the run, or the timer's Persistent catch-up at boot), so the store is
        # read again every 10 s for up to 120 s before C7 judges.
        current=$(readlink -f ${lib.escapeShellArg currentSystem}) || unreadable ${lib.escapeShellArg currentSystem}
        last=$(jq -rn -f ${newestClosureJq} ${lib.escapeShellArg deployRecord}) || unreadable ${lib.escapeShellArg deployRecord}
        # latest_closure: the host's latest stored closure, or nothing without
        # a row carrying one.
        latest_closure() {
          local stored
          stored=$(storeq "SELECT count(*) FROM $(tbl deploy_record) WHERE \"host\" = '$host' AND \"closure\" IS NOT NULL") ||
            unreadable "$db.deploy_record in the store"
          if [ "$stored" -gt 0 ]; then
            storeq "SELECT \"closure\" FROM $(tbl deploy_record) WHERE \"host\" = '$host' AND \"closure\" IS NOT NULL ORDER BY \"ts\" DESC LIMIT 1" ||
              unreadable "$db.deploy_record in the store"
          fi
        }
        latest=$(latest_closure) || exit 2
        waited=0
        if [ "$last" = "$current" ]; then
          while [ "$latest" != "$current" ] && [ "$waited" -lt 120 ]; do
            printf 'devloop-reconcile: C7 current-system: waiting for %s in the store (%s s)\n' "$current" "$waited" >&2
            sleep 10
            waited=$((waited + 10))
            latest=$(latest_closure) || exit 2
          done
        fi

        lines=$(jq -r --arg from "$from_iso" --arg to "$to_iso" -f ${deployLinesJq} ${lib.escapeShellArg deployRecord} | wc -l) ||
          unreadable ${lib.escapeShellArg deployRecord}
        rows=$(storeq "SELECT count(*) FROM $(tbl deploy_record) WHERE \"host\" = '$host' AND $(win ts)") ||
          unreadable "$db.deploy_record in the store"
        if [ "$lines" -eq "$rows" ]; then
          ok "C6 deploys"
        else
          fail "C6 deploys" "${deployRecord} has $lines lines in the window and $db.deploy_record $rows rows for $host"
        fi

        after=""
        if [ "$waited" -gt 0 ]; then
          after=" after waiting $waited s"
        fi
        if [ -z "$latest" ]; then
          fail "C7 current-system" "$db.deploy_record has no row for $host$after; the current system is $current"
        elif [ "$latest" = "$current" ]; then
          ok "C7 current-system"
        else
          fail "C7 current-system" "the latest stored closure is $latest$after and the current system is $current"
        fi

        # C8: nixbot's evaluation records. The journal is read a minute either
        # side of the window, because a record's own ts, which decides its
        # day, precedes its journal timestamp by the time journald takes.
        ${journalctl} --quiet --no-pager --output=json --unit=nixbot.service --grep='"msg": "evaluation finished"' \
          --since="@$((from_s - 60))" --until="@$((to_s + 60))" > "$work/nixbot.json" ||
          unreadable "the nixbot.service journal"
        jq -r -s --argjson from "$((from_s * 1000000))" --argjson to "$((to_s * 1000000))" -f ${evalRunLinesJq} \
          "$work/nixbot.json" > "$work/eval-lines.raw" || unreadable "the nixbot.service journal entries"
        n=$(storeq "SELECT count(*) FROM $(tbl eval_run) WHERE $(win ts)") || unreadable "$db.eval_run in the store"
        if [ "$n" -gt 0 ]; then
          storeq "SELECT \"build_id\", \"ts\" FROM $(tbl eval_run) WHERE $(win ts)" > "$work/eval-store.raw" ||
            unreadable "$db.eval_run keys in the store"
        else
          : > "$work/eval-store.raw"
        fi
        LC_ALL=C sort "$work/eval-lines.raw" > "$work/eval-lines"
        LC_ALL=C sort "$work/eval-store.raw" > "$work/eval-store"
        LC_ALL=C comm -23 "$work/eval-lines" "$work/eval-store" > "$work/eval-missing"
        LC_ALL=C comm -13 "$work/eval-lines" "$work/eval-store" > "$work/eval-extra"
        detail=""
        if [ -s "$work/eval-missing" ]; then
          detail="missing from $db.eval_run: $(sample "$work/eval-missing")"
        fi
        if [ -s "$work/eval-extra" ]; then
          detail="''${detail:+$detail; }not in nixbot's journal: $(sample "$work/eval-extra")"
        fi
        if [ -n "$detail" ]; then
          fail "C8 eval-runs" "$detail"
        else
          ok "C8 eval-runs"
        fi

        # rowwise CLAUSE TABLE COLUMNS SOURCE_LINES SOURCE_NAME: the source's
        # rows against the table's rows in the window, every column compared,
        # as multisets.
        rowwise() {
          local clause=$1 table=$2 columns=$3 lines=$4 name=$5 n detail=""
          n=$(storeq "SELECT count(*) FROM $(tbl "$table") WHERE $(win ts)") || unreadable "$db.$table in the store"
          if [ "$n" -gt 0 ]; then
            storeq "SELECT $columns FROM $(tbl "$table") WHERE $(win ts)" > "$work/$table.store.raw" ||
              unreadable "$db.$table rows in the store"
          else
            : > "$work/$table.store.raw"
          fi
          LC_ALL=C sort "$lines" > "$work/$table.source"
          LC_ALL=C sort "$work/$table.store.raw" > "$work/$table.store"
          LC_ALL=C comm -23 "$work/$table.source" "$work/$table.store" > "$work/$table.missing"
          LC_ALL=C comm -13 "$work/$table.source" "$work/$table.store" > "$work/$table.extra"
          if [ -s "$work/$table.missing" ]; then
            detail="missing from $db.$table: $(sample "$work/$table.missing")"
          fi
          if [ -s "$work/$table.extra" ]; then
            detail="''${detail:+$detail; }not in $name: $(sample "$work/$table.extra")"
          fi
          if [ -n "$detail" ]; then
            fail "$clause" "$detail"
          else
            ok "$clause"
          fi
        }

        # C9: the queue records of the journal C3 read.
        jq -r -s --argjson from "$((from_s * 1000000))" --argjson to "$((to_s * 1000000))" -f ${queueLinesJq} \
          "$work/journal.json" > "$work/queue-lines" || unreadable "the gitea-mq.service journal's queue records"
        rowwise "C9 queue-events" mq_event '"pr", "msg", "ts", "position", "head", "batch", "reason"' \
          "$work/queue-lines" "the gitea-mq.service journal"

        # C10: a file that does not exist yet holds no transition.
        alerts=${lib.escapeShellArg alertTransitions}
        if [ -e "$alerts" ]; then
          jq -R -r --argjson from "$((from_s * 1000000))" --argjson to "$((to_s * 1000000))" -f ${alertLinesJq} \
            "$alerts" > "$work/alert-lines" || unreadable "$alerts"
        else
          : > "$work/alert-lines"
        fi
        rowwise "C10 alert-transitions" alert_event '"rule", "instance", "host", "severity", "state", "fired_at", "told_person_at", "audience", "ts"' \
          "$work/alert-lines" "$alerts"

        exit "$failed"
      '';
    };
in
{
  flake.lib.devloopCollection = {
    inherit
      abandonMarker
      buildNoticeBytes
      postgresqlMajor
      darwinVmTestRecordsRoot
      darwinVmTestPassedDir
      ddl
      pipelines
      queries
      grants
      grantSql
      ;
    selects = lib.mapAttrs (_: source: source.selects) sources;
    inherit
      questions
      batchEventKeys
      mqEventKeys
      mqEventGrep
      alertEvaluatedFile
      alertTransitionFile
      alertTransitionLines
      evalRunKeys
      reconcileQueries
      keepAttributes
      dropBody
      deployRecordFile
      runtimeTestResultFile
      darwinRuntimeTestResultFile
      commitTitleFile
      releaseFile
      deployHeadFile
      ;
  };

  flake.lib.devloopReconcile = devloopReconcile;

  flake.modules.nixos.devloop-collection =
    { config, pkgs, ... }:
    let
      hostName = config.networking.hostName;
      collectorGroups = lib.toList (
        config.systemd.services.opentelemetry-collector.serviceConfig.SupplementaryGroups or [ ]
      );
      inherit (config.vanixiets.otelCollector) journalctlAllBoots;
      releases = config.services.release-record;
    in
    {
      imports = [
        # The two inputs a test replaces.
        {
          options.services.release-record = {
            remote = lib.mkOption {
              type = lib.types.str;
              default = fleetConvergence.source.address;
              defaultText = lib.literalExpression "flake.lib.fleetConvergence.source.address";
              description = "The repository whose `deploy` branch is recorded.";
            };
            allowedSigners = lib.mkOption {
              type = lib.types.path;
              default = pkgs.writeText "release-allowed-signers" (
                fleetConvergence.allowedSignersText fleetConvergence.signers
              );
              defaultText = lib.literalMD "the file of `flake.lib.fleetConvergence.signers`";
              description = "The allowed-signers file a release must verify against.";
            };
          };
        }
      ];
      assertions = [
        {
          assertion =
            !config.services.postgresql.enable
            || lib.versions.major config.services.postgresql.package.version == postgresqlMajor;
          message = "devloop-collection: services.postgresql.package is PostgreSQL ${config.services.postgresql.package.version}, but flake.lib.devloopCollection.postgresqlMajor is ${postgresqlMajor}, the major checks.x86_64-linux.devloop-queries runs nixbot's migrations and the export queries on (design D14).";
        }
        # journald/gitea-mq runs journalctl as the collector's DynamicUser, which
        # reads the system journal only through this group, set by nixpkgs'
        # collector module (design D11; logs/s2/grounding.md §4.2).
        {
          assertion = lib.elem "systemd-journal" collectorGroups;
          message = "devloop-collection: journald/gitea-mq reads gitea-mq.service's journal, so opentelemetry-collector.service must keep SupplementaryGroups systemd-journal, which nixpkgs' collector module sets (design D11); it has ${builtins.toJSON collectorGroups}.";
        }
      ];
      services.greptimedb.tables.devloop = lib.concatLists (lib.attrValues statements);
      services.greptimedb.pipelines.devloop = lib.mapAttrs' (
        name: pipeline: lib.nameValuePair "devloop_${name}" pipeline
      ) pipelines;

      # Login roles without a password, admitted by the local peer rule
      # because each is named after its reader's DynamicUser (design D10).
      # Changing this list restarts PostgreSQL and its dependents on deploy
      # (modules/clan/services/otel-collector/README.md); batch such changes.
      services.postgresql.ensureUsers = map (name: { inherit name; }) (lib.attrNames grants);

      # nixbot.service is not a notify unit, so its migrations may still be
      # running when it counts as started: wait up to 300 s for every granted
      # column, then grant, once per boot, and at an activation only when the
      # unit changes (S2 review F2). A grant that a later nixbot migration
      # drops with its column is not repaired here; the collector's query
      # errors and devloop-reconcile's C1 and C2 report it. Nothing is created
      # in nixbot's database but the grants and the schema `devloop` with the
      # queue's view, made anew each time.
      systemd.services.devloop-pg-grants = {
        description = "Column grants on nixbot's tables for the dev-loop readers";
        after = [
          "postgresql.service"
          "postgresql-setup.service"
          "nixbot.service"
        ];
        wantedBy = [ "multi-user.target" ];
        path = [ config.services.postgresql.package ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          User = "postgres";
          Group = "postgres";
        };
        script = ''
          expected=${lib.escapeShellArg (lib.concatStringsSep "\n" grantColumns)}
          deadline=$((SECONDS + 300))
          while :; do
            present=$(psql -XAtq -d nixbot -c "SELECT table_name || '.' || column_name FROM information_schema.columns WHERE table_schema = 'public'" 2>/dev/null | LC_ALL=C sort -u || true)
            missing=$(LC_ALL=C comm -23 <(printf '%s\n' "$expected") <(printf '%s\n' "$present"))
            if [ -z "$missing" ]; then
              break
            fi
            if [ "$SECONDS" -ge "$deadline" ]; then
              echo "devloop-pg-grants: after 300 s the nixbot database still lacks these columns:" $missing >&2
              exit 1
            fi
            sleep 5
          done
          psql -XAtq -d nixbot -v ON_ERROR_STOP=1 -f ${pkgs.writeText "devloop-pg-grants.sql" grantSql}
        '';
      };

      # devloop-reconcile (design D11): once a day, 2 h 15 min after the
      # previous UTC day closed, every devloop table is compared with its
      # source over that day. The host sets LoadCredential=regulator-password,
      # so this module stays free of clan vars, as greptimedb.nix's
      # greptimedb-envelope does, and lists the unit in
      # services.observability-notify.units for OnFailure. No `wants`: a run
      # whose sources are down exits 2 and is notified instead of starting
      # them. It sets no OOMScoreAdjust: it peaks at about 11.5 MB, so a place
      # in magnetite's kill order would protect nothing (S2 review F7).
      # Persistent=true catches up one missed run at boot, which reconciles
      # only the previous day; days missed while magnetite was down are rerun
      # by hand with DEVLOOP_RECONCILE_DAY (design D11; plan review F13).
      systemd.services.devloop-reconcile = {
        description = "Daily reconcile of the devloop tables with nixbot, the journal and the deploy record";
        restartIfChanged = false;
        after = [
          "postgresql.service"
          "greptimedb.service"
          "greptimedb-schema.service"
          "devloop-pg-grants.service"
        ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe (
            devloopReconcile pkgs {
              psql = lib.getExe' config.services.postgresql.package "psql";
              journalctl = lib.getExe' config.systemd.package "journalctl";
              hostName = config.networking.hostName;
            }
          );
          DynamicUser = true;
          SupplementaryGroups = [ "systemd-journal" ];
          MemoryMax = "128M";
          TimeoutStartSec = "10min";
          UMask = "0077";
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          ProtectKernelTunables = true;
          ProtectKernelModules = true;
          ProtectKernelLogs = true;
          ProtectControlGroups = true;
          RestrictSUIDSGID = true;
          RestrictAddressFamilies = [
            "AF_UNIX"
            "AF_INET"
            "AF_INET6"
          ];
        };
      };

      systemd.timers.devloop-reconcile = {
        description = "Daily devloop reconcile";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "*-*-* 02:15:00 UTC";
          Persistent = true;
        };
      };

      # The releases on `deploy` and the branch's head, read from the source
      # repository, with its credential when it names one, which this user
      # then has to be able to read. The host lists the unit in
      # services.observability-notify.units, as devloop-reconcile. A static
      # user, because a dynamic user's logs directory sits under
      # /var/log/private, which the collector cannot enter.
      users.users.release-record = {
        isSystemUser = true;
        group = "release-record";
      };
      users.groups.release-record = { };
      systemd.services.release-record = {
        description = "Record the releases on the deploy branch and its head";
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        environment = fleetConvergence.sourceEnvironment;
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.escapeShellArgs [
            (lib.getExe pkgs.release-record)
            "--remote"
            releases.remote
            "--allowed-signers"
            releases.allowedSigners
            "--state"
            "/var/lib/release-record"
            "--releases"
            releaseFile
            "--heads"
            deployHeadFile
          ];
          User = "release-record";
          Group = "release-record";
          StateDirectory = "release-record";
          LogsDirectory = baseNameOf releaseRecordDir;
          MemoryMax = "256M";
          TimeoutStartSec = "5min";
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          ProtectKernelTunables = true;
          ProtectKernelModules = true;
          ProtectKernelLogs = true;
          ProtectControlGroups = true;
          RestrictSUIDSGID = true;
          RestrictAddressFamilies = [
            "AF_UNIX"
            "AF_INET"
            "AF_INET6"
          ];
        };
      };
      systemd.timers.release-record = {
        description = "Record the deploy branch within a minute of a change";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "*:0/1 UTC";
          AccuracySec = "5s";
        };
      };
      vanixiets.otelCollector.devloopRecordFiles = {
        release = {
          file = releaseFile;
          table = "release";
        };
        deploy-head = {
          file = deployHeadFile;
          table = "deploy_head";
        };
      };

      services.opentelemetry-collector.settings = {
        receivers = {
          "sqlquery/ci_attribute" = sqlqueryReceiver "ci_attribute";
          "sqlquery/ci_build" = sqlqueryReceiver "ci_build";
          "sqlquery/main_event" = sqlqueryReceiver "main_event";
          "sqlquery/scheduled_run" = sqlqueryReceiver "scheduled_run";
          # The unit, not the identifier, which is the wrapper gitea-mq-start
          # (logs/s2/grounding.md §2.1); the closing quote makes each of the
          # five messages an exact match (design D7). The receiver stores its
          # journal cursor even when a line could not be handed on, unless it
          # is shutting down
          # (open-telemetry/opentelemetry-collector-contrib@v0.166.0:
          # pkg/stanza/operator/input/journald/input.go:200-211), so a line
          # the pipeline refuses would be lost; retry_on_failure with no
          # elapsed limit holds the reader until memory_limiter accepts it
          # (receiver/journaldreceiver/README.md:54-57). journalctlAllBoots
          # reads every retained boot.
          "journald/gitea-mq" = {
            journalctl_path = "${journalctlAllBoots}";
            units = [ "gitea-mq.service" ];
            grep = ''msg="batch (formed|built|landed|bisecting|done)"'';
            start_at = "beginning";
            storage = "file_storage";
            retry_on_failure = {
              enabled = true;
              max_elapsed_time = "0s";
            };
            operators = [
              {
                type = "key_value_parser";
                id = "parse-message";
                parse_from = "body.MESSAGE";
              }
              (keepAttributes batchEventKeys)
              dropBody
            ];
          };
          # gitea-mq's queue records (gitea-mq-queue-records.patch) into
          # mq_event: the same unit, journal wrapper, cursor handling and
          # parser as journald/gitea-mq, with its own cursor.
          "journald/gitea-mq-queue" = {
            journalctl_path = "${journalctlAllBoots}";
            units = [ "gitea-mq.service" ];
            grep = mqEventGrep;
            start_at = "beginning";
            storage = "file_storage";
            retry_on_failure = {
              enabled = true;
              max_elapsed_time = "0s";
            };
            operators = [
              {
                type = "key_value_parser";
                id = "parse-message";
                parse_from = "body.MESSAGE";
              }
              (keepAttributes mqEventKeys)
              dropBody
            ];
          };
          # gitea-mq's readings of main (gitea-mq-main-read.patch) into
          # main_head, with a cursor of their own like the queue records'. The
          # line's keys are the table's columns, its own time included.
          "journald/gitea-mq-main" = {
            journalctl_path = "${journalctlAllBoots}";
            units = [ "gitea-mq.service" ];
            grep = ''msg="main read"'';
            start_at = "beginning";
            storage = "file_storage";
            retry_on_failure = {
              enabled = true;
              max_elapsed_time = "0s";
            };
            operators = [
              {
                type = "key_value_parser";
                id = "parse-message";
                parse_from = "body.MESSAGE";
              }
              (keepAttributes (map (column: column.name) tables.main_head.columns))
              dropBody
            ];
          };
          # nixbot's `evaluation finished` lines
          # (nixbot-evaluation-record.patch), one JSON object each, as its
          # JSON formatter writes them (Mic92/nixbot@171a8c77:
          # nixbot/nixbot/log.py:25-43); the same journal wrapper and cursor
          # handling as journald/gitea-mq. No other nixbot line carries that
          # msg, so the grep alone selects the records.
          "journald/nixbot-eval" = {
            journalctl_path = "${journalctlAllBoots}";
            units = [ "nixbot.service" ];
            grep = ''"msg": "evaluation finished"'';
            start_at = "beginning";
            storage = "file_storage";
            retry_on_failure = {
              enabled = true;
              max_elapsed_time = "0s";
            };
            operators = [
              {
                type = "json_parser";
                id = "parse-message";
                parse_from = "body.MESSAGE";
              }
              (keepAttributes evalRunKeys)
              dropBody
            ];
          };
        };

        # Stamps for the ingress role's routing/logs (design D4).
        processors = lib.mapAttrs' (
          table: _:
          lib.nameValuePair "resource/devloop-${table}" {
            attributes = [
              {
                key = "vanixiets.database";
                value = "devloop";
                action = "upsert";
              }
              {
                key = "vanixiets.table";
                value = table;
                action = "upsert";
              }
              {
                key = "host.name";
                value = hostName;
                action = "upsert";
              }
            ];
          }
        ) sourceReceivers;

        # Each source ends in the agent role's forward connector, which
        # logs/ingress receives from on a host holding both roles.
        service.pipelines = lib.mapAttrs' (
          table: receiver:
          lib.nameValuePair "logs/devloop-${table}" {
            receivers = [ receiver ];
            processors = [
              "memory_limiter"
              "resource/devloop-${table}"
            ];
            exporters = [ "forward" ];
          }
        ) sourceReceivers;
      };
    };
}
