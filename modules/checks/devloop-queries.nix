# checks.x86_64-linux.devloop-queries (design D14): binds the export queries
# and column grants of flake.lib.devloopCollection to the schema the nixbot
# input's migrations create, in a PostgreSQL started by nixpkgs'
# postgresqlTestHook with nixpkgs' postgresql_<postgresqlMajor>, the major
# devloop-collection's assertion binds to magnetite's package.
#
# Each run builds a fresh database: the input's migrations applied in
# lexical order, each with `psql -v ON_ERROR_STOP=1 --single-transaction`
# (the migrator's numeric order, one transaction per file, GR §1.3), the
# rendered grantSql, the fixture files, any mutant migration, then every
# entry of `roleQueries` as its role with its parameters bound through
# PREPARE … EXECUTE, and every entry of `assertions` over the results.
# Roles are LOGIN roles without a password, as on magnetite; the hook's
# initdb leaves local authentication at `trust`
# (postgres/postgres@REL_16_15:src/bin/initdb/initdb.c:2524-2532), so
# `psql -U <role>` opens a session as that role, and every privilege check
# runs against the role exactly as under magnetite's peer authentication.
#
# The clauses, each relating two independently defined values:
#   - abandoned: the query's value over fixture rows whose error text is
#     the marker nixbot's local patch wrote until 2026-11-25, the marker
#     inside other text, other text and null, and a failed row carrying the
#     marker, and the fixture's expectation;
#   - error cells: every cell the attribute query returns, and the error
#     texts the fixtures stored, read back from the database;
#   - outputs_out: the query's value over a row whose outputs is null and
#     one whose outputs.out is a path, and the fixture's outputs;
#   - built: the query's value over logs as long as the shortest that
#     announces the row's build, one byte shorter and of the upload's line
#     alone, over a row stored without a log size and one without a
#     derivation, and buildNoticeBytes, the length it adds to the
#     derivation's path, against what the fleet's Nix prints for a build;
#   - overlap: the rows returned for the fixture cursors, and the fixture
#     rows' ages relative to the cursors;
#   - lane columns: the build query's commit_sha and merged_pr_number over
#     a build a merge push took over and one still on its pull request,
#     and the fixture's values.
# Mutants, each of which must fail the run (D14): renameCached (a later
# migration renaming build_attributes.cached), selectError (a.error added to
# the attribute query's SELECT list), grantWithoutError (the collector's
# grant without build_attributes.error), errorUnderAlias (a.error under
# the drv_path alias), builtIgnoresPath (the log's length compared without
# the path's), builtExcludesShortest (the shortest announcement not taken
# for a build) and builtNullReadsFalse (a row that cannot be compared read
# as a download). The real run's
# `pg_dump --schema-only` of the three tables is $out/schema.sql, compared
# at plan time with magnetite's dump.
#
# Task 4 (design D11): the reconcile's queries, reconcileQueries, run as
# devloop-reconcile over the fixed window of reconcile-fixtures.sql; the
# clauses relate their rows to that file's rows and verdicts, and the
# mutants reconcileGrantWithoutFinishedAt (the role's grant without
# build_attributes.finished_at) and currentFinishIgnoresDuplicates (a
# currentFinish explaining every key nixbot still has) must fail the run.
{
  self,
  inputs,
  lib,
  ...
}:
{
  perSystem =
    { pkgs, system, ... }:
    let
      dc = self.lib.devloopCollection;
      inherit (self.lib.otelCollectorSchema.devloop) tables;
      postgresql = pkgs."postgresql_${dc.postgresqlMajor}";
      migrations = "${inputs.nixbot}/nixbot/nixbot/migrations";

      # psql variables set from fixture_clock before any query, each an SQL
      # timestamp expression over t0 rendered in the receiver's cursor form.
      clockVars = {
        cursor_old = "t0 - interval '10 minutes'";
        cursor_recent = "t0 - interval '1 minute'";
        window_start = "timestamptz '2026-10-20 00:00:00+00'";
        window_end = "timestamptz '2026-10-21 00:00:00+00'";
      };
      clockSql = pkgs.writeText "devloop-queries-clock.sql" (
        lib.concatStringsSep "\nUNION ALL\n" (
          lib.mapAttrsToList (
            name: expression:
            "SELECT '${name}=' || to_char((${expression}) AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS.US\"Z\"') FROM fixture_clock"
          ) clockVars
        )
        + ";\n"
      );

      # Loaded as postgres after the grants, in order.
      fixtureFiles = [
        ./devloop-queries/fixtures.sql
        ./devloop-queries/main-fixtures.sql
        ./devloop-queries/scheduled-fixtures.sql
        ./devloop-queries/reconcile-fixtures.sql
      ];

      # Stored keys that nixbot's window lacks, as devloop-reconcile passes
      # them to currentFinish: restarted and finished later (explained),
      # restarted and unfinished (explained), equal to nixbot's (a duplicate,
      # unexplained), unknown to nixbot (unexplained), a build equal to
      # nixbot's (unexplained), an unknown build (unexplained), and a key
      # outside the window (ignored).
      reconcileKeys = [
        {
          build_id = 9102;
          attr = "checks.x86_64-linux.restarted";
          finished_at_us = 1792497600000000;
        }
        {
          build_id = 9102;
          attr = "checks.x86_64-linux.running";
          finished_at_us = 1792497600000000;
        }
        {
          build_id = 9101;
          attr = "checks.x86_64-linux.a";
          finished_at_us = 1792490400123456;
        }
        {
          build_id = 9101;
          attr = "checks.x86_64-linux.gone";
          finished_at_us = 1792501200000000;
        }
        {
          build_id = 9102;
          attr = null;
          finished_at_us = 1792494000000000;
        }
        {
          build_id = 9105;
          attr = null;
          finished_at_us = 1792494000000000;
        }
        {
          build_id = 9101;
          attr = "checks.x86_64-linux.a";
          finished_at_us = 1792627200000000;
        }
      ];

      # Each entry is one prepared statement run as one role, once per
      # execution; its result is $work/$db/<name>.<execution>.tsv.
      roleQueries = queries: [
        {
          name = "ci_attribute";
          role = "opentelemetry-collector";
          types = [ "text" ];
          sql = queries.ci_attribute;
          executions = {
            old = [ ":'cursor_old'" ];
            recent = [ ":'cursor_recent'" ];
          };
        }
        {
          name = "ci_build";
          role = "opentelemetry-collector";
          types = [ "text" ];
          sql = queries.ci_build;
          executions = {
            old = [ ":'cursor_old'" ];
            recent = [ ":'cursor_recent'" ];
          };
        }
        {
          name = "main_event";
          role = "opentelemetry-collector";
          types = [ "text" ];
          sql = queries.main_event;
          executions = {
            first = [ "'1970-01-01T00:00:00.000000Z'" ];
            recent = [ ":'cursor_recent'" ];
          };
        }
        {
          name = "scheduled_run";
          role = "opentelemetry-collector";
          types = [ "text" ];
          sql = queries.scheduled_run;
          executions = {
            first = [ "'1970-01-01T00:00:00.000000Z'" ];
            recent = [ ":'cursor_recent'" ];
          };
        }
        # The tables here are so small that only a refused sequential scan
        # makes PostgreSQL show the index the query can use.
        {
          name = "scheduled_run_plan";
          role = "opentelemetry-collector";
          types = [ "text" ];
          sql = queries.scheduled_run;
          run = "SET enable_seqscan = off;\nEXPLAIN EXECUTE";
          executions.first = [ "'1970-01-01T00:00:00.000000Z'" ];
        }
        # The error texts the fixtures stored, read back as postgres: the
        # second value source of the error-cell clause.
        {
          name = "fixture_errors";
          role = "postgres";
          types = [ ];
          sql = "SELECT DISTINCT error FROM build_attributes WHERE error IS NOT NULL ORDER BY 1";
          executions.all = [ ];
        }
        {
          name = "reconcile_attributes";
          role = "devloop-reconcile";
          types = [
            "timestamptz"
            "timestamptz"
          ];
          sql = (queries.reconcile or dc.reconcileQueries).attributes;
          executions.window = [
            ":'window_start'"
            ":'window_end'"
          ];
        }
        {
          name = "reconcile_builds";
          role = "devloop-reconcile";
          types = [
            "timestamptz"
            "timestamptz"
          ];
          sql = (queries.reconcile or dc.reconcileQueries).builds;
          executions.window = [
            ":'window_start'"
            ":'window_end'"
          ];
        }
        {
          name = "reconcile_batch_builds";
          role = "devloop-reconcile";
          types = [
            "timestamptz"
            "timestamptz"
          ];
          sql = (queries.reconcile or dc.reconcileQueries).batchBuilds;
          executions.window = [
            ":'window_start'"
            ":'window_end'"
          ];
        }
        {
          name = "reconcile_current_finish";
          role = "devloop-reconcile";
          types = [
            "timestamptz"
            "timestamptz"
            "jsonb"
          ];
          sql = (queries.reconcile or dc.reconcileQueries).currentFinish;
          executions.window = [
            ":'window_start'"
            ":'window_end'"
            "'${builtins.toJSON reconcileKeys}'"
          ];
        }
      ];

      queryFile =
        query: execution: arguments:
        let
          list = items: lib.optionalString (items != [ ]) "(${lib.concatStringsSep ", " items})";
        in
        pkgs.writeText "devloop-queries-${query.name}-${execution}.sql" ''
          PREPARE ${query.name}${list query.types} AS
          ${query.sql};
          ${query.run or "EXECUTE"} ${query.name}${list arguments};
        '';

      # Each script runs with $db set and returns non-zero on failure.
      assertions = [
        {
          label = "abandoned is true only for the ignored_failure row whose error is exactly the marker";
          script = ''
            [ "$(value ci_attribute old attr checks.x86_64-linux.marker abandoned)" = true ] &&
              [ "$(value ci_attribute old attr checks.x86_64-linux.other-ignored abandoned)" = false ] &&
              [ "$(value ci_attribute old attr checks.x86_64-linux.null-error abandoned)" = false ] &&
              [ "$(value ci_attribute old attr checks.x86_64-linux.marker-in-text abandoned)" = false ] &&
              [ "$(value ci_attribute old attr checks.x86_64-linux.failed-marker abandoned)" = false ]
          '';
        }
        {
          label = "no ci_attribute cell holds any error text the fixtures stored";
          script = ''
            errors=$(result fixture_errors all)
            [ "$(tail -n +2 "$errors" | wc -l)" -ge 4 ] &&
              ! tail -q -n +2 "$(result ci_attribute old)" "$(result ci_attribute recent)" |
              grep -F -f <(tail -n +2 "$errors") >/dev/null
          '';
        }
        {
          label = "outputs_out is empty for a null outputs";
          script = ''
            [ "$(value ci_attribute old attr checks.x86_64-linux.other-ignored outputs_out)" = "" ] &&
              [ "$(value ci_attribute old attr checks.x86_64-linux.recent outputs_out)" = /nix/store/dddd-recent ]
          '';
        }
        {
          label = "built is true for the shortest log that announces the row's build, and false for one a byte shorter and for the upload's line alone";
          script = ''
            [ "$(value ci_attribute old attr checks.x86_64-linux.marker built)" = true ] &&
              [ "$(value ci_attribute old attr checks.x86_64-linux.other-ignored built)" = false ] &&
              [ "$(value ci_attribute old attr checks.x86_64-linux.recent built)" = false ]
          '';
        }
        {
          label = "built is false for a build stored without a log size, and empty, never false, for a row without a derivation to compare";
          script = ''
            [ "$(value ci_attribute old attr checks.x86_64-linux.lost-log built)" = false ] &&
              value ci_attribute old attr checks.x86_64-linux.no-derivation attr >/dev/null &&
              [ "$(value ci_attribute old attr checks.x86_64-linux.no-derivation built)" = "" ]
          '';
        }
        {
          label = "with a cursor 10 min old, the rows tied with the cursor and the rows 4 min old are returned";
          script = ''
            value ci_attribute old attr checks.x86_64-linux.marker attr >/dev/null &&
              value ci_attribute old attr checks.x86_64-linux.other-ignored attr >/dev/null &&
              value ci_attribute old attr checks.x86_64-linux.null-error attr >/dev/null &&
              value ci_attribute old attr checks.x86_64-linux.recent attr >/dev/null &&
              value ci_build old build_id 101 build_id >/dev/null &&
              value ci_build old build_id 102 build_id >/dev/null
          '';
        }
        {
          label = "the build query carries each build's commit and the pull request a merge push took its build over from, empty when there is none";
          script = ''
            [ "$(value ci_build old build_id 103 commit_sha)" = 3333333333333333333333333333333333333333 ] &&
              [ "$(value ci_build old build_id 103 merged_pr_number)" = 43 ] &&
              [ "$(value ci_build old build_id 103 pr_number)" = "" ] &&
              [ "$(value ci_build old build_id 101 merged_pr_number)" = "" ] &&
              [ "$(value ci_build old build_id 101 pr_number)" = 42 ]
          '';
        }
        {
          label = "with a cursor 1 min old, the rows 4 min old are returned and the rows 7 min old are not";
          script = ''
            value ci_attribute recent attr checks.x86_64-linux.recent attr >/dev/null &&
              value ci_build recent build_id 102 build_id >/dev/null &&
              ! value ci_attribute recent attr checks.x86_64-linux.old attr >/dev/null &&
              ! value ci_build recent build_id 103 build_id >/dev/null
          '';
        }
        {
          label = "main_event: each push of main, and the verdict of the build that stands for it, also one taken over from a request, the result of each step that ran for main, and nothing of a build whose commit was never main";
          script = ''
            mainEvents first
            [ "$(mainEvents first)" = ${
              lib.escapeShellArg (
                lib.concatStringsSep "\n" [
                  "acme/served|judged|7||feat: seven|someone|succeeded|7|0|0||23 22"
                  "acme/served|judged|a||fix: one|someone|failed|1|8|6|a, b, c, d, e|60 59"
                  "acme/served|judged|b||feat: two|someone|succeeded|3|0|0||6 4"
                  "acme/served|judged|d||long long long long long long long long long long long long long long long long long long long long|someone|succeeded|6|0|0||25 24"
                  "acme/served|moved|7||feat: seven|someone||||||23 23"
                  "acme/served|moved|a||fix: one|someone||||||60 60"
                  "acme/served|moved|b||feat: two|someone||||||45 45"
                  "acme/served|moved|b||feat: two|someone||||||6 6"
                  "acme/served|moved|c|||someone||||||30 30"
                  "acme/served|moved|d||long long long long long long long long long long long long long long long long long long long long|someone||||||25 25"
                  "acme/served|stepped|b|deploy|feat: two|someone|succeeded|3||||6 6"
                  "acme/served|stepped|b|publish|feat: two|someone|failed|3||||6 3"
                ]
              )
            } ] && [ "$(mainEvents recent)" = ${
              lib.escapeShellArg (
                lib.concatStringsSep "\n" [
                  "acme/served|judged|b||feat: two|someone|succeeded|3|0|0||6 4"
                  "acme/served|stepped|b|publish|feat: two|someone|failed|3||||6 3"
                ]
              )
            } ]
          '';
        }
        {
          label = "main_event: a failed check of texts gives its kind, number and commit when the step's last line is its report, and nothing of any other log";
          script = ''
            textChecks
            [ "$(textChecks)" = ${
              lib.escapeShellArg (
                lib.concatStringsSep "\n" [
                  "check-texts-of-bare|failed|findings|2|${lib.concatStrings (lib.replicate 40 "9")}"
                  "default.check-texts-of-foreign|failed|||"
                  "default.check-texts-of-green|succeeded|||"
                  "default.check-texts-of-long|failed|||"
                  "default.check-texts-of-none|failed|not-judged||"
                  "default.check-texts-of-one|failed|findings|1|${lib.concatStrings (lib.replicate 40 "8")}"
                  "default.check-texts-of-quoted|failed|||"
                  "default.check-texts-of-renamed|failed|||"
                  "default.check-texts-of-short|failed|||"
                  "default.check-texts-of-silent|failed|||"
                  "default.check-texts-of-two|failed|findings|2|${lib.concatStrings (lib.replicate 40 "9")}"
                  "default.check-texts-of-zero|failed|||"
                  "default.recheck-texts-of-two|failed|||"
                ]
              )
            } ]
          '';
        }
        {
          label = "scheduled_run: each ended run of any repository's schedule within 2 days, and no other kind of run";
          script = ''
            scheduledRuns() { tail -n +2 "$(result scheduled_run "$1")" | cut -f 2-5 | LC_ALL=C sort; }
            scheduledRuns first
            [ "$(scheduledRuns first)" = ${
              lib.escapeShellArg (
                lib.concatStringsSep "\n" [
                  "acme/off\tnightly\tcompare\tsucceeded"
                  "acme/served\thourly\tcompare\tfailed"
                  "acme/served\thourly\tcompare\tsucceeded"
                  "acme/served\tnightly\ttidy  up\tsucceeded"
                ]
              )
            } ] && [ "$(scheduledRuns recent)" = ${lib.escapeShellArg "acme/served\thourly\tcompare\tfailed"} ]
          '';
        }
        {
          label = "scheduled_run: effect_runs_project_idx bounds the reading by repository and by start";
          script = ''
            cat "$(result scheduled_run_plan first)"
            grep -A 1 'effect_runs_project_idx' "$(result scheduled_run_plan first)" |
              grep -E 'Index Cond: \(\(project_id = p.id\) AND \(started_at >= '
          '';
        }
        {
          label = "the collector's role is refused the logs of nixbot's steps, whose view gives five columns and runs as the table's owner";
          script = ''
            (
            as_collector() { psql -X -q -A -t -v ON_ERROR_STOP=1 -U opentelemetry-collector -d "$db" -c "$1" 2>&1; }
            refusal=$(as_collector "SELECT error FROM public.effect_runs") && exit 1
            grep -qF 'permission denied for table effect_runs' <<< "$refusal" || exit 1
            [ "$(as_collector "SELECT count(*) > 3 FROM devloop.text_check")" = t ] || exit 1
            ! as_collector "DELETE FROM devloop.text_check" >/dev/null || exit 1
            [ "$(psql -X -q -A -t -U postgres -d "$db" -c "SELECT string_agg(column_name, ' ' ORDER BY ordinal_position) FROM information_schema.columns WHERE table_schema = 'devloop' AND table_name = 'text_check'")" \
              = "build_id step texts findings brought_by" ] || exit 1
            [ "$(psql -X -q -A -t -U postgres -d "$db" -c "SELECT proowner::regrole || ' ' || array_to_string(proconfig, ' ') || ' ' || has_function_privilege('devloop-reconcile', oid, 'EXECUTE') FROM pg_proc WHERE proname = 'read_text_checks'")" \
              = 'nixbot search_path=pg_catalog, pg_temp false' ]
            )
          '';
        }
        {
          label = "the collector's role reads the queue's view, cannot write it, and is refused the table and each of its columns";
          script = ''
            (
            as_collector() { psql -X -q -A -t -v ON_ERROR_STOP=1 -U opentelemetry-collector -d "$db" -c "$1" 2>&1; }
            columns=$(psql -X -q -A -t -U postgres -d "$db" -c "SELECT column_name FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'work_queue'")
            grep -qx payload <<< "$columns" || exit 1
            for column in $columns '*' 'count(*)'; do
              case "$column" in [a-z]*[a-z_]) column="\"$column\"" ;; esac
              refusal=$(as_collector "SELECT $column FROM public.work_queue") && exit 1
              grep -qF 'permission denied for table work_queue' <<< "$refusal" || exit 1
            done
            [ "$(as_collector "SELECT count(*) > 5 FROM devloop.work_queue_event")" = t ] || exit 1
            [ "$(as_collector "SELECT has_table_privilege('devloop.work_queue_event', 'INSERT, UPDATE, DELETE, TRUNCATE')")" = f ] || exit 1
            ! as_collector "DELETE FROM devloop.work_queue_event" >/dev/null
            )
          '';
        }
        {
          label = "the queue's view has these columns and no other, and its function runs as the table's owner";
          script = ''
            [ "$(psql -X -q -A -t -U postgres -d "$db" -c "SELECT string_agg(column_name, ' ' ORDER BY ordinal_position) FROM information_schema.columns WHERE table_schema = 'devloop' AND table_name = 'work_queue_event'")" \
              = "kind id created_at commit_sha of_request of_tag forge forge_repo_id branch actor subject skip_ci build_id" ] &&
              [ "$(psql -X -q -A -t -U postgres -d "$db" -c "SELECT proowner::regrole FROM pg_proc WHERE proname = 'read_work_queue'")" = nixbot ]
          '';
        }
        {
          label = "nixbot's migrations may change and drop its queue under the view";
          script = ''
            psql -X -q -v ON_ERROR_STOP=1 -U nixbot -d "$db" -c 'BEGIN' \
              -c 'ALTER TABLE work_queue ALTER COLUMN created_at TYPE timestamp' \
              -c 'ALTER TABLE work_queue DROP COLUMN payload' -c 'DROP TABLE work_queue' -c 'ROLLBACK'
          '';
        }
        {
          label = "reconcile: attributes returns nixbot's (build_id, attr, finished_at) in the window, the start included, as devloop-reconcile";
          script = ''
            [ "$(tail -n +2 "$(result reconcile_attributes window)" | LC_ALL=C sort)" = ${
              lib.escapeShellArg (
                lib.concatStringsSep "\n" [
                  "9101\tchecks.x86_64-linux.a\t1792490400123456"
                  "9101\tchecks.x86_64-linux.cached\t1792490400123456"
                  "9106\tchecks.x86_64-linux.midnight\t1792454400000000"
                ]
              )
            } ]
          '';
        }
        {
          label = "reconcile: builds returns nixbot's (id, finished_at) in the window, the start included and the end excluded, as devloop-reconcile";
          script = ''
            [ "$(tail -n +2 "$(result reconcile_builds window)" | LC_ALL=C sort)" = ${
              lib.escapeShellArg (
                lib.concatStringsSep "\n" [
                  "9101\t1792490400123456"
                  "9102\t1792494000000000"
                  "9106\t1792454400000000"
                ]
              )
            } ]
          '';
        }
        {
          label = "reconcile: batchBuilds counts the one gitea-mq/batch/ build finished in the window as devloop-reconcile";
          script = ''[ "$(tail -n +2 "$(result reconcile_batch_builds window)")" = 1 ]'';
        }
        {
          label = "reconcile: currentFinish returns exactly the stored keys nixbot does not explain, as devloop-reconcile";
          script = ''
            [ "$(tail -n +2 "$(result reconcile_current_finish window)" | LC_ALL=C sort)" = ${
              lib.escapeShellArg (
                lib.concatStringsSep "\n" [
                  "9101\tchecks.x86_64-linux.a\t1792490400123456\t1792490400123456"
                  "9101\tchecks.x86_64-linux.gone\t1792501200000000\tabsent"
                  "9102\t\t1792494000000000\t1792494000000000"
                  "9105\t\t1792494000000000\tabsent"
                ]
              )
            } ]
          '';
        }
      ];

      replaceOnce =
        name: from: to: text:
        let
          replaced = builtins.replaceStrings [ from ] [ to ] text;
        in
        assert lib.assertMsg (replaced != text) "devloop-queries: mutant ${name} matched nothing";
        replaced;

      real = {
        inherit (dc) queries grantSql;
        afterFixtures = [ ];
      };
      mutants = {
        renameCached = real // {
          afterFixtures = [ ./devloop-queries/mutant-rename-cached.sql ];
        };
        selectError = real // {
          queries = dc.queries // {
            ci_attribute =
              replaceOnce "selectError" "SELECT '' AS \"body\",\n" "SELECT '' AS \"body\",\n  a.error,\n"
                dc.queries.ci_attribute;
          };
        };
        grantWithoutError = real // {
          grantSql =
            replaceOnce "grantWithoutError" ''"cached", "error", "drv_path"'' ''"cached", "drv_path"''
              dc.grantSql;
        };
        # The reconcile's grant without build_attributes.finished_at: its
        # attribute query must then be refused (design D10).
        reconcileGrantWithoutFinishedAt = real // {
          grantSql =
            replaceOnce "reconcileGrantWithoutFinishedAt"
              ''GRANT SELECT ("build_id", "attr", "finished_at") ON "build_attributes" TO "devloop-reconcile";''
              ''GRANT SELECT ("build_id", "attr") ON "build_attributes" TO "devloop-reconcile";''
              dc.grantSql;
        };
        # A currentFinish that explains every key nixbot still has, so a
        # duplicated stored row would pass C1 (design D11).
        currentFinishIgnoresDuplicates = real // {
          queries = dc.queries // {
            reconcile = dc.reconcileQueries // {
              currentFinish =
                replaceOnce "currentFinishIgnoresDuplicates"
                  " OR (c.current_us IS NOT NULL AND c.current_us <= c.finished_at_us)"
                  ""
                  dc.reconcileQueries.currentFinish;
            };
          };
        };
      }
      # The query of main without one of its conditions.
      //
        lib.mapAttrs
          (
            name:
            { from, to }:
            real
            // {
              queries = dc.queries // {
                main_event = replaceOnce name from to dc.queries.main_event;
              };
            }
          )
          {
            mainOwnBuildsOnly = {
              from = " OR f.build_id IS NOT NULL";
              to = "";
            };
            mainAnyDelivery = {
              from = " AND f.commit_sha = s.commit_sha";
              to = "";
            };
            mainPullRequests = {
              from = "AND NOT of_request AND NOT of_tag";
              to = "AND NOT of_tag";
            };
            mainTags = {
              from = " AND NOT of_tag";
              to = "";
            };
            mainAnyBranch = {
              from = " AND branch = p.default_branch";
              to = "";
            };
            mainSwitchedOff = {
              from = "WHERE p.enabled";
              to = "";
            };
            mainUnfinished = {
              from = "WHERE v.status IN ('succeeded', 'failed')\nUNION";
              to = "UNION";
            };
            mainFirstPush = {
              from = "s.commit_sha, s.pushed_at DESC";
              to = "s.commit_sha, s.pushed_at";
            };
            stepsChecked = {
              from = "e.kind = 'push' AND ";
              to = "";
            };
            stepsOfRequests = {
              from = " AND b.effects_pr_number IS NULL";
              to = "";
            };
            stepsOfBatches = {
              from = "b.effects_branch = s.default_branch AND ";
              to = "";
            };
            stepsOfRedMain = {
              from = "WHERE v.status = 'succeeded' AND v.steps_ran";
              to = "WHERE v.steps_ran";
            };
            stepsNotRun = {
              from = " AND e.status IN ('succeeded', 'failed')";
              to = "";
            };
            mainEveryName = {
              from = " AND a.place <= 5";
              to = "";
            };
          }
      //
        lib.mapAttrs
          (
            name:
            { from, to }:
            real
            // {
              queries = dc.queries // {
                scheduled_run = replaceOnce name from to dc.queries.scheduled_run;
              };
            }
          )
          {
            scheduledAnyKind = {
              from = " AND kind = 'schedule'";
              to = "";
            };
            scheduledAnyRepository = {
              from = "project_id = p.id AND ";
              to = "";
            };
            scheduledEveryAge = {
              from = " AND started_at >= now() - interval '2 days'";
              to = "";
            };
            # The same rows, read through all of effect_runs.
            scheduledJoinedAnyWay = {
              from = "OFFSET 0";
              to = "";
            };
            scheduledWithoutIndex = {
              from = "AND started_at >= now()";
              to = "AND finished_at >= now()";
            };
          }
      // lib.mapAttrs (name: { from, to }: real // { grantSql = replaceOnce name from to dc.grantSql; }) {
        queueTableGranted = {
          from = "GRANT SELECT ON devloop.work_queue_event";
          to = "GRANT SELECT (payload) ON public.work_queue TO \"opentelemetry-collector\";\nGRANT SELECT ON devloop.work_queue_event";
        };
        queueViewWritable = {
          from = "GRANT SELECT ON devloop.work_queue_event";
          to = "GRANT ALL ON devloop.work_queue_event";
        };
        queueViewOnTable = {
          from = "AS SELECT * FROM devloop.read_work_queue();";
          to = "AS SELECT * FROM devloop.read_work_queue() WHERE (SELECT count(payload) FROM public.work_queue) >= 0;";
        };
        queueReadAsPostgres = {
          from = "'ALTER FUNCTION devloop.read_work_queue() OWNER TO %I'";
          to = "'SELECT %L'";
        };
        queueReadAsCaller = {
          from = "SECURITY DEFINER";
          to = "SECURITY INVOKER";
        };
        stepLogsGranted = {
          from = "GRANT SELECT ON devloop.text_check";
          to = "GRANT SELECT (error) ON public.effect_runs TO \"opentelemetry-collector\";\nGRANT SELECT ON devloop.text_check";
        };
        textsReadAsPostgres = {
          from = "'ALTER FUNCTION devloop.read_text_checks() OWNER TO %I'";
          to = "'SELECT %L'";
        };
        textsReadByAll = {
          from = "REVOKE ALL ON FUNCTION devloop.read_text_checks() FROM PUBLIC;";
          to = "";
        };
        textsWithinALine = {
          from = "'(?:^|\\n)texts-of-main";
          to = "'texts-of-main";
        };
        textsAnyLine = {
          from = "exit code -?[0-9]+)?$')";
          to = "exit code -?[0-9]+)?')";
        };
        textsBehindNixbot = {
          from = "(?:\\nerror: [^\\n]* failed with exit code -?[0-9]+)?$";
          to = "$";
        };
        textsOfAnother = {
          from = "(r.name = 'check-texts-of-' || m.report[1] OR r.name LIKE '%.check-texts-of-' || m.report[1])";
          to = "m.report IS NOT NULL";
        };
        textsShortCommit = {
          from = "([0-9a-f]{40})";
          to = "([0-9a-f]+)";
        };
        textsNone = {
          from = "findings=([1-9]";
          to = "findings=([0-9]";
        };
        textsLongNumber = {
          from = "[0-9]{0,5})";
          to = "[0-9]*)";
        };
        textsOfRequests = {
          from = "WHERE r.kind = 'push' AND r.status";
          to = "WHERE r.status";
        };
        queueWholePayload = {
          from = "(payload ->> 'commit_message', chr(10), 1)";
          to = "(payload::text, chr(10), 1)";
        };
        mainSkipped = {
          from = "~* '";
          to = "~ '";
        };
        mainControlCharacters = {
          from = "split_part(payload ->> 'commit_message', chr(10), 1), '[";
          to = "split_part(payload ->> 'commit_message', chr(10), 1), 'Q[";
        };
      }
      // {
        errorUnderAlias = real // {
          queries = dc.queries // {
            ci_attribute =
              replaceOnce "errorUnderAlias" ''coalesce((a.drv_path)::text, ''') AS "drv_path"''
                ''coalesce((a.error)::text, ''') AS "drv_path"''
                dc.queries.ci_attribute;
          };
        };
        builtIgnoresPath = real // {
          queries = dc.queries // {
            ci_attribute =
              replaceOnce "builtIgnoresPath" "a.log_size >= octet_length(a.drv_path) + " "a.log_size >= "
                dc.queries.ci_attribute;
          };
        };
        builtExcludesShortest = real // {
          queries = dc.queries // {
            ci_attribute =
              replaceOnce "builtExcludesShortest" "a.log_size >= " "a.log_size > "
                dc.queries.ci_attribute;
          };
        };
        builtNullReadsFalse = real // {
          queries = dc.queries // {
            ci_attribute =
              replaceOnce "builtNullReadsFalse" "'') AS \"built\"" "'false') AS \"built\""
                dc.queries.ci_attribute;
          };
        };
      };

      # run_<name>: builds database <db>, runs every query and assertion;
      # returns 1 at the first failure.
      runFunction = name: db: run: ''
        run_${name}() {
          local db=${db}
          createdb -U postgres -O nixbot "$db" || return 1
          mkdir -p "$work/$db"
          for migration in ${migrations}/*.sql; do
            psql -X -q -v ON_ERROR_STOP=1 --single-transaction -U nixbot -d "$db" -f "$migration" || return 1
          done
          sql_as postgres "$db" ${pkgs.writeText "devloop-queries-grants.sql" run.grantSql} || return 1
          ${lib.concatMapStrings (file: ''
            sql_as postgres "$db" ${file} || return 1
          '') (fixtureFiles ++ run.afterFixtures)}
          psql -X -q -A -t -v ON_ERROR_STOP=1 -U postgres -d "$db" -f ${clockSql} > "$work/$db/clock" || return 1
          clock_args=()
          while IFS= read -r line; do clock_args+=(-v "$line"); done < "$work/$db/clock"
          ${lib.concatMapStrings (
            query:
            lib.concatStrings (
              lib.mapAttrsToList (execution: arguments: ''
                psql -X -q -A -F "$tab" -P footer=off -v ON_ERROR_STOP=1 "''${clock_args[@]}" \
                  -U ${lib.escapeShellArg query.role} -d "$db" -f ${queryFile query execution arguments} \
                  > "$(result ${query.name} ${execution})" || return 1
              '') query.executions
            )
          ) (roleQueries run.queries)}
          ${lib.concatMapStrings (assertion: ''
            if ! { ${assertion.script}
            }; then
              echo ${lib.escapeShellArg "FAIL: ${assertion.label}"}
              return 1
            fi
            echo ${lib.escapeShellArg "ok: ${assertion.label}"}
          '') assertions}
        }
      '';
      # A file, because the phase is one environment variable of the builder,
      # which Linux limits to 128 KiB.
      runs = pkgs.writeText "devloop-queries-runs.sh" (
        runFunction "real" "nixbot" real
        + lib.concatStrings (lib.mapAttrsToList (name: run: runFunction name "nixbot_${name}" run) mutants)
      );
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        devloop-queries.class = "small";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        devloop-queries = pkgs.stdenvNoCC.mkDerivation {
          name = "devloop-queries";
          dontUnpack = true;
          dontConfigure = true;
          dontBuild = true;
          dontInstall = true;
          doCheck = true;
          nativeCheckInputs = [
            postgresql
            pkgs.postgresqlTestHook
          ];
          checkPhase = ''
            runHook preCheck
            work=$(mktemp -d)
            tab=$'\t'

            sql_as() { psql -X -q -v ON_ERROR_STOP=1 -U "$1" -d "$2" -f "$3"; }
            # result NAME EXECUTION: the result file of one execution in $db.
            result() { echo "$work/$db/$1.$2.tsv"; }
            # value NAME EXECUTION KEYCOLUMN KEY COLUMN: COLUMN of the first
            # row whose KEYCOLUMN is KEY; exit 1 when there is none.
            value() {
              awk -F "$tab" -v k="$3" -v key="$4" -v c="$5" '
                NR == 1 { for (i = 1; i <= NF; i++) col[$i] = i; if (!(k in col) || !(c in col)) exit 2; next }
                $col[k] == key { print $col[c]; found = 1; exit }
                END { if (!found) exit 1 }
              ' "$(result "$1" "$2")"
            }

            # mainEvents EXECUTION: the rows of main_event, sorted, with a
            # commit's first digit and the minutes since the push and the event.
            mainEvents() {
              psql -X -q -A -t -F '|' -v ON_ERROR_STOP=1 -U postgres -d "$db" <<SQL
            CREATE TEMP TABLE got (body text, project text, kind text, commit_sha text, step text, subject text, actor text, pushed_at text, status text, build_number text, checks text, failed text, failing text, texts text, findings text, brought_by text, ts text);
            \\copy got FROM '$(result main_event "$1")' WITH (FORMAT csv, DELIMITER E'\t', HEADER, NULL '~')
            SELECT project, kind, left(commit_sha, 1), step, subject, actor, status, build_number, checks, failed, failing,
              round(extract(epoch FROM t0 - pushed_at::timestamptz) / 60) || ' ' || round(extract(epoch FROM t0 - ts::timestamptz) / 60)
            FROM got, fixture_clock WHERE step IS NULL OR step NOT LIKE '%check-texts-of-%' ORDER BY project, kind, commit_sha, step, pushed_at;
            SQL
            }
            # textChecks: what main_event says of the checks of texts.
            textChecks() {
              awk -F "$tab" 'NR == 1 { for (i = 1; i <= NF; i++) c[$i] = i; next }
                $c["step"] ~ /check-texts-of-/ { print $c["step"], $c["status"], $c["texts"], $c["findings"], $c["brought_by"] }' OFS='|' "$(result main_event first)" | LC_ALL=C sort
            }

            psql -X -q -v ON_ERROR_STOP=1 -U postgres -d postgres <<'SQL'
            CREATE ROLE "opentelemetry-collector" LOGIN;
            CREATE ROLE "devloop-reconcile" LOGIN;
            CREATE ROLE nixbot LOGIN;
            SQL

            source ${runs}

            env HOME="$work" NIX_CONF_DIR="$work" NIX_STATE_DIR="$work/nix-state" NIX_LOG_DIR="$work/nix-log" \
              ${self.lib.fleetNix pkgs}/bin/nix-build --dry-run --store "$work/nix-store" --option substituters "" \
              -E 'derivation { name = "x"; system = builtins.currentSystem; builder = "/bin/sh"; }' 2> "$work/notice"
            announced=$(grep -o '/nix/store/.*[.]drv$' "$work/notice")
            if [ "$(wc -c < "$work/notice")" != $(( ''${#announced} + ${toString dc.buildNoticeBytes} )) ]; then
              cat "$work/notice"
              echo "FAIL: Nix does not announce a build in buildNoticeBytes and the derivation's path, so built misjudges nixbot's logs"
              exit 1
            fi
            echo "ok: Nix announces a build in ${toString dc.buildNoticeBytes} bytes and the derivation's path"

            run_real
            mkdir -p "$out"
            pg_dump -U postgres --schema-only -t builds -t build_attributes -t projects nixbot > "$out/schema.sql"

            ${lib.concatMapStrings (name: ''
              if output=$(run_${name} 2>&1); then
                echo "$output"
                echo "FAIL: mutant ${name} was accepted"
                exit 1
              fi
              echo "mutant ${name} rejected: $(grep -m 1 -E 'FAIL: |ERROR: ' <<< "$output")"
            '') (lib.attrNames mutants)}

            runHook postCheck
          '';
        };
      };
    };
}
