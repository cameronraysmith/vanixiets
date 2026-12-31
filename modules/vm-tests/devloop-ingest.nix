# On-demand runtime tests of the dev-loop collection path, built as three
# tests from the one container below:
#   - devloop-ingest, the large test of the collection path, the documented
#     queries and six SQL alert rules: firstStart, releaseRecord,
#     noAutoCreate, overlap, tableShape, switch, documentedQueries, burnRule,
#     ietsHealthRule, runtimeRules, convergenceRule;
#   - devloop-ingest-flow, the medium test of the delivery collection
#     path: firstStart, mqEvents, alertEvents, ciBuildProject, flowQueries;
#   - devloop-ingest-reconcile, the enormous test of devloop-reconcile and its
#     mutant legs, whose waits on the receiver's polls are what it proves:
#     firstStart, the container's readiness gate, then reconcile. Run weekly
#     or on demand after a run notice.
#
# One systemd-nspawn container on a builder advertising uid-range
# (magnetite) runs PostgreSQL with the nixbot input's migrations, applied by
# a stand-in nixbot.service that devloop-pg-grants orders after; GreptimeDB
# with magnetite's databases, the devloop tables and pipelines and the
# credentials of magnetite's greptimedb-users generator; the collector with
# both roles and devloop-collection; a stub gitea-mq.service printing the
# lines of /run/devloop-ingest/gitea-mq-lines; a stand-in nixbot.service that
# also prints one `evaluation finished` record, preceded by a `starting
# evaluation` line, per line of /run/devloop-ingest/nixbot-eval-lines, at
# start and at each reload, stamped with the current time; release-record
# over the repository release-record-rehearsal made, started once at boot and
# never by its timer; and the deploy-record activation snippet. testScript is helpers.py followed by
# the test's case list, in order.
#
# What it establishes: the first send of each devloop exporter this container
# feeds (every table but `unfedTables`) succeeds when the store, its schema
# job and the collector start together, and fails when the schema job has not
# created its table (auto_create_table=false); each stored table equals the
# allow-list; overlap re-reads leave one row per key; lines
# outside the five batch messages are not stored; nixbot's evaluation
# records reach eval_run field for field and its other lines do not; one
# activation appends one deploy record naming both closures and reaches the
# store; one line of each kind appended through deploy-record-append within
# one second reaches it field for field, and a line without kind is stored as
# an activation; the two releases on the fixture's `deploy`, and not its
# unsigned head, reach release, each reading of the head reaches deploy_head,
# and DeployHeadUnverified names that head until a release is the head; the
# documented queries answer on the packaged GreptimeDB.
#
# What it does not establish: the collector's keep-list (`retain`) and body
# removal, which are defence in depth with no test here, because the
# pre-created DDL and each pipeline's VRL reset (`. = {}` and one assignment
# per allow-listed field) decide the stored columns whatever the record
# carries; the collector's order after the schema job, which R3.1's
# schemaOrderDropped mutant judges; nixbot itself (the stand-in only migrates),
# magnetite's journal retention, deployed credentials or storage, the OOM
# order, or a configuration switch the container cannot perform: its systems
# carry no switch-to-configuration, so the switch case runs the activation
# script and prints a `limitation:` line. A configuration mutant is
# installed at runtime as a drop-in, because an nspawn node cannot switch to
# a specialisation.
{ self, inputs, ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      system,
      fleetPkgs,
      self',
      ...
    }:
    {
      # devloop-ingest-reconcile is enormous, limit 3,600 s. Its reconcile
      # case runs in two parts, the build, batch, deploy and evaluation legs
      # and then the queue and alert leg, each inside one UTC day: a part
      # sleeps into the next UTC day when fewer seconds than its guard
      # remain, up to its guard plus 60 s. So each guard must exceed its
      # part's duration, and the whole script plus the larger of the two
      # worst-case sleeps must stay under 3,600 s: only one part can sleep,
      # as a part that slept starts the other far from the next midnight.
      # modules/vm-tests/README.md records the measured durations.
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        devloop-ingest = {
          class = "large";
          reason = "the overlap case waits for three 60 s receiver polls, and with the other ten cases the script takes close to 300 s";
        };
        # Its cases wait on the receivers' polls, so it is medium.
        devloop-ingest-flow = {
          class = "medium";
          measured = true;
        };
        devloop-ingest-reconcile = {
          class = "enormous";
          reason = "reconcile's legs wait out the receivers' 60 s polls, which is what the case proves";
        };
      };
      vmTests =
        let
          # perSystem `pkgs` lacks the flake overlay that carries
          # greptimedb-bin.
          nodePkgs = fleetPkgs;
          reference = self.nixosConfigurations.magnetite.config;
          # flake data; devloopIngest asserts magnetite declares exactly this map
          inherit (self.lib.otelCollectorSchema) databases;
          usersGenerator = reference.clan.core.vars.generators.greptimedb-users;
          schema = self.lib.otelCollectorSchema;
          devloop = self.lib.devloopCollection;
          vars = "/run/devloop-ingest-vars";
          credentialConsumers = [
            "greptimedb.service"
            "greptimedb-schema.service"
            "opentelemetry-collector.service"
            "devloop-reconcile.service"
          ];
          pki = self.lib.otelTestPki pkgs;

          # nixbot's rows at boot: build 9001 is a pull-request build whose
          # three attributes finish in one transaction (a finished_at tie),
          # one abandoned by the marker and one an ignored_failure with
          # error text; build 9002 is a merge-queue build with no
          # pull-request number and one cached attribute. A push to main and
          # a scheduled run stand alone, so that every query gives a row.
          baselineFixtures = pkgs.writeText "devloop-ingest-baseline.sql" ''
            INSERT INTO projects (id, forge, forge_repo_id, owner, name, default_branch, url, enabled)
            OVERRIDING SYSTEM VALUE
            VALUES (1, 'gitea', '1', 'crs58', 'vanixiets', 'main', 'https://gitea.example/crs58/vanixiets', true);
            INSERT INTO builds (id, project_id, number, commit_sha, branch, pr_number, status, created_at, started_at, finished_at, eval_duration_ms, eval_completed)
            OVERRIDING SYSTEM VALUE
            VALUES
              (9001, 1, 1, 'a000000000000000000000000000000000009001', 'pr/9001', 9001, 'failed', now() - interval '30 minutes', now() - interval '25 minutes', now() - interval '10 minutes', 4200, true),
              (9002, 1, 2, 'b000000000000000000000000000000000009002', 'gitea-mq/batch/1', NULL, 'succeeded', now() - interval '29 minutes', now() - interval '28 minutes', now() - interval '11 minutes', 3100, true);
            INSERT INTO build_attributes (build_id, attr, system, drv_path, outputs, status, cached, error, started_at, finished_at, eval_wall_ms, eval_alloc_bytes)
            VALUES
              (9001, 'checks.x86_64-linux.pass', 'x86_64-linux', '/nix/store/00000000000000000000000000000001-pass.drv', '{"out": "/nix/store/00000000000000000000000000000001-pass"}', 'succeeded', false, NULL, now() - interval '20 minutes', now() - interval '12 minutes', 900, 1048576),
              (9001, 'checks.x86_64-linux.abandoned', 'x86_64-linux', '/nix/store/00000000000000000000000000000002-abandoned.drv', NULL, 'ignored_failure', false, '${devloop.abandonMarker}', NULL, now() - interval '12 minutes', NULL, NULL),
              (9001, 'checks.x86_64-linux.broken', 'x86_64-linux', '/nix/store/00000000000000000000000000000003-broken.drv', NULL, 'ignored_failure', false, 'error: builder for broken failed with exit code 1', now() - interval '19 minutes', now() - interval '12 minutes', 700, 524288),
              (9002, 'checks.x86_64-linux.cached', 'x86_64-linux', '/nix/store/00000000000000000000000000000004-cached.drv', '{"out": "/nix/store/00000000000000000000000000000004-cached"}', 'skipped_local', true, NULL, NULL, now() - interval '13 minutes', 50, 65536);
            INSERT INTO work_queue (kind, dedup_key, payload, created_at)
            VALUES ('change', 'baseline-push', '{"forge": "gitea", "forge_repo_id": "1", "branch": "main", "commit_sha": "c000000000000000000000000000000000009003", "commit_message": "fix: it"}', now() - interval '9 minutes');
            INSERT INTO effect_runs (project_id, kind, schedule_name, name, status, started_at, finished_at)
            VALUES (1, 'schedule', 'hourly', 'compare', 'succeeded', now() - interval '9 minutes', now() - interval '8 minutes');
          '';

          # Prints one line at a time, so the journal gives each line its
          # own __REALTIME_TIMESTAMP.
          giteaMqStub = pkgs.writeShellScript "gitea-mq-stub" ''
            while IFS= read -r line; do
              printf '%s\n' "$line"
              sleep 0.05
            done < /run/devloop-ingest/gitea-mq-lines
          '';

          # The two lines nixbot's JSON formatter writes around an evaluation
          # (Mic92/nixbot@171a8c77:nixbot/nixbot/log.py:25-43; the
          # `evaluation finished` fields from nixbot-evaluation-record.patch),
          # each stamped with the current time to the millisecond, so the
          # reconcile's window holds them and each record has its own ts.
          nixbotEvalStub = pkgs.writeShellScript "nixbot-eval-stub" ''
            while IFS= read -r fields; do
              [ -n "$fields" ] || continue
              ts=$(${pkgs.coreutils}/bin/date -u +%Y-%m-%dT%H:%M:%S.%3NZ)
              printf '{"ts": "%s", "level": "info", "logger": "nixbot.nix_eval", "msg": "starting evaluation", "worktree": "/var/lib/nixbot/worktrees/stub", "argv0": "bwrap"}\n' "$ts"
              printf '{"ts": "%s", "level": "info", "logger": "nixbot.nix_eval", "msg": "evaluation finished", %s}\n' "$ts" "$fields"
              ${pkgs.coreutils}/bin/sleep 0.05
            done < /run/devloop-ingest/nixbot-eval-lines
          '';

          # Task 4: an attribute rendered at runtime by a container path.
          currentSystemLink = "/run/devloop-ingest/current-system";
          # replaceOnce NAME FROM TO TEXT: TEXT with its one FROM replaced.
          replaceOnce =
            name: from: to: text:
            assert lib.assertMsg (
              builtins.length (lib.splitString from text) == 2
            ) "devloop-ingest: mutant ${name} must match exactly once";
            builtins.replaceStrings [ from ] [ to ] text;
          # A list option cannot be edited in place, so the receiver
          # mutants below rebuild a whole list; the container asserts that
          # each rebuilt list, given the real values, equals its
          # configuration's, so a mutant differs only where it says.
          queryElement = table: sql: {
            inherit sql;
            tracking_column = "finished_at";
            tracking_start_value = "1970-01-01T00:00:00.000000Z";
            logs = [
              {
                body_column = "body";
                attribute_columns = map (
                  column: column.name
                ) self.lib.otelCollectorSchema.devloop.tables.${table}.columns;
              }
            ];
          };
          journaldOperators = [
            {
              type = "key_value_parser";
              id = "parse-message";
              parse_from = "body.MESSAGE";
            }
            {
              type = "retain";
              id = "keep-list";
              fields = map (key: "attributes.${key}") devloop.batchEventKeys;
            }
            {
              type = "remove";
              id = "drop-body";
              field = "body";
            }
          ];
          nixbotEvalOperators = [
            {
              type = "json_parser";
              id = "parse-message";
              parse_from = "body.MESSAGE";
            }
            {
              type = "retain";
              id = "keep-list";
              fields = map (key: "attributes.${key}") devloop.evalRunKeys;
            }
            {
              type = "remove";
              id = "drop-body";
              field = "body";
            }
          ];
          # Configuration mutants: name -> { unit (without .service);
          # module }. Each is rendered as a drop-in of the unit's ExecStart
          # under the container's extendModules. Task 4 (design D11): one
          # collector mutant per D11 row whose change is the collector's
          # configuration.
          unitMutants = {
            # C1: an attribute query that omits cached = true rows.
            omitCached = {
              unit = "opentelemetry-collector";
              module =
                { lib, ... }:
                {
                  services.opentelemetry-collector.settings.receivers."sqlquery/ci_attribute".queries = lib.mkForce [
                    (queryElement "ci_attribute" (
                      replaceOnce "omitCached" "WHERE " "WHERE NOT cached AND " devloop.queries.ci_attribute
                    ))
                  ];
                };
            };
            # C2: a build query that omits rows with a null pr_number.
            omitNullPr = {
              unit = "opentelemetry-collector";
              module =
                { lib, ... }:
                {
                  services.opentelemetry-collector.settings.receivers."sqlquery/ci_build".queries = lib.mkForce [
                    (queryElement "ci_build" (
                      replaceOnce "omitNullPr" "WHERE " "WHERE pr_number IS NOT NULL AND " devloop.queries.ci_build
                    ))
                  ];
                };
            };
            # C3: the gitea-mq receiver without key_value_parser.
            noKeyValueParser = {
              unit = "opentelemetry-collector";
              module =
                { lib, ... }:
                {
                  services.opentelemetry-collector.settings.receivers."journald/gitea-mq".operators = lib.mkForce (
                    lib.drop 1 journaldOperators
                  );
                };
            };
            # C8: the nixbot-eval receiver without json_parser, so no
            # record carries build_id or ts and the pipeline stores none.
            noJsonParser = {
              unit = "opentelemetry-collector";
              module =
                { lib, ... }:
                {
                  services.opentelemetry-collector.settings.receivers."journald/nixbot-eval".operators = lib.mkForce (
                    lib.drop 1 nixbotEvalOperators
                  );
                };
            };
            # C6: file_log/deploy-record reading another path.
            deployRecordOtherPath = {
              unit = "opentelemetry-collector";
              module =
                { lib, ... }:
                {
                  services.opentelemetry-collector.settings.receivers."file_log/deploy-record".include = lib.mkForce [
                    "/var/log/deploy-record-other.jsonl"
                  ];
                };
            };
          };

          # The devloop tables no source in this container feeds, so
          # firstStart checks their columns and awaits no row. Each names the
          # test case that proves its rows instead.
          unfedTables = {
            login_event = {
              reason = "its rows are logins a host's own sshd accepts, and this container runs none";
              provenBy = "case loginRecord of vmTests.x86_64-linux.fleet-ingress";
            };
            commit_title = {
              reason = "commit-title-record on stibnite writes its rows";
              provenBy = "vmTests.x86_64-linux.record-files";
            };
            deploy_request = {
              reason = "the fleet deployer's host sends its rows";
              provenBy = "vmTests.x86_64-linux.record-files";
            };
            export = {
              reason = "export-record makes its rows from nixbot's logs and clone, which this container does not have";
              provenBy = "vmTests.x86_64-linux.record-files";
            };
          }
          // lib.genAttrs self.lib.fleetRecords.tables (_: {
            reason = "fleet-records makes its rows from other tables, and this container does not run it";
            provenBy = "vmTests.x86_64-linux.record-files";
          });
          fedTables = tables: lib.attrNames (removeAttrs tables (lib.attrNames unfedTables));
          # The tables whose place contradicts the collector's configuration:
          # awaited without a receiver, or listed as unfed with one. The
          # `-out` pipelines, which every table has, are the ingress's.
          misplacedTables =
            tables: pipelines:
            let
              received = table: (pipelines."logs/devloop-${table}".receivers or [ ]) != [ ];
            in
            lib.filter (table: !received table) (fedTables tables)
            ++ lib.filter (table: !(tables ? ${table}) || received table) (lib.attrNames unfedTables);

          # `deploy` as release-record-rehearsal made it, in a writable copy.
          releaseFixture = self'.checks.release-record-rehearsal;
          deployRepository = "/run/devloop-ingest/deploy.git";

          firstStart = ''
            start_all()
            store.wait_for_unit("multi-user.target")
            for table, proof in config()["unfedTables"].items():
                print(f"firstStart: no row awaited in {table}: {proof['reason']}; proven by {proof['provenBy']}")
            for table in config()["fedTables"]:
                retry(
                    lambda _last, t=table: _count(t) > 0 and _sent(t) > 0,
                    timeout=dt.timedelta(minutes=5),
                )
                failed = send_failed(table)
                assert failed == 0, (table, failed)
                print(f"ok: firstStart: otlp_http/devloop_{table} sent {_sent(table)}, send_failed 0")
            type_names = {
                "int64": "Int64",
                "double": "Float64",
                "string": "String",
                "boolean": "Boolean",
                "timestamp": "TimestampMicrosecond",
            }
            for table, spec in config()["tables"].items():
                desc = gsql(f'DESC TABLE "{table}"')
                got = [(row[0], row[1], row[5]) for row in desc]
                want = [
                    (
                        column["name"],
                        type_names[column["type"]],
                        "TIMESTAMP" if column["name"] == spec["timeIndex"]
                        else "TAG" if column["name"] in spec["primaryKey"]
                        else "FIELD",
                    )
                    for column in spec["columns"]
                ]
                assert got == want, (table, got, want)
                print(f"ok: firstStart: DESC TABLE {table} equals the allow-list")
            print("ok: firstStart")
          '';

          # firstStart left the rows of release-record's run at boot, over
          # two releases under an unsigned head; then the second release is
          # the head, and the unit runs once more.
          releaseRecord = ''
            HEAD_EXPR = json.loads(${
              builtins.toJSON (
                builtins.toJSON
                  (lib.findFirst (r: r.alert == "DeployHeadUnverified")
                    (throw "devloop-ingest: no DeployHeadUnverified rule")
                    (self.lib.fleetAlertRules { inherit lib; }).rules
                  ).expr
              )
            })
            DEPLOY = json.loads(store.succeed("cat ${releaseFixture}/commits.json"))


            def commit_time(hour):
                return int(dt.datetime(2026, 12, 1, hour, tzinfo=dt.timezone.utc).timestamp()) * 1000000


            RELEASES = [
                [DEPLOY["first"], DEPLOY["firstMain"], 1, commit_time(4)],
                [DEPLOY["second"], DEPLOY["secondMain"], 2, commit_time(5)],
            ]
            wait_rows("release", 2)
            got = gsql('SELECT "release", "commit", "position", "ts" FROM "release" ORDER BY "position"')
            assert got == RELEASES, got
            got = gsql('SELECT "head", "unreleased", "unreleased_since" FROM "deploy_head"')
            assert got == [[DEPLOY["head"], 2, commit_time(3)]], got
            got = gsql(HEAD_EXPR)
            print(f"DeployHeadUnverified over an unsigned head: {got}", flush=True)
            assert [row[0] for row in got] == [DEPLOY["head"]], got
            old = "r.sha IS NULL"
            assert old in HEAD_EXPR, "mutant neverFires found nothing to replace"
            assert gsql(HEAD_EXPR.replace(old, "r.sha <> h.head")) == [], "mutant neverFires fired"
            print("mutant neverFires rejected: no row for the unsigned head", flush=True)
            store.succeed(
                "runuser -u release-record -- ${lib.getExe pkgs.git} -C ${deployRepository} "
                f"update-ref refs/heads/deploy {DEPLOY['second']}",
                "systemctl start release-record.service",
            )
            wait_rows("deploy_head", 2)
            assert gsql(HEAD_EXPR) == [], gsql(HEAD_EXPR)
            assert _count("release") == 2, "the second run stored a release again"
            print("ok: releaseRecord", flush=True)
          '';

          noAutoCreate = ''
            reset_devloop()
            admin_sql('DROP TABLE "ci_build"')
            collector_restart()
            retry(lambda _last: send_failed("ci_build") > 0, timeout=dt.timedelta(minutes=5))
            tables = [row[0] for row in gsql("SHOW TABLES")]
            assert "ci_build" not in tables, tables
            for table in ("ci_attribute", "batch_event"):
                retry(lambda _last, t=table: _sent(t) > 0, timeout=dt.timedelta(minutes=5))
                assert send_failed(table) == 0, (table, send_failed(table))
            print(
                "mutant noAutoCreate rejected: otlp_http/devloop_ci_build send_failed "
                f"{send_failed('ci_build')} when the schema job's tables lack ci_build, and no table was created"
            )
            reset_devloop()
            collector_restart()
            retry(lambda _last: _sent("ci_build") > 0, timeout=dt.timedelta(minutes=5))
            assert send_failed("ci_build") == 0, send_failed("ci_build")
            print("ok: noAutoCreate")
          '';

          overlap = ''
            reset_devloop()
            collector_restart()
            wait_rows("ci_attribute", int(psql("SELECT count(*) FROM build_attributes").strip()))
            nixbot_rows(
                "INSERT INTO builds (id, project_id, number, commit_sha, branch, pr_number, status, created_at, started_at, finished_at, eval_completed) "
                "OVERRIDING SYSTEM VALUE VALUES (9101, 1, 9101, 'c000000000000000000000000000000000009101', 'pr/9101', 9101, 'succeeded', now() - interval '3 minutes', now() - interval '2 minutes', now(), true); "
                "INSERT INTO build_attributes (build_id, attr, system, status, cached, started_at, finished_at) VALUES "
                "(9101, 'checks.x86_64-linux.overlap-a', 'x86_64-linux', 'succeeded', false, now() - interval '1 minute', now()), "
                "(9101, 'checks.x86_64-linux.overlap-b', 'x86_64-linux', 'succeeded', false, now() - interval '1 minute', now()), "
                "(9101, 'checks.x86_64-linux.overlap-c', 'x86_64-linux', 'skipped_local', true, NULL, now())"
            )
            # The counters are read once the new rows are stored, so idle
            # re-reads of the cursor's tie before the insert cannot meet the
            # bound; every later poll re-reads the three attribute rows and
            # the build row while they are under 5 min old (design D6), so
            # two more polls send at least 6 and 2 more records.
            retry(
                lambda _last: gsql('SELECT count(*) FROM "ci_attribute" WHERE "build_id" = 9101') == [[3]]
                and gsql('SELECT count(*) FROM "ci_build" WHERE "build_id" = 9101') == [[1]],
                timeout=dt.timedelta(minutes=3),
            )
            attributes_before = _sent("ci_attribute")
            builds_before = _sent("ci_build")
            retry(
                lambda _last: _sent("ci_attribute") >= attributes_before + 6
                and _sent("ci_build") >= builds_before + 2,
                timeout=dt.timedelta(minutes=4),
            )
            for table in ("ci_attribute", "ci_build"):
                rows, distinct = key_counts(table)
                assert rows == distinct, (table, rows, distinct)
            assert gsql('SELECT count(*) FROM "ci_attribute" WHERE "build_id" = 9101') == [[3]]
            assert gsql('SELECT count(*) FROM "ci_build" WHERE "build_id" = 9101') == [[1]]
            print(
                f"ok: overlap: ci_attribute sent {_sent('ci_attribute') - attributes_before} and ci_build "
                f"{_sent('ci_build') - builds_before} records after the rows were stored; one row per key"
            )
            print("ok: overlap")
          '';

          tableShape = ''
            pattern = re.compile(r'msg="(batch (formed|built|landed|bisecting|done))"')
            want = {}
            for line in store.succeed("cat /etc/devloop-ingest/gitea-mq-lines.txt").splitlines():
                match = pattern.search(line)
                if match:
                    want[match.group(1)] = want.get(match.group(1), 0) + 1
            printed = int(store.succeed(
                "journalctl -u gitea-mq.service -o cat | grep -cE 'msg=\"batch (formed|built|landed|bisecting|done)\"'"
            ).strip())
            assert printed == sum(want.values()), (printed, want)
            wait_rows("batch_event", sum(want.values()))
            got = {row[0]: row[1] for row in gsql('SELECT "msg", count(*) FROM "batch_event" GROUP BY "msg"')}
            assert got == want, (got, want)
            reconcile_line = 'msg="batch reconcile build failed"'
            assert reconcile_line in store.succeed("cat /etc/devloop-ingest/gitea-mq-lines.txt"), reconcile_line
            assert int(store.succeed(f"journalctl -u gitea-mq.service -o cat | grep -cF '{reconcile_line}'").strip()) >= 1
            assert gsql("SELECT count(*) FROM \"batch_event\" WHERE \"msg\" = 'batch reconcile build failed'") == [[0]]
            assert gsql("SELECT \"members\" FROM \"batch_event\" WHERE \"batch\" = 3 AND \"msg\" = 'batch formed'") == [[1]]
            assert gsql("SELECT \"flaky\", \"ejected\" FROM \"batch_event\" WHERE \"batch\" = 2 AND \"msg\" = 'batch done'") == [[True, 2]]
            print(f"ok: tableShape: batch_event per msg {got}; the reconcile line is not stored")
            # The receiver's journalctl reads every retained boot: under
            # --follow, systemd 261 otherwise reads only the current one.
            argv = store.succeed("pgrep -a journalctl").splitlines()
            assert any("--boot=all" in line.split() and "gitea-mq.service" in line.split() for line in argv), argv
            print("ok: tableShape: the receiver's journalctl runs with --boot=all")

            # The CI rows as stored against nixbot's source rows, read by
            # psql; abandoned against the fixture's intent.
            retry(
                lambda _last: gsql('SELECT count(*) FROM "ci_attribute" WHERE "build_id" IN (9001, 9002)') == [[4]],
                timeout=dt.timedelta(minutes=4),
            )
            source = []
            for line in psql(
                "SELECT a.build_id, a.attr, a.status, a.cached, coalesce(a.outputs ->> 'out', '''), "
                "(extract(epoch FROM a.finished_at) * 1000000)::bigint, coalesce(b.pr_number::text, ''') "
                "FROM build_attributes a JOIN builds b ON b.id = a.build_id "
                "WHERE a.build_id IN (9001, 9002) ORDER BY a.build_id, a.attr"
            ).splitlines():
                build, attr, status, cached, out, finished, pr = line.split("|")
                source.append([int(build), attr, status, cached == "t", out or None, int(finished), int(pr) if pr else None])
            stored = gsql(
                'SELECT "build_id", "attr", "status", "cached", "outputs_out", "finished_at", "pr_number", "abandoned" '
                'FROM "ci_attribute" WHERE "build_id" IN (9001, 9002) ORDER BY "build_id", "attr"'
            )
            assert [row[:7] for row in stored] == source, (stored, source)
            abandoned = {row[1]: row[7] for row in stored}
            assert abandoned == {
                "checks.x86_64-linux.abandoned": True,
                "checks.x86_64-linux.broken": False,
                "checks.x86_64-linux.pass": False,
                "checks.x86_64-linux.cached": False,
            }, abandoned
            broken = gsql("SELECT * FROM \"ci_attribute\" WHERE \"attr\" = 'checks.x86_64-linux.broken'")
            assert not any("builder for broken failed" in str(value) for value in broken[0]), broken
            print("ok: tableShape: ci_attribute equals nixbot's rows, abandoned only for the marker, no error text")

            # eval_run: the stand-in's `evaluation finished` records as
            # stored, field for field, the absent cgroup fields as nulls, and
            # none of its `starting evaluation` lines.
            fixture = len([l for l in store.succeed("cat /etc/devloop-ingest/nixbot-eval-lines.txt").splitlines() if l.strip()])
            printed = int(store.succeed(
                "journalctl -u nixbot.service -o cat | grep -cF '\"msg\": \"evaluation finished\"'"
            ).strip())
            assert printed == fixture, (printed, fixture)
            wait_rows("eval_run", fixture)
            stored = gsql(
                'SELECT "build_id", "evaluator", "evaluator_version", "workers", "max_memory_mib", '
                '"memory_max_bytes", "memory_peak_bytes", "oom_kill", "wall_ms", "user_ms", "system_ms", '
                '"budget_kills", "worker_kills", "exit_status" FROM "eval_run" ORDER BY "ts"'
            )
            assert stored == [
                [9001, "nix-eval-jobs", "2.35.4", 6, 3072, 22548578304, 17134026752, 0, 148700, 430090, 118750, 0, 0, 0],
                [9002, "iets", "0.2.0", 6, 3072, 22548578304, 21474836480, 1, 45520, 142240, 75720, 0, 0, 1],
                [9002, "nix-eval-jobs", "2.35.4", 6, 3072, None, None, None, 150010, None, None, 2, 1, 0],
            ], stored
            argv = store.succeed("pgrep -a journalctl").splitlines()
            assert any("--boot=all" in line.split() and "nixbot.service" in line.split() for line in argv), argv
            print(f"ok: tableShape: eval_run holds the {fixture} evaluation records field for field, no starting line")
            print("ok: tableShape")
          '';

          switch = ''

            def record_lines():
                text = store.succeed(f"cat {DEPLOY_RECORD} 2>/dev/null || true")
                return [json.loads(line) for line in text.splitlines() if line.strip()]

            original = store.succeed("readlink -f /run/current-system").strip()
            variant = store.succeed("readlink -f /etc/devloop-ingest/variant-system").strip()
            before = record_lines()
            print(
                "limitation: the nspawn container's systems carry no switch-to-configuration; "
                f"running {variant}/activate, which sets systemConfig={variant} (design D16)"
            )
            store.succeed(f"{variant}/activate")
            added = record_lines()[len(before):]
            assert len(added) == 1, added
            line = added[0]
            # generation is absent here: the container has no system profile.
            assert set(line) - {"generation"} == {"host", "kind", "closure", "previous_closure", "ts"}, line
            assert line["host"] == "store" and line["kind"] == "activation", line
            assert line["closure"] == variant, (line, variant)
            assert line["previous_closure"] == original, (line, original)
            assert re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z", line["ts"]), line
            print(f"ok: switch: one line, closure {variant}, previous_closure {original}")

            # Back to the original system at once: deploy-record-append gives
            # the second record a later ts, so it keeps its own (host, ts) key.
            store.succeed(f"{original}/activate")
            lines = record_lines()
            assert lines[-1]["closure"] == original and lines[-1]["previous_closure"] == variant, lines[-1]
            assert lines[-1]["ts"] > lines[-2]["ts"], lines[-2:]
            wait_rows("deploy_record", len(lines))
            stored = gsql('SELECT "closure", "previous_closure", "kind" FROM "deploy_record" WHERE "host" = \'store\' ORDER BY "ts"')
            assert stored[-2:] == [[variant, original, "activation"], [original, variant, "activation"]], stored
            print("ok: switch: both records reached deploy_record")

            # One line of each kind through the helper within one second,
            # most of them in one millisecond, and a line written before kind
            # existed, which the pipeline stores as an activation.
            store.succeed(
                f"""printf '%s\\n' '{{"host":"store","closure":"/nix/store/old","ts":"2026-01-01T00:00:00Z"}}' >> {DEPLOY_RECORD}"""
            )
            kinds = [
                {"kind": "activation", "closure": "/nix/store/a", "previous_closure": "/nix/store/b", "generation": "42"},
                {"kind": "hold", "hold": "abcabcabcabc", "by": "op", "session": "s", "commit": "c1", "until": "2026-12-01T12:00:00.000Z"},
                {"kind": "release", "release": "abcabcabcabc", "by": "op"},
                {"kind": "converged", "converged": "d1", "commit": "c1", "closure": "/nix/store/a", "generation": "42"},
                {"kind": "converged", "converged": "d3", "commit": "c4", "closure": "/nix/store/a", "generation": "42", "activated": False},
                {"kind": "rejected", "rejected": "d2", "commit": "c2", "reason": "failed unit x"},
                {"kind": "waiting", "waiting": "needs-push", "commit": "c3"},
            ]
            store.succeed(" && ".join(
                f"deploy-record-append '{json.dumps({'host': 'store', **k})}'" for k in kinds
            ))
            lines = record_lines()
            added = lines[-len(kinds):]
            assert [line["kind"] for line in added] == [k["kind"] for k in kinds], added
            stamps = [line["ts"] for line in added]
            assert stamps == sorted(set(stamps)), stamps
            wait_rows("deploy_record", len(lines))
            fields = ["kind", "closure", "previous_closure", "generation", "commit", "hold", "release", "by", "session", "converged", "rejected", "reason", "waiting", "activated"]
            columns = ", ".join(f'"{f}"' for f in fields)
            rows = gsql(f'SELECT {columns}, "until" IS NOT NULL FROM "deploy_record" WHERE "host" = \'store\' ORDER BY "ts" DESC LIMIT {len(kinds)}')[::-1]
            expected = [[k.get(f) for f in fields] + ["until" in k] for k in kinds]
            assert rows == expected, (rows, expected)
            old = gsql('SELECT "kind", "closure" FROM "deploy_record" WHERE "closure" = \'/nix/store/old\' AND "host" = \'store\' ORDER BY "ts"')
            assert old == [["activation", "/nix/store/old"]], old
            print("ok: switch: the lines of every kind in one second reached deploy_record field for field; a line without kind is an activation")
            print("ok: switch")
          '';

          documentedQueries = ''
            reset_devloop()
            t0 = dt.datetime.fromtimestamp(int(store.succeed("date -u +%s").strip()) - 7200, dt.timezone.utc)

            def at(seconds):
                return (t0 + dt.timedelta(seconds=seconds)).strftime("%Y-%m-%dT%H:%M:%S.%fZ")

            admin_sql(
                'INSERT INTO "batch_event" ("batch", "msg", "members", "landed", "ejected", "builds", "flaky", "ts") VALUES '
                f"(9001, 'batch formed', 2, NULL, NULL, NULL, NULL, '{at(0)}'), "
                f"(9001, 'batch done', NULL, 2, 0, 1, false, '{at(600)}'), "
                f"(9002, 'batch formed', 3, NULL, NULL, NULL, NULL, '{at(60)}'), "
                f"(9002, 'batch landed', NULL, NULL, NULL, NULL, NULL, '{at(600)}'), "
                f"(9002, 'batch done', NULL, 1, 2, 2, true, '{at(1860)}'), "
                f"(9003, 'batch formed', 1, NULL, NULL, NULL, NULL, '{at(120)}')"
            )
            builds = [
                f"({601 + k}, '{at(0)}', '{at(60 * k)}', '{at(60 * k + 60)}', 'succeeded', 7, 'pr/7')"
                for k in range(11)
            ]
            builds.append(f"(612, '{at(0)}', '{at(9999)}', '{at(10059)}', 'succeeded', NULL, 'main')")
            builds.append(f"(613, '{at(0)}', NULL, '{at(30)}', 'cancelled', 7, 'pr/7')")
            # Build 605 restarted: nixbot keeps created_at and resets the
            # start, so the rerun row waits 5000 s and must not count.
            builds.append(f"(605, '{at(0)}', '{at(5000)}', '{at(5060)}', 'succeeded', 7, 'pr/7')")
            admin_sql(
                'INSERT INTO "ci_build" ("build_id", "created_at", "started_at", "finished_at", "status", "pr_number", "branch") VALUES '
                + ", ".join(builds)
            )
            # Without pr_number on the build: 614, whose number a push to
            # main moved to merged_pr_number, and 616, building a queued
            # head, count; 615, a merge-queue batch build with a merged
            # number, does not.
            admin_sql(
                'INSERT INTO "ci_build" ("build_id", "created_at", "started_at", "finished_at", "status", "pr_number", "branch", "commit_sha", "merged_pr_number") VALUES '
                f"(614, '{at(0)}', '{at(660)}', '{at(720)}', 'succeeded', NULL, 'main', 'h614', 7), "
                f"(615, '{at(0)}', '{at(9000)}', '{at(9060)}', 'succeeded', NULL, 'gitea-mq/batch/9001', 'h615', 7), "
                f"(616, '{at(0)}', '{at(720)}', '{at(780)}', 'succeeded', NULL, 'main', 'h616', NULL)"
            )
            attributes = [
                (501, "a", "succeeded", False, False, "A"),
                (501, "b", "skipped_local", True, False, "B"),
                (502, "a", "failed", False, False, "C"),
                (503, "a", "failed", False, False, "D"),
                (504, "a", "succeeded", False, False, "D"),
                (505, "a", "ignored_failure", False, True, "E"),
                (505, "b", "succeeded", False, False, "F"),
                (506, "a", "dependency_failed", False, False, "G"),
                (507, "a", "ignored_failure", False, False, "H"),
                (509, "a", "failed_eval", False, False, None),
            ]
            admin_sql(
                'INSERT INTO "ci_attribute" ("build_id", "attr", "status", "cached", "abandoned", "drv_path", "finished_at") VALUES '
                + ", ".join(
                    f"({build}, 'checks.x86_64-linux.{attr}', '{status}', {str(cached).lower()}, {str(abandoned).lower()}, "
                    + (f"'/nix/store/0000000000000000000000000000000{drv}-{drv}.drv'" if drv else "NULL")
                    + f", '{at(3000 + build)}')"
                    for build, attr, status, cached, abandoned, drv in attributes
                )
            )
            admin_sql(
                'INSERT INTO "ci_attribute" ("build_id", "attr", "status", "cached", "abandoned", "drv_path", "pr_number", "commit_sha", "finished_at") VALUES '
                f"(614, 'checks.x86_64-linux.a', 'succeeded', false, false, '/nix/store/0000000000000000000000000000000I-I.drv', 7, 'h614', '{at(3614)}'), "
                f"(615, 'checks.x86_64-linux.a', 'succeeded', false, false, '/nix/store/0000000000000000000000000000000J-J.drv', 7, 'h615', '{at(3615)}'), "
                f"(616, 'checks.x86_64-linux.a', 'succeeded', false, false, '/nix/store/0000000000000000000000000000000K-K.drv', NULL, 'h616', '{at(3616)}')"
            )
            admin_sql(f"INSERT INTO \"mq_event\" (\"pr\", \"msg\", \"position\", \"head\", \"ts\") VALUES (7, 'enqueued PR', 1, 'h616', '{at(0)}')")

            # Within a relative 1e-6, as the delivery expectations are:
            # percentile_cont answers 712.8 as 712.79994.
            def close(a, b):
                return abs(a - b) <= 1e-6 * max(abs(a), abs(b), 1.0)

            questions = config()["questions"]
            formation = gsql(questions["formationToLand"])
            print(f"formationToLand: {formation}")
            assert [row[0] for row in formation] == [9001, 9002], formation
            assert close(formation[0][1], 600.0) and close(formation[1][1], 1800.0), formation
            wait = gsql(questions["queueWait"])
            print(f"queueWait: {wait}")
            assert gsql('SELECT count(*) FROM "ci_build" WHERE "build_id" = 605') == [[2]]
            assert len(wait) == 1 and wait[0][3] == 13, wait
            assert close(wait[0][0], 360.0) and close(wait[0][1], 648.0) and close(wait[0][2], 712.8), wait
            print("ok: documentedQueries: queueWait counts build 605's first attempt only, not its 5000 s rerun, and the pull-request lane's unnumbered builds 614 and 616 but not merge-queue build 615")
            outcome = gsql(questions["buildOutcome"])
            print(f"buildOutcome: {outcome}")
            assert outcome == [
                [501, "passed"], [502, "failed"], [503, "passed"], [504, "passed"], [505, "passed"],
                [506, "failed"], [507, "failed"], [509, "failed"], [614, "passed"], [615, "passed"], [616, "passed"],
            ], outcome
            print("ok: documentedQueries: each of the three questions returns its fixture answer")
            reset_devloop()
            collector_restart()
            print("ok: documentedQueries")
          '';

          # Task 4 (tasks.md 4.6; design D11, D16): devloop-reconcile, as
          # its unit runs, passes on the unmutated collection after the
          # overlap re-reads, with an attribute restarted and with it
          # finished again after the window, and with a restarted build
          # that dropped a finished attribute (S2 review F3), and fails
          # naming its clause for each of D11's eight mutants and for C8's
          # two (CAM-111: a receiver without json_parser, a stored record
          # deleted). Every leg starts from the day's journal emptied of
          # earlier stub lines, the tables and cursors reset, one deploy
          # record and the stubs' lines, so the window holds only that leg's
          # events.
          reconcile = ''
            import datetime
            import re  # noqa: F811 -- helpers.py imports it, and firstStart before this case does not use it
            import time

            CURRENT_SYSTEM = "${currentSystemLink}"
            DAY_CONF = "/run/systemd/system/devloop-reconcile.service.d/zz-day.conf"
            STUB_LINES = "/run/devloop-ingest/gitea-mq-lines"
            FIXTURE_LINES = "/etc/devloop-ingest/gitea-mq-lines.txt"
            EMPTY_LINES = "/etc/devloop-ingest/gitea-mq-empty.txt"
            REAL_RECORD = "/etc/devloop-ingest/deploy-record"
            SWAPPED_RECORD = "/etc/devloop-ingest/mutants/snippet-swaps-closures"
            BATCH = "msg=\"batch (formed|built|landed|bisecting|done)\""
            QUEUE = "msg=\"(enqueued PR|pr batched|pr dequeued)\""
            CLAUSES = [
                "C1 attributes",
                "C2 builds",
                "C3 batch-lines",
                "C4 batch-liveness",
                "C5 batch-fields",
                "C6 deploys",
                "C7 current-system",
                "C8 eval-runs",
                "C9 queue-events",
                "C10 alert-transitions",
            ]
            TABLES = ["ci_attribute", "ci_build", "batch_event", "deploy_record", "eval_run", "mq_event", "alert_event"]
            EVAL_FIXTURE = "/etc/devloop-ingest/nixbot-eval-lines.txt"
            EVALUATION = "\"msg\": \"evaluation finished\""
            VARS = config()["vars"]
            RESTARTED = "checks.x86_64-linux.reconcile-restarted"
            DROPPED = "checks.aarch64-linux.reconcile-dropped"


            # C7's wait prints this on stderr before each 10 s retry; the
            # verdict lines are the ten clause lines alone, C10 the last.
            WAITING = "devloop-reconcile: C7 current-system: waiting for "
            VERDICT = re.compile(r"^devloop-reconcile: C([1-9]|10) [a-z-]+: (ok$|FAIL )")
            WAITS = {"n": 0}


            def reconcile(day, during=None):
                store.succeed(
                    "mkdir -p /run/systemd/system/devloop-reconcile.service.d",
                    f"printf '[Service]\\nEnvironment=DEVLOOP_RECONCILE_DAY=%s\\n' {day} > {DAY_CONF}",
                    "systemctl daemon-reload",
                )
                if during is None:
                    store.execute("systemctl start devloop-reconcile.service")
                else:
                    store.succeed("systemctl start --no-block devloop-reconcile.service")
                    during()
                    store.wait_until_succeeds(
                        'test "$(systemctl show -P ActiveState devloop-reconcile.service)" != activating',
                        timeout=300,
                    )
                invocation = store.succeed("systemctl show -P InvocationID devloop-reconcile.service").strip()
                status = int(store.succeed("systemctl show -P ExecMainStatus devloop-reconcile.service").strip())
                journal = f"journalctl --no-pager -o cat _SYSTEMD_INVOCATION_ID={invocation}"
                if status in (0, 1):
                    store.wait_until_succeeds(f"{journal} | grep '^devloop-reconcile: C10 alert-transitions: [oF]' >/dev/null", timeout=60)
                output = store.succeed(journal).splitlines()
                lines = [l for l in output if VERDICT.match(l)]
                WAITS["n"] = sum(1 for l in output if l.startswith(WAITING))
                print(f"reconcile {day}: exit {status}, {WAITS['n']} C7 waits")
                for line in lines:
                    print(line)
                return status, lines


            def passes(stage, status, lines):
                assert status == 0, (stage, status, lines)
                assert lines == [f"devloop-reconcile: {clause}: ok" for clause in CLAUSES], (stage, lines)
                print(f"reconcile passes: {stage}")


            def rejected(name, expected, status, lines):
                fails = sorted(l.split(": ")[1] for l in lines if ": FAIL " in l)
                assert status == 1 and fails == sorted(expected), (name, expected, status, lines)
                print(f"mutant {name} rejected: " + " | ".join(l for l in lines if ": FAIL " in l))


            def only_missing(clause, table, count, lines):
                """The clause's FAIL detail names count keys missing from the
                table, as many as nixbot holds of the mutant's kind, and no
                unexplained key, so a query that failed outright reads otherwise."""
                detail = [l for l in lines if l.startswith(f"devloop-reconcile: {clause}: FAIL ")]
                assert len(detail) == 1 and re.fullmatch(
                    rf"devloop-reconcile: {clause}: FAIL missing from devloop\.{table}: {count} \(first: [^;]*\)",
                    detail[0],
                ), (clause, table, count, detail)
                print(f"ok: {clause} names the {count} keys missing from {table}")


            def in_day(column):
                return f"{column} >= '{DAY}T00:00:00Z' AND {column} < '{NEXT_DAY}T00:00:00Z'"


            def batch_lines(command):
                return int(store.succeed(f"{command} | grep -cE '{BATCH}' || true").strip())


            def queue_lines(command):
                return int(store.succeed(f"{command} | grep -cE '{QUEUE}' || true").strip())


            def activate(record, closure):
                # As activation does: the snippet, then the relink.
                store.succeed(f"{record} {closure}", f"ln -sfn {closure} {CURRENT_SYSTEM}")


            def fresh_leg(silent=False):
                store.succeed("systemctl stop gitea-mq.service")
                # Earlier stub lines would otherwise stay in the day (C3, C4).
                # The container cannot set the journal directory's setgid
                # bit (systemd-tmpfiles' fchmod is refused at boot), so the
                # file journald opens on rotation is root:root; chgrp gives
                # it the group the collector and the reconcile read through,
                # as tmpfiles' `z .../system.journal` line does at boot.
                store.succeed(
                    "journalctl --rotate",
                    "journalctl --vacuum-size=1",
                    "chgrp systemd-journal /var/log/journal/*/system.journal",
                )
                reset_devloop()
                stub = EMPTY_LINES if silent else FIXTURE_LINES
                store.succeed(
                    "mkdir -p /run/devloop-ingest",
                    f"ln -sfn {stub} {STUB_LINES}",
                    f"ln -sfn {X0} {CURRENT_SYSTEM}",
                )


            def start_sources(record=REAL_RECORD, silent=False, mutant=None):
                activate(record, X1)
                store.succeed("systemctl restart gitea-mq.service")
                want = 0 if silent else batch_lines(f"cat {FIXTURE_LINES}")
                retry(
                    lambda _last: batch_lines("journalctl --no-pager -o cat -u gitea-mq.service") == want,
                    timeout=datetime.timedelta(minutes=1),
                )
                # The stand-in nixbot prints its evaluation records on reload.
                store.succeed("systemctl reload nixbot.service")
                want_records = int(store.succeed(f"grep -c . {EVAL_FIXTURE}").strip())
                retry(
                    lambda _last: eval_lines("journalctl --no-pager -o cat -u nixbot.service") == want_records,
                    timeout=datetime.timedelta(minutes=1),
                )
                collector_restart(mutant)


            def eval_lines(command):
                return int(store.succeed(f"{command} | grep -cF '{EVALUATION}' || true").strip())


            def settle(touched=()):
                expected = {
                    "ci_attribute": int(psql("SELECT count(*) FROM build_attributes WHERE finished_at IS NOT NULL").strip()),
                    "ci_build": int(psql("SELECT count(*) FROM builds WHERE finished_at IS NOT NULL").strip()),
                    "batch_event": batch_lines(f"cat {FIXTURE_LINES}"),
                    "deploy_record": 1,
                    "eval_run": int(store.succeed(f"grep -c . {EVAL_FIXTURE}").strip()),
                    "mq_event": queue_lines(f"cat {FIXTURE_LINES}"),
                    "alert_event": int(store.succeed(f"grep -c . {ALERT_TRANSITIONS} || true").strip()),
                }
                for table in TABLES:
                    if table not in touched:
                        wait_rows(table, expected[table])
                        assert send_failed(table) == 0, (table, send_failed(table))
                if touched:
                    # Two further 60 s polls of the mutated receiver.
                    time.sleep(130)


            def one_day(guard):
                """Today's UTC date and the next, after sleeping into the next
                day when fewer than guard seconds of today remain."""
                to_midnight = int(store.succeed("echo $(( 86400 - $(date -u +%s) % 86400 ))").strip())
                if to_midnight < guard:
                    print(f"reconcile: {to_midnight} s before 00:00 UTC; waiting for the next day")
                    time.sleep(to_midnight + 60)
                day = utc_today()
                return day, (datetime.date.fromisoformat(day) + datetime.timedelta(days=1)).isoformat()


            # Clauses C1 to C8 run in one UTC day; the guard exceeds their
            # duration (the size comment's bound).
            DAY, NEXT_DAY = one_day(1620)
            X0 = store.succeed("readlink -f /run/current-system").strip()
            X1 = store.succeed("readlink -f /run/current-system/sw").strip()
            assert X0 != X1, (X0, X1)
            assert int(store.succeed(f"grep -cE 'msg=\"batch built\"' {FIXTURE_LINES}").strip()) > 0
            assert int(store.succeed(f"grep -cE 'msg=\"batch done\".* landed=.* ejected=.* builds=.* flaky=' {FIXTURE_LINES}").strip()) > 0

            with subtest("devloop-reconcile passes after the overlap re-reads and a restarted attribute"):
                fresh_leg()
                nixbot_rows(
                    "INSERT INTO builds (id, project_id, number, commit_sha, branch, pr_number, status, created_at, started_at, finished_at) "
                    "OVERRIDING SYSTEM VALUE VALUES "
                    "(9201, 1, 9201, 'c9201', 'pr-9201', 9201, 'succeeded', now() - interval '3 minutes', now() - interval '2 minutes', now()), "
                    "(9202, 1, 9202, 'c9202', 'gitea-mq/batch/9202', NULL, 'succeeded', now() - interval '3 minutes', now() - interval '2 minutes', now()), "
                    "(9203, 1, 9203, 'c9203', 'pr-9203', 9203, 'succeeded', now() - interval '3 minutes', now() - interval '2 minutes', now())"
                )
                nixbot_rows(
                    "INSERT INTO build_attributes (build_id, attr, system, status, cached, started_at, finished_at) VALUES "
                    "(9201, 'checks.x86_64-linux.reconcile-pass', 'x86_64-linux', 'succeeded', false, now() - interval '1 minute', now()), "
                    "(9201, 'checks.x86_64-linux.reconcile-cached', 'x86_64-linux', 'skipped_local', true, NULL, now()), "
                    f"(9202, '{RESTARTED}', 'x86_64-linux', 'succeeded', false, now() - interval '1 minute', now()), "
                    f"(9203, '{DROPPED}', 'aarch64-linux', 'succeeded', false, now() - interval '1 minute', now())"
                )
                start_sources()
                # A row younger than five minutes is re-read on every 60 s
                # poll (design D6), so 190 s gives each new row three reads.
                time.sleep(190)
                settle()
                for table in TABLES:
                    rows, keys = key_counts(table)
                    assert rows == keys, (table, rows, keys)
                passes("after the overlap re-reads", *reconcile(DAY))
                nixbot_rows(
                    "UPDATE build_attributes SET status = 'building', started_at = now(), finished_at = NULL "
                    f"WHERE build_id = 9202 AND attr = '{RESTARTED}'"
                )
                passes("an attribute restarted and not finished again", *reconcile(DAY))
                nixbot_rows(
                    f"UPDATE build_attributes SET status = 'succeeded', finished_at = '{NEXT_DAY}T00:30:00Z' "
                    f"WHERE build_id = 9202 AND attr = '{RESTARTED}'"
                )
                retry(
                    lambda _last: gsql(f"SELECT count(*) FROM ci_attribute WHERE \"attr\" = '{RESTARTED}'")[0][0] == 2,
                    timeout=datetime.timedelta(minutes=3),
                )
                passes("the attribute finished again after the window", *reconcile(DAY))
                assert WAITS["n"] == 0, WAITS

                # A restarted build deletes its attributes for systems it no
                # longer builds (Mic92/nixbot@d020013fa:nixbot/nixbot/rerun_exec.py:83-92),
                # finished ones included; its stored row is explained by the
                # build's current finished_at, null while it reruns (S2 review F3).
                nixbot_rows(
                    "UPDATE builds SET status = 'building', started_at = now(), finished_at = NULL WHERE id = 9203; "
                    f"DELETE FROM build_attributes WHERE build_id = 9203 AND attr = '{DROPPED}'"
                )
                assert gsql(f"SELECT count(*) FROM ci_attribute WHERE \"attr\" = '{DROPPED}'") == [[1]]
                passes("a restarted build dropped a finished attribute", *reconcile(DAY))

                # C7's wait: a deploy whose record is not yet shipped when
                # the run starts is shipped during the wait, and the run passes.
                store.succeed("systemctl stop opentelemetry-collector.service")
                activate(REAL_RECORD, X0)
                since = store.succeed("date +%s").strip()

                def ship_during_wait():
                    store.wait_until_succeeds(
                        f"journalctl --no-pager -o cat -u devloop-reconcile.service --since=@{since} | grep -F '{WAITING}' >/dev/null",
                        timeout=120,
                    )
                    store.succeed("systemctl start opentelemetry-collector.service")

                passes("a deploy record shipped during C7's wait", *reconcile(DAY, during=ship_during_wait))
                assert WAITS["n"] >= 1, WAITS

            with subtest("each of D11's mutants fails devloop-reconcile naming its clause"):
                # C1: an attribute query that omits cached = true rows.
                fresh_leg()
                start_sources(mutant="omitCached")
                settle(touched=["ci_attribute"])
                status, lines = reconcile(DAY)
                rejected("omitCached", ["C1 attributes"], status, lines)
                cached = int(psql(f"SELECT count(*) FROM build_attributes WHERE cached AND {in_day('finished_at')}").strip())
                only_missing("C1 attributes", "ci_attribute", cached, lines)

                # C1: ci_attribute in append mode keeps the overlap's re-reads.
                fresh_leg()
                admin_sql('DROP TABLE "ci_attribute"')
                admin_sql(store.succeed("cat /etc/devloop-ingest/mutants/append-mode-ci_attribute.sql"))
                start_sources()
                nixbot_rows(
                    "INSERT INTO build_attributes (build_id, attr, system, status, cached, finished_at) VALUES "
                    "(9201, 'checks.x86_64-linux.reconcile-append-1', 'x86_64-linux', 'succeeded', false, now()), "
                    "(9201, 'checks.x86_64-linux.reconcile-append-2', 'x86_64-linux', 'succeeded', false, now())"
                )
                retry(
                    lambda _last: key_counts("ci_attribute")[0] > key_counts("ci_attribute")[1],
                    timeout=datetime.timedelta(minutes=4),
                )
                settle(touched=["ci_attribute"])
                rejected("appendModeAttribute", ["C1 attributes"], *reconcile(DAY))

                # C2: a build query that omits rows with a null pr_number.
                fresh_leg()
                start_sources(mutant="omitNullPr")
                settle(touched=["ci_build"])
                status, lines = reconcile(DAY)
                rejected("omitNullPr", ["C2 builds"], status, lines)
                no_pr = int(psql(f"SELECT count(*) FROM builds WHERE pr_number IS NULL AND {in_day('finished_at')}").strip())
                only_missing("C2 builds", "ci_build", no_pr, lines)

                # C3: no key_value_parser, so no row carries msg, and none is batch built.
                fresh_leg()
                start_sources(mutant="noKeyValueParser")
                settle(touched=["batch_event"])
                rejected("noKeyValueParser", ["C3 batch-lines", "C4 batch-liveness"], *reconcile(DAY))

                # C4: a stub gitea-mq printing nothing while batch builds exist.
                batch_builds = int(psql(
                    "SELECT count(*) FROM builds WHERE starts_with(branch, 'gitea-mq/batch/') "
                    f"AND finished_at >= '{DAY}T00:00:00Z' AND finished_at < '{NEXT_DAY}T00:00:00Z'"
                ).strip())
                assert batch_builds > 0, batch_builds
                fresh_leg(silent=True)
                start_sources(silent=True)
                settle(touched=["batch_event", "mq_event"])
                rejected("silentStub", ["C4 batch-liveness"], *reconcile(DAY))

                # C5: a devloop_batch_event pipeline that drops flaky.
                fresh_leg()
                store.succeed(
                    f"curl -sSf --netrc-file {VARS}/admin.netrc -X POST "
                    "'http://127.0.0.1:4000/v1/pipelines/devloop_batch_event?db=devloop' "
                    "-F file=@/etc/devloop-ingest/mutants/pipeline-without-flaky.yaml"
                )
                start_sources()
                settle()
                rejected("pipelineWithoutFlaky", ["C5 batch-fields"], *reconcile(DAY))

                # C6: file_log/deploy-record reading another path; C7 then has
                # no row, waits because the file's last line names the current
                # system, and fails.
                fresh_leg()
                start_sources(mutant="deployRecordOtherPath")
                settle(touched=["deploy_record"])
                rejected("deployRecordOtherPath", ["C6 deploys", "C7 current-system"], *reconcile(DAY))
                assert WAITS["n"] >= 1, WAITS

                # C7: a snippet writing the previous closure as closure; the
                # file's last line then names another system, so no wait.
                fresh_leg()
                start_sources(record=SWAPPED_RECORD)
                settle()
                rejected("snippetSwapsClosures", ["C7 current-system"], *reconcile(DAY))
                assert WAITS["n"] == 0, WAITS

                # C8: the nixbot-eval receiver without json_parser, so no
                # evaluation record reaches eval_run.
                fresh_leg()
                start_sources(mutant="noJsonParser")
                settle(touched=["eval_run"])
                status, lines = reconcile(DAY)
                rejected("noJsonParser", ["C8 eval-runs"], status, lines)
                fixture_records = int(store.succeed(f"grep -c . {EVAL_FIXTURE}").strip())
                only_missing("C8 eval-runs", "eval_run", fixture_records, lines)

                # C8: an evaluation record lost between the journal and the store.
                fresh_leg()
                start_sources()
                settle()
                admin_sql('DELETE FROM "eval_run" WHERE "build_id" = 9001')
                assert gsql('SELECT count(*) FROM "eval_run" WHERE "build_id" = 9001') == [[0]]
                status, lines = reconcile(DAY)
                rejected("droppedEvalRow", ["C8 eval-runs"], status, lines)
                only_missing("C8 eval-runs", "eval_run", 1, lines)

            with subtest("C9 and C10 fail devloop-reconcile naming their clause"):
                assert utc_today() == DAY, (DAY, utc_today())
                # The leg runs in a UTC day of its own, after its own guard,
                # which exceeds the leg's duration.
                DAY, NEXT_DAY = one_day(420)
                # The stub's day holds the golden queue records; the
                # transition file a fired and a resolved line of the day,
                # and the same of an alert without labels, whose instance is
                # empty and which has no host.
                fresh_leg()
                start_sources()
                now = int(store.succeed("date -u +%s").strip())
                def stamp(s):
                    return datetime.datetime.fromtimestamp(s, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

                fired = {"rule": "HostMemoryPressure", "instance": "host_name=store", "host": "store", "severity": "warning", "state": "fired", "ts": stamp(now - 60)}
                resolved = dict(fired, state="resolved", fired_at=stamp(now - 60), ts=stamp(now - 30))
                unlabelled = [
                    {k: v for k, v in dict(t, rule="WeeklyPipelineTest", instance="", severity="info").items() if k != "host"}
                    for t in (fired, resolved)
                ]
                lines = "\n".join(map(json.dumps, [fired, resolved, *unlabelled]))
                store.succeed(f"cat >> {ALERT_TRANSITIONS} <<'EOF'\n{lines}\nEOF")
                settle()
                assert queue_lines(f"cat {FIXTURE_LINES}") > 0
                passes("the queue records and four alert transitions, two of an alert without labels", *reconcile(DAY))

                # C9: a dequeue's reason rewritten in the store, then the row deleted.
                dequeued = "\"pr\" = 4712 AND \"msg\" = 'pr dequeued'"
                [[stored_ts]] = gsql(f'SELECT CAST("ts" AS BIGINT) FROM "mq_event" WHERE {dequeued}')
                admin_sql(
                    'INSERT INTO "mq_event" ("pr", "msg", "batch", "reason", "ts") '
                    f"VALUES (4712, 'pr dequeued', 1019, 'closed', to_timestamp_micros({stored_ts}))"
                )
                assert gsql(f'SELECT "reason" FROM "mq_event" WHERE {dequeued}') == [["closed"]]
                rejected("rewrittenReason", ["C9 queue-events"], *reconcile(DAY))
                admin_sql(f'DELETE FROM "mq_event" WHERE {dequeued}')
                assert gsql(f'SELECT count(*) FROM "mq_event" WHERE {dequeued}') == [[0]]
                rejected("droppedQueueRow", ["C9 queue-events"], *reconcile(DAY))
                admin_sql(
                    'INSERT INTO "mq_event" ("pr", "msg", "batch", "reason", "ts") '
                    f"VALUES (4712, 'pr dequeued', 1019, 'merged', to_timestamp_micros({stored_ts}))"
                )
                passes("the dequeue row restored", *reconcile(DAY))

                # C10: a transition appended while the collector is stopped.
                store.succeed("systemctl stop opentelemetry-collector.service")
                unshipped = dict(fired, rule="HostOOMKill", severity="critical", ts=stamp(now))
                store.succeed(f"cat >> {ALERT_TRANSITIONS} <<'EOF'\n{json.dumps(unshipped)}\nEOF")
                rejected("unshippedTransition", ["C10 alert-transitions"], *reconcile(DAY))
                store.succeed("systemctl start opentelemetry-collector.service")

            store.succeed(
                f"rm -f {DAY_CONF}",
                "systemctl daemon-reload",
                f"ln -sfn {FIXTURE_LINES} {STUB_LINES}",
                "systemctl restart gitea-mq.service",
            )
            reset_devloop()
            collector_restart()
            assert utc_today() == DAY, (DAY, utc_today())
            print("ok: reconcile")
          '';

          # The burn rule as fleet-alert's evaluator sends it (design D1,
          # D16); the hosts' notified units shape only SystemdUnitFailed.
          burnAlertRule =
            lib.findFirst (r: r.alert == "PullRequestQueueWaitBurn")
              (throw "devloop-ingest: no PullRequestQueueWaitBurn rule")
              (self.lib.fleetAlertRules { inherit lib; }).rules;
          burnRule = ''
            import datetime

            BURN_EXPR = json.loads(${builtins.toJSON (builtins.toJSON burnAlertRule.expr)})
            BURN_DB = ${builtins.toJSON burnAlertRule.database}
            assert ${builtins.toJSON burnAlertRule.language} == "sql", "PullRequestQueueWaitBurn is not an SQL rule"
            assert BURN_DB == "devloop", BURN_DB

            # ci_build holds exactly the rows each load writes as admin.
            reset_devloop()
            BURN_NOW = int(store.succeed("date -u +%s").strip())


            def burn_time(epoch):
                return datetime.datetime.fromtimestamp(epoch, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


            def burn_row(build_id, pr_number, wait_minutes, finished_hours_ago=2):
                """A build finished finished_hours_ago h ago, started 5 min before,
                created wait_minutes before it started; None never started."""
                finished = BURN_NOW - finished_hours_ago * 3600
                if wait_minutes is None:
                    created, started, status = finished - 600, "NULL", "cancelled"
                else:
                    started_at = finished - 300
                    created = started_at - wait_minutes * 60
                    started, status = "'" + burn_time(started_at) + "'", "success"
                pr = "NULL" if pr_number is None else str(pr_number)
                branch = "main" if pr_number is None else f"pr-{pr_number}"
                return (
                    f"({build_id}, '{burn_time(created)}', {started}, '{burn_time(finished)}', "
                    f"1000, '{status}', {pr}, '{branch}')"
                )


            def burn_prs(first, slow, fast):
                """slow pull-request builds that waited 90 min, then fast ones that waited 45,
                close enough to the hour that a 30 min threshold counts them as slow."""
                return [burn_row(first + i, 100 + first + i, 90) for i in range(slow)] + [
                    burn_row(first + slow + i, 100 + first + slow + i, 45) for i in range(fast)
                ]


            def burn_restarted(build_id, pr_number):
                """A pull-request build restarted after a fast first attempt: nixbot's
                restart keeps created_at and resets started_at and finished_at
                (Mic92/nixbot@d020013fa nixbot/nixbot/db_gen/maintenance.py:96-123),
                so the second row's wait is over an hour."""
                created = BURN_NOW - 4 * 3600
                branch = f"pr-{pr_number}"
                return [
                    f"({build_id}, '{burn_time(created)}', '{burn_time(created + 600)}', "
                    f"'{burn_time(created + 900)}', 1000, 'failure', {pr_number}, '{branch}')",
                    f"({build_id}, '{burn_time(created)}', '{burn_time(created + 5400)}', "
                    f"'{burn_time(created + 5700)}', 1000, 'success', {pr_number}, '{branch}')",
                ]


            def burn_load(rows):
                admin_sql('TRUNCATE TABLE "ci_build"', db=BURN_DB)
                admin_sql(
                    'INSERT INTO "ci_build" ("build_id", "created_at", "started_at", "finished_at", '
                    '"eval_duration_ms", "status", "pr_number", "branch") VALUES ' + ", ".join(rows),
                    db=BURN_DB,
                )
                stored = gsql('SELECT count(*) FROM "ci_build"', db=BURN_DB)
                assert stored == [[len(rows)]], (stored, len(rows))


            def burn_mutant(name, old, new):
                assert old in BURN_EXPR, f"mutant {name} found nothing to replace"
                return BURN_EXPR.replace(old, new)


            BURN_MUTANTS = {
                "noPullRequestFilter": burn_mutant("noPullRequestFilter", "c.pr_number IS NOT NULL AND ", ""),
                "noStartedFilter": burn_mutant("noStartedFilter", "c.started_at IS NOT NULL AND ", ""),
                "minimumNine": burn_mutant("minimumNine", "count(*) >= 10", "count(*) >= 9"),
                "noWindow": burn_mutant("noWindow", " AND c.finished_at >= now() - INTERVAL '24 hours'", ""),
                "shareAtLeastATenth": burn_mutant("shareAtLeastATenth", "* 10 > count(*)", "* 10 >= count(*)"),
                "everyAttempt": burn_mutant("everyAttempt", " AND c.finished_at = f.first_finished", ""),
                "thresholdHalfHour": burn_mutant("thresholdHalfHour", "INTERVAL '1 hour'", "INTERVAL '30 minutes'"),
            }


            def burn_mutants_reject(load, names):
                for name in names:
                    got = gsql(BURN_MUTANTS[name], db=BURN_DB)
                    assert len(got) == 1, f"mutant {name} accepted on {load}: {got}"
                    print(f"mutant {name} rejected: {load} gave {got}", flush=True)


            # 10 pull-request builds of which 2 waited over an hour: one row, 0.2,
            # in a column named value, which the evaluator requires.
            burn_load(burn_prs(1, 2, 8))
            rows = gsql(BURN_EXPR, db=BURN_DB)
            print(f"load 1: 10 builds, 2 waited over an hour: {rows}", flush=True)
            assert len(rows) == 1 and abs(rows[0][0] - 0.2) < 1e-9, rows
            named = gsql(f'SELECT "value" FROM ({BURN_EXPR}) AS burn', db=BURN_DB)
            assert named == rows, (named, rows)

            # 9 of which 2 did, beside a slow build with no pull request and a
            # pull-request build that never started: no row.
            burn_load(burn_prs(11, 2, 7) + [burn_row(20, None, 90), burn_row(21, 121, None)])
            rows = gsql(BURN_EXPR, db=BURN_DB)
            print(f"load 2: 9 builds, 2 waited over an hour: {rows}", flush=True)
            assert rows == [], rows
            burn_mutants_reject("load 2", ["noPullRequestFilter", "noStartedFilter", "minimumNine"])

            # 10 of which 1 did, the tenth a build restarted after a fast first
            # attempt whose second attempt waited over an hour, beside a slow
            # pull-request build that finished 25 h ago: no row.
            burn_load(burn_prs(31, 1, 8) + burn_restarted(40, 140) + [burn_row(50, 150, 90, finished_hours_ago=25)])
            rows = gsql(BURN_EXPR, db=BURN_DB)
            print(f"load 3: 10 builds, 1 waited over an hour, 1 restarted: {rows}", flush=True)
            assert rows == [], rows
            burn_mutants_reject("load 3", ["noWindow", "shareAtLeastATenth", "everyAttempt", "thresholdHalfHour"])

            # Leave the store as every earlier case does: tables reset and the
            # collector running.
            reset_devloop()
            collector_restart()
            print("ok: burnRule", flush=True)
          '';

          # CAM-111 6.1's detector as fleet-alert's evaluator sends it,
          # over eval_run and ci_build rows written as admin, the fields as
          # nixbot-evaluation-record.patch and devloop-collection.nix's
          # ci_build query write them. Each row's build_id names its case;
          # the exit statuses are the rule comment's. An evaluation is
          # judged by the first ci_build row of its build that finished at
          # or after it: a build nixbot settled as cancelled is not judged,
          # nor is one with no such row yet.
          ietsAlertRule =
            lib.findFirst (r: r.alert == "IetsEvaluationUnhealthy")
              (throw "devloop-ingest: no IetsEvaluationUnhealthy rule")
              (self.lib.fleetAlertRules { inherit lib; }).rules;
          ietsHealthRule = ''
            import datetime  # noqa: F811 -- burnRule's import precedes it, unused at module level

            IETS_EXPR = json.loads(${builtins.toJSON (builtins.toJSON ietsAlertRule.expr)})
            IETS_DB = ${builtins.toJSON ietsAlertRule.database}
            assert ${builtins.toJSON ietsAlertRule.language} == "sql", "IetsEvaluationUnhealthy is not an SQL rule"
            assert IETS_DB == "devloop", IETS_DB

            # eval_run and ci_build hold exactly the rows written below.
            reset_devloop()
            IETS_NOW = int(store.succeed("date -u +%s").strip())


            def iets_time(hours_ago):
                ts = datetime.datetime.fromtimestamp(IETS_NOW - hours_ago * 3600, datetime.timezone.utc)
                return ts.strftime('%Y-%m-%dT%H:%M:%SZ')


            def iets_row(build_id, exit_status, worker_kills=0, oom_kill=0, budget_kills=0, evaluator="iets", hours_ago=1):
                oom = "NULL" if oom_kill is None else str(oom_kill)
                return (
                    f"({build_id}, '{iets_time(hours_ago)}', '{evaluator}', '0.2.0', 5, 3072, "
                    f"23068672000, 17179869184, {oom}, 40000, {budget_kills}, {worker_kills}, {exit_status})"
                )


            def settled_row(build_id, status, hours_ago=1):
                """The build's ci_build row, finished one minute after an
                evaluation hours_ago h ago."""
                finished = iets_time(hours_ago - 1 / 60)
                return f"({build_id}, '{finished}', '{finished}', '{finished}', 40000, '{status}', NULL, 'main')"


            ROWS = [
                iets_row(1, 0),  # healthy
                iets_row(2, 0),  # attribute errors: reported per attribute, exit 0
                iets_row(3, 0, oom_kill=None),  # healthy, no evaluation cgroup
                iets_row(4, 0, worker_kills=1),
                iets_row(5, 0, oom_kill=1),
                iets_row(6, 0, budget_kills=1),
                iets_row(7, 1),  # crash: a lost worker or a reported error
                iets_row(8, 137),  # SIGKILL inside bwrap
                iets_row(9, -9),  # nixbot's timeout, lock wait included
                iets_row(10, 1, evaluator="nix-eval-jobs"),  # the stock evaluator
                iets_row(11, 1, hours_ago=13),  # outside the window
                iets_row(12, -9),  # nixbot killed it because the build was cancelled
                iets_row(13, -9),  # its build not yet settled
                iets_row(14, -9, hours_ago=3),  # cancelled, then rerun under the same build_id
                iets_row(14, 1, hours_ago=2),  # the rerun's evaluator failed
                iets_row(15, 1, hours_ago=3),  # the evaluator failed
                iets_row(15, -9, hours_ago=2),  # its rerun was cancelled
            ]
            BUILDS = [
                settled_row(1, "succeeded"),
                settled_row(2, "succeeded"),
                settled_row(3, "succeeded"),
                settled_row(4, "succeeded"),
                settled_row(5, "failed"),
                settled_row(6, "succeeded"),
                settled_row(7, "failed"),
                settled_row(8, "failed"),
                settled_row(9, "failed"),
                settled_row(10, "failed"),
                settled_row(11, "failed", hours_ago=13),
                settled_row(12, "cancelled"),
                settled_row(14, "cancelled", hours_ago=3),
                settled_row(14, "failed", hours_ago=2),
                settled_row(15, "failed", hours_ago=3),
                settled_row(15, "cancelled", hours_ago=2),
            ]
            FIRING = [4, 5, 6, 7, 8, 9, 14, 15]
            admin_sql(
                'INSERT INTO "eval_run" ("build_id", "ts", "evaluator", "evaluator_version", "workers", '
                '"max_memory_mib", "memory_max_bytes", "memory_peak_bytes", "oom_kill", "wall_ms", '
                '"budget_kills", "worker_kills", "exit_status") VALUES ' + ", ".join(ROWS),
                db=IETS_DB,
            )
            admin_sql(
                'INSERT INTO "ci_build" ("build_id", "created_at", "started_at", "finished_at", '
                '"eval_duration_ms", "status", "pr_number", "branch") VALUES ' + ", ".join(BUILDS),
                db=IETS_DB,
            )
            stored = gsql('SELECT count(*) FROM "eval_run"', db=IETS_DB)
            assert stored == [[len(ROWS)]], (stored, len(ROWS))
            stored = gsql('SELECT count(*) FROM "ci_build"', db=IETS_DB)
            assert stored == [[len(BUILDS)]], (stored, len(BUILDS))


            def iets_fired(expr):
                return sorted(row[0] for row in gsql(expr, db=IETS_DB))


            def iets_mutant(name, old, new):
                assert old in IETS_EXPR, f"mutant {name} found nothing to replace"
                return IETS_EXPR.replace(old, new)


            # One row per unhealthy evaluation, its value column the exit
            # status, which the evaluator requires: 14's is its rerun's
            # failure, 15's its own failure, never the cancelled run's -9.
            fired = iets_fired(IETS_EXPR)
            print(f"IetsEvaluationUnhealthy fires for builds {fired}", flush=True)
            assert fired == FIRING, (fired, FIRING)
            values = gsql(f'SELECT "build_id", "value" FROM ({IETS_EXPR}) AS unhealthy ORDER BY "build_id"', db=IETS_DB)
            assert values == [[4, 0], [5, 0], [6, 0], [7, 1], [8, 137], [9, -9], [14, 1], [15, 1]], values

            IETS_MUTANTS = {
                "attributeErrorsFire": iets_mutant("attributeErrorsFire", "exit_status <> 0", "exit_status >= 0"),
                "ignoresWorkerKills": iets_mutant("ignoresWorkerKills", "worker_kills > 0 OR ", ""),
                # A cancelled build's evaluation judged: 12 and 14's first run fire.
                "cancelledJudged": iets_mutant("cancelledJudged", " AND status <> 'cancelled'", ""),
                # Any later settlement of the build, not its first: 14's
                # cancelled run is judged by its rerun's failure.
                "anySettlement": iets_mutant("anySettlement", "settlement = 1 AND ", ""),
            }
            for name, expr in IETS_MUTANTS.items():
                got = iets_fired(expr)
                assert got != FIRING, f"mutant {name} accepted: {got}"
                print(f"mutant {name} rejected: fires for builds {got}", flush=True)

            reset_devloop()
            collector_restart()
            print("ok: ietsHealthRule", flush=True)
          '';

          # RuntimeTestCostDrift and EnormousTestStale as fleet-alert's
          # evaluator sends them (declare-test-size-classes design D10, D11,
          # G7, G8), the stale rule rendered over fixture enormous tests,
          # against records written to the weekly run's result file and
          # shipped by the collector through file_log/runtime-test-result, as
          # pyrite ships them. Each fixture test isolates one clause, so each
          # mutant below changes the answer.
          runtimeAlertRules =
            (self.lib.fleetAlertRules {
              inherit lib;
              enormousTests = [
                "fx-failing"
                "fx-fresh"
                "fx-never"
                "fx-stale"
                "fx-still"
              ];
            }).rules;
          runtimeRule =
            alert:
            lib.findFirst (r: r.alert == alert) (throw "devloop-ingest: no ${alert} rule") runtimeAlertRules;
          runtimeRules = ''
            import datetime  # noqa: F811 -- burnRule's import precedes it, unused at module level

            DRIFT_EXPR = json.loads(${builtins.toJSON (builtins.toJSON (runtimeRule "RuntimeTestCostDrift").expr)})
            STALE_EXPR = json.loads(${builtins.toJSON (builtins.toJSON (runtimeRule "EnormousTestStale").expr)})
            for alert, language, database in (
                ("RuntimeTestCostDrift", ${builtins.toJSON (runtimeRule "RuntimeTestCostDrift").language}, ${builtins.toJSON (runtimeRule "RuntimeTestCostDrift").database}),
                ("EnormousTestStale", ${builtins.toJSON (runtimeRule "EnormousTestStale").language}, ${builtins.toJSON (runtimeRule "EnormousTestStale").database}),
            ):
                assert language == "sql" and database == "devloop", (alert, language, database)
            COLUMNS = [column["name"] for column in config()["tables"]["runtime_test_result"]["columns"]]

            reset_devloop()
            NOW = int(store.succeed("date -u +%s").strip())
            RECORDS = []


            def record(test, outcome, seconds, days_ago, klass="medium", limit=300):
                """One result line as enormous-tests.service writes it."""
                finished = NOW - int(days_ago * 86400) - len(RECORDS)
                line = {
                    "host": "pyrite",
                    "test": test,
                    "revision": "fixture",
                    "drv_path": f"/nix/store/fixture-{test}.drv",
                    "class": klass,
                    "limit_s": limit,
                    "outcome": outcome,
                    "script_ms": None if seconds is None else int(round(seconds * 1000)),
                    "build_ms": None,
                    "available_mib": 9088,
                    "zfs_cache_mib": 1636,
                    "needed_mib": 10240,
                    "reason": "fixture" if outcome == "not_run" else None,
                    "finished_at": datetime.datetime.fromtimestamp(finished, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ"),
                }
                assert list(line) == COLUMNS, (list(line), COLUMNS)
                RECORDS.append(json.dumps(line))


            # The drift rule's fixtures. 5.1's acceptance tests, on their
            # 2026-11-24 measurements: two stable, silent ...
            record("tincr-mesh", "passed", 267.74, 1)
            record("tincr-mesh", "passed", 269.94, 8)
            record("devloop-ingest", "passed", 229.54, 1)
            record("devloop-ingest", "passed", 233.38, 8)
            # ... and fleet-ingress before its fix, its spread over its
            # margin, beside a present and a failed record, which are not runs.
            record("fleet-ingress", "present", None, 1)
            record("fleet-ingress", "failed", None, 2)
            record("fleet-ingress", "passed", 252.56, 3)
            record("fleet-ingress", "passed", 280.74, 4)
            record("fleet-ingress", "passed", 216.61, 5)
            record("fleet-ingress", "timed_out", 300, 6)
            # A median grown by 40 s against a 30 s threshold: fires on growth.
            for day in (1, 2, 3):
                record("fx-grown", "passed", 140, day)
            for day in (4, 5, 6, 7, 8):
                record("fx-grown", "passed", 100, day)
            # A spread only with its timed-out run: fires.
            record("fx-timeout", "passed", 200, 1)
            record("fx-timeout", "passed", 205, 2)
            record("fx-timeout", "timed_out", 300, 3)
            # A spread only in runs over 180 days old: silent.
            record("fx-old", "passed", 100, 181)
            record("fx-old", "passed", 290, 182)
            # A spread only outside the newest 8 runs: silent.
            for day in range(1, 9):
                record("fx-eight", "passed", 200, day)
            record("fx-eight", "passed", 50, 9)
            record("fx-eight", "passed", 50, 10)
            # Reclassified small at its newest run: 40 s as medium, then 55 s
            # as small; the small margin, 12.5 s, is under the 15 s spread.
            record("fx-reclassed", "passed", 55, 1, klass="small", limit=60)
            record("fx-reclassed", "passed", 40, 2)
            # The stale rule's fixtures, rendered as enormous but for
            # fx-not-enormous; one run each, so the drift rule ignores them.
            record("fx-stale", "passed", 1000, 9, klass="enormous", limit=3600)
            record("fx-fresh", "passed", 1000, 2, klass="enormous", limit=3600)
            record("fx-still", "present", None, 1, klass="enormous", limit=3600)
            record("fx-still", "passed", 1000, 20, klass="enormous", limit=3600)
            record("fx-failing", "failed", None, 1, klass="enormous", limit=3600)
            record("fx-failing", "passed", 1000, 9, klass="enormous", limit=3600)
            record("fx-not-enormous", "passed", 30, 30, klass="small", limit=60)
            record("fx-skipped", "not_run", None, 1, klass="large", limit=900)
            record("fx-skipped", "not_run", None, 8, klass="large", limit=900)
            record("fx-skipped", "passed", 500, 16, klass="large", limit=900)
            record("fx-skipped-twice", "not_run", None, 1, klass="large", limit=900)
            record("fx-skipped-twice", "passed", 500, 14, klass="large", limit=900)
            record("fx-new", "failed", None, 1, klass="large", limit=900)
            record("fx-new-saturday", "failed", None, 6.5, klass="large", limit=900)
            record("fx-new-second", "failed", None, 1, klass="large", limit=900)
            record("fx-new-second", "failed", None, 8, klass="large", limit=900)

            # The empty table first: the drift rule returns no row.
            collector_restart()
            empty = gsql(DRIFT_EXPR)
            assert empty == [], empty
            print("ok: runtimeRules: RuntimeTestCostDrift returns no row on an empty table", flush=True)
            store.succeed(f"cat >> {RUNTIME_RECORD} <<'EOF'\n" + "\n".join(RECORDS) + "\nEOF")
            stored = wait_rows("runtime_test_result", len(RECORDS))
            assert stored == len(RECORDS), (stored, len(RECORDS))
            assert send_failed("runtime_test_result") == 0, send_failed("runtime_test_result")
            print(f"ok: runtimeRules: {stored} result lines shipped into runtime_test_result", flush=True)


            def fired(expr):
                return sorted(row[0] for row in gsql(expr))


            def mutant(expr, name, old, new):
                assert old in expr, f"mutant {name} found nothing to replace"
                return expr.replace(old, new)


            DRIFT = ["fleet-ingress", "fx-grown", "fx-reclassed", "fx-timeout"]
            got = fired(DRIFT_EXPR)
            print(f"RuntimeTestCostDrift fires for {got}", flush=True)
            assert got == DRIFT, (got, DRIFT)
            rows = gsql(f'SELECT "test", "class", "value" FROM ({DRIFT_EXPR}) AS drift ORDER BY "test"')
            print(f"RuntimeTestCostDrift rows {rows}", flush=True)
            assert rows[0] == ["fleet-ingress", "medium", "median 266.7 s of 4 runs, spread 83.4 s, newest three 252.6 s against 300.0 s, limit 300 s"], rows[0]
            assert rows[2][1] == "small", rows[2]

            STALE = ["fx-failing", "fx-never", "fx-new-second", "fx-skipped", "fx-stale"]
            got = fired(STALE_EXPR)
            print(f"EnormousTestStale fires for {got}", flush=True)
            assert got == STALE, (got, STALE)

            MUTANTS = {
                # design G8
                "noSpreadArm": (DRIFT_EXPR, DRIFT, " OR (r.runs >= 2 AND r.limit_s - r.median_s < r.spread_s)", ""),
                "noGrowthArm": (DRIFT_EXPR, DRIFT, "(r.runs >= 6 AND r.newest_s - r.older_s > r.limit_s / 10.0) OR ", ""),
                "noTimeoutCount": (DRIFT_EXPR, DRIFT, "outcome IN ('passed', 'timed_out')", "outcome IN ('passed')"),
                "noWindow": (DRIFT_EXPR, DRIFT, " AND finished_at >= now() - INTERVAL '180 days'", ""),
                "noLastEight": (DRIFT_EXPR, DRIFT, " WHERE rn <= 8", ""),
                "largestLimit": (DRIFT_EXPR, DRIFT, "max(CASE WHEN rn = 1 THEN limit_s END)", "max(limit_s)"),
                # design G7
                "enormousStaleAt80Days": (STALE_EXPR, STALE, "INTERVAL '8 days'", "INTERVAL '80 days'"),
                "noPresent": (STALE_EXPR, STALE, "outcome IN ('passed', 'present')", "outcome = 'passed'"),
                "noAbsentArm": (STALE_EXPR, STALE, "LEFT JOIN", "JOIN"),
                "anyOutcome": (STALE_EXPR, STALE, " WHERE outcome IN ('passed', 'present')", ""),
                "newTestAtOnce": (STALE_EXPR, STALE, " AND r.first_seen < now() - INTERVAL '7 days'", ""),
                "newTestADayEarly": (STALE_EXPR, STALE, "INTERVAL '7 days'", "INTERVAL '6 days'"),
                "missedRunNamesAll": (STALE_EXPR, STALE, "r.last_seen >= now() - INTERVAL '8 days' AND ", ""),
                "oneSkipFires": (STALE_EXPR, STALE, "INTERVAL '15 days'", "INTERVAL '8 days'"),
            }
            for name, (expr, expected, old, new) in MUTANTS.items():
                got = fired(mutant(expr, name, old, new))
                assert got != expected, f"mutant {name} accepted: {got}"
                print(f"mutant {name} rejected: fires for {got}", flush=True)

            reset_devloop()
            collector_restart()
            print("ok: runtimeRules", flush=True)
          '';

          # ConvergenceBehind as fleet-alert's evaluator sends it, rendered
          # over fixture hosts, against rows written as admin. Each main
          # build is 60, 40, 5 or 3 h old and its output names its age and
          # host, so each fixture host isolates one clause. While only the
          # 60 h build is released no host is behind; with every build
          # released, exactly
          # cinnabar, fx-awake and fx-released fire, the rule rendered with
          # nothing enrolled returns no row, and each mutant changes the
          # answer.
          convergenceFixture = self.lib.nixbotBuilds.onlyIn "cameronraysmith/vanixiets" {
            hosts = [
              "fx-laptop"
              "fx-awake"
              "fx-asleep"
              "cinnabar"
              "fx-held"
              "fx-released"
              "fx-waiting"
              "fx-key"
              "fx-batch"
              "fx-observer"
            ];
            laptops = [
              "fx-laptop"
              "fx-awake"
              "fx-asleep"
            ];
            enrolled = convergenceFixture.hosts;
            observeOnly = [ "fx-observer" ];
          };
          convergenceExprOf =
            convergence:
            (lib.findFirst (r: r.alert == "ConvergenceBehind")
              (throw "devloop-ingest: no ConvergenceBehind rule")
              (self.lib.fleetAlertRules {
                inherit lib convergence;
                machineSystems = lib.genAttrs convergenceFixture.hosts (_: "x86_64-linux") // {
                  fx-laptop = "aarch64-darwin";
                };
              }).rules
            ).expr;
          convergenceDeployedRule =
            lib.findFirst (r: r.alert == "ConvergenceBehind")
              (throw "devloop-ingest: no ConvergenceBehind rule")
              (self.lib.fleetAlertRules { inherit lib; }).rules;
          convergenceRule = ''
            import datetime  # noqa: F811 -- burnRule's import precedes it, unused at module level

            CONVERGENCE_EXPR = json.loads(${builtins.toJSON (builtins.toJSON (convergenceExprOf convergenceFixture))})
            CONVERGENCE_NONE = json.loads(${
              builtins.toJSON (builtins.toJSON (convergenceExprOf (convergenceFixture // { enrolled = [ ]; })))
            })
            assert ${builtins.toJSON convergenceDeployedRule.language} == "sql", "ConvergenceBehind is not an SQL rule"
            assert ${builtins.toJSON convergenceDeployedRule.database} == "devloop", "ConvergenceBehind is not on devloop"

            # The case's tables hold no row the fixtures below would meet,
            # whatever case ran before it; fleet's logical table exists once
            # the collector has sent host memory.
            retry(
                lambda _last: _sql("regulator", "SELECT count(*) FROM system_memory_usage_bytes", "fleet")[0] == 200,
                timeout=datetime.timedelta(minutes=4),
            )
            NOW = int(store.succeed("date -u +%s").strip())


            def at(seconds_ago):
                return datetime.datetime.fromtimestamp(NOW - seconds_ago, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")


            HOUR = 3600
            AGES = (60, 40, 5, 3)
            COMMIT = {age: f"{age:02d}" * 20 for age in AGES}
            HOSTS = {
                "cinnabar": "checks.x86_64-linux.nixos-cinnabar",
                "fx-held": "checks.x86_64-linux.nixos-fx-held",
                "fx-released": "checks.x86_64-linux.nixos-fx-released",
                "fx-waiting": "checks.x86_64-linux.nixos-fx-waiting",
                "fx-key": "checks.x86_64-linux.nixos-fx-key",
                "fx-batch": "checks.x86_64-linux.nixos-fx-batch",
                "fx-laptop": "checks.aarch64-darwin.darwin-fx-laptop",
                "fx-awake": "checks.x86_64-linux.nixos-fx-awake",
                "fx-asleep": "checks.x86_64-linux.nixos-fx-asleep",
                "fx-observer": "checks.x86_64-linux.nixos-fx-observer",
            }


            def system(host, age):
                return f"/nix/store/{age:02d}-{host}"


            OWN = "cameronraysmith/vanixiets"
            BUILDS = {}
            OUTPUTS = []


            def build(number, commit, branch="main", status="succeeded", pr=None, project=OWN):
                BUILDS[number] = (commit, branch, project)
                return (
                    f"({number}, '{at(HOUR)}', '{at(HOUR)}', '{at(HOUR)}', '{status}', {'NULL' if pr is None else pr}, "
                    f"'{branch}', '{project}', '{commit}')"
                )


            def output(number, host, age, output_age=None, pr=None):
                commit, branch, project = BUILDS[number]
                attr = HOSTS[host]
                OUTPUTS.append(
                    f"({number}, '{attr}', '{attr.split('.')[1]}', 'succeeded', false, false, "
                    f"'{system(host, age if output_age is None else output_age)}', '{at(age * HOUR + 60)}', '{at(age * HOUR)}', "
                    f"'{commit}', '{branch}', {'NULL' if pr is None else pr}, '{project}')"
                )


            # main's commits: the 3 h one landed in a merge-queue batch, whose
            # branch its build keeps, and the 5 h one alone, by the push that
            # cleared its pull request's number from the build and not from
            # the attribute rows stored before.
            LANDED = {60: 5060, 40: 5040, 5: 5005, 3: 5003}
            # cinnabar's 40 h system built 3 h ago by builds that put nothing
            # on main: a pull request's, whose branch is its base, a branch's,
            # another project's and one cancelled inside a batch.
            builds = [
                build(LANDED[age], COMMIT[age], branch="gitea-mq/batch/1437" if age == 3 else "main") for age in AGES
            ] + [
                build(5101, "a1" * 20, pr=4820),
                build(5102, "a2" * 20, branch="effects-trial"),
                build(5103, "a3" * 20, project="sciexp/ironstar"),
                build(5104, "a4" * 20, branch="gitea-mq/batch/1436", status="cancelled"),
            ]
            admin_sql(
                'INSERT INTO "ci_build" ("build_id", "created_at", "started_at", "finished_at", "status", "pr_number", '
                '"branch", "project", "commit_sha") VALUES ' + ", ".join(builds)
            )
            for host in HOSTS:
                for age in AGES:
                    output(LANDED[age], host, age, pr=4819 if age == 5 else None)
            for number in (5101, 5102, 5103, 5104):
                output(number, "cinnabar", 3, output_age=40, pr=4820 if number == 5101 else None)
            admin_sql(
                'INSERT INTO "ci_attribute" ("build_id", "attr", "system", "status", "cached", "abandoned", "outputs_out", '
                '"started_at", "finished_at", "commit_sha", "branch", "pr_number", "project") VALUES ' + ", ".join(OUTPUTS)
            )

            RECORD = []


            def line(host, seconds_ago, kind, closure=None, commit=None, hold=None, release=None, until=None, waiting=None):
                def text(value):
                    return "NULL" if value is None else f"'{value}'"
                RECORD.append(
                    f"('{host}', '{kind}', {text(closure)}, {text(commit)}, {text(hold)}, {text(release)}, "
                    f"{text(None if until is None else at(-until))}, {text(waiting)}, {text('fixture' if kind in ('hold', 'release') else None)}, '{at(seconds_ago)}')"
                )


            for host in ("cinnabar", "fx-held", "fx-released", "fx-waiting", "fx-key"):
                line(host, 39 * HOUR, "activation", closure=system(host, 40))
            for host in ("fx-awake", "fx-asleep", "fx-observer"):
                line(host, 59 * HOUR, "activation", closure=system(host, 60))
            line("fx-laptop", 4 * HOUR, "activation", closure=system("fx-laptop", 5))
            # fx-batch runs the batch's build, newer than its target.
            line("fx-batch", 2 * HOUR, "activation", closure=system("fx-batch", 3))
            # cinnabar: a needs-push wait for the 40 h commit, before its
            # target, and a hold whose until has passed, carrying the 3 h
            # system it was about to activate.
            line("cinnabar", 30 * HOUR, "waiting", commit=COMMIT[40], waiting="needs-push")
            line("cinnabar", 2 * HOUR, "hold", closure=system("cinnabar", 3), commit=COMMIT[3], hold="req-old", until=-HOUR)
            line("fx-held", HOUR, "hold", commit=COMMIT[3], hold="req-held", until=20 * HOUR)
            line("fx-released", 2 * HOUR, "hold", commit=COMMIT[3], hold="req-released", until=20 * HOUR)
            line("fx-released", HOUR, "release", release="req-released")
            line("fx-waiting", int(4.5 * HOUR), "waiting", commit=COMMIT[5], waiting="needs-push")
            line("fx-key", int(4.5 * HOUR), "waiting", commit=COMMIT[5], waiting="machine-key")
            admin_sql(
                'INSERT INTO "deploy_record" ("host", "kind", "closure", "commit", "hold", "release", "until", "waiting", "by", "ts") VALUES '
                + ", ".join(RECORD)
            )

            # Reporting minutes: 26 h for fx-laptop and fx-awake, 2 h for
            # fx-asleep.
            MINUTES = [
                f"('{host}', 'used', 1.0, '{at(60 * minute + 30)}')"
                for host, count in (("fx-laptop", 1560), ("fx-awake", 1560), ("fx-asleep", 120))
                for minute in range(count)
            ]
            for start in range(0, len(MINUTES), 1000):
                admin_sql(
                    'INSERT INTO "system_memory_usage_bytes" ("host_name", "state", "greptime_value", "greptime_timestamp") VALUES '
                    + ", ".join(MINUTES[start:start + 1000]),
                    db="fleet",
                )
            stored = gsql("SELECT host_name, count(*) FROM system_memory_usage_bytes WHERE host_name LIKE 'fx-%' GROUP BY host_name ORDER BY host_name", db="fleet")
            assert stored == [["fx-asleep", 120], ["fx-awake", 1560], ["fx-laptop", 1560]], stored


            def fired(expr):
                return sorted(row[0] for row in gsql(expr))


            def released(*rows):
                """One release row per (position, the build's age, hours since it was signed)."""
                admin_sql(
                    'INSERT INTO "release" ("release", "commit", "position", "ts") VALUES '
                    + ", ".join(f"('{position:02d}{'ef' * 19}', '{COMMIT[age]}', {position}, '{at(int(hours * HOUR))}')" for position, age, hours in rows)
                )


            assert fired(CONVERGENCE_EXPR) == [], "a host is behind with nothing released"
            released((1, 60, 59))
            got = fired(CONVERGENCE_EXPR)
            assert got == [], f"built merges that await a release raised {got}"
            old = "releases AS (SELECT \"commit\", position, to_unixtime(ts) AS released FROM release)"
            assert old in CONVERGENCE_EXPR, "mutant anyBuildIsTarget found nothing to replace"
            got = fired(CONVERGENCE_EXPR.replace(old, 'releases AS (SELECT DISTINCT commit_sha AS "commit", built AS position, built AS released FROM builds)'))
            assert "cinnabar" in got, f"mutant anyBuildIsTarget accepted: {got}"
            print(f"mutant anyBuildIsTarget rejected: fires for {got}", flush=True)
            # Release 2 was signed by a clock over two days ahead of its time.
            released((2, 60, 4.5), (3, 40, 39), (4, 5, 4.9), (5, 3, 2.5))

            FIRING = ["cinnabar", "fx-awake", "fx-released"]
            got = fired(CONVERGENCE_EXPR)
            print(f"ConvergenceBehind fires for {got}", flush=True)
            assert got == FIRING, (got, FIRING)
            rows = sorted(gsql(CONVERGENCE_EXPR))
            print(f"ConvergenceBehind rows {rows}", flush=True)
            # The labels are host_name alone, beside the value column the
            # evaluator requires.
            assert all(len(row) == 2 for row in rows), rows
            assert rows[0] == [
                "cinnabar",
                f"it runs {system('cinnabar', 40)}; it should run main {COMMIT[5][:12]} or newer, released 4.9 h ago",
            ], rows[0]
            got = gsql(CONVERGENCE_NONE)
            assert got == [], got
            print("ok: convergenceRule: rendered with nothing enrolled, the rule returns no row", flush=True)


            def mutant(name, old, new):
                assert old in CONVERGENCE_EXPR, f"mutant {name} found nothing to replace"
                return CONVERGENCE_EXPR.replace(old, new)


            MUTANTS = {
                "noHoldArm": (" AND hd.host IS NULL", ""),
                "noHoldExpiry": (' AND o."until" > now()', ""),
                "noRelease": (' AND o."until" > now() AND r.host IS NULL', ' AND o."until" > now()'),
                "noWaitingArm": (" AND NOT coalesce(wt.position >= t.position, false)", ""),
                "keyWaitBehind": (" WHERE w.kind = 'waiting' GROUP BY", " WHERE w.kind = 'waiting' AND w.waiting = 'needs-push' GROUP BY"),
                "newestByClock": ("ORDER BY r.position DESC", "ORDER BY r.released DESC"),
                "waitingAnyCommit": ("wt.position >= t.position", "wt.position IS NOT NULL"),
                "anyClosureLine": ("d.closure IS NOT NULL AND d.kind IN ('activation', 'converged')", "d.closure IS NOT NULL"),
                "longerHolding": ("'checks.x86_64-linux.nixos-cinnabar', 14400", "'checks.x86_64-linux.nixos-cinnabar', 28800"),
                "laptopWallClock": (" WHERE NOT laptop UNION ALL SELECT host, attr, m AS cut FROM reported", ""),
                "noBranchFilter": ("(branch = 'main' OR branch LIKE 'gitea-mq/batch/%')", "true"),
                "mainBranchOnly": (" OR branch LIKE 'gitea-mq/batch/%'", ""),
                "pullRequestCounted": (" AND pr_number IS NULL", ""),
                "attributeNumberTrusted": (" AND outputs_out IS NOT NULL", " AND pr_number IS NULL AND outputs_out IS NOT NULL"),
                "cancelledCounted": (" AND status = 'succeeded'", ""),
                "noProjectFilter": ("project = 'cameronraysmith/vanixiets' AND ", ""),
            }
            for name, (old, new) in MUTANTS.items():
                got = fired(mutant(name, old, new))
                assert got != FIRING, f"mutant {name} accepted: {got}"
                print(f"mutant {name} rejected: fires for {got}", flush=True)

            reset_devloop()
            collector_restart()
            print("ok: convergenceRule", flush=True)
          '';

          # The queue records of the stub's boot lines, field for field
          # against the journal: the patch test's golden lines are stored and
          # the poller's `enqueued PR from api` is not.
          mqEvents = ''
            QUEUE = re.compile(r'msg="(enqueued PR|pr batched|pr dequeued)"')


            def kv(message, key):
                found = re.search(rf"(?:^| ){key}=(\S+)", message)
                return found.group(1) if found else None


            def number(message, key):
                value = kv(message, key)
                return None if value is None else int(value)


            fixture = [line for line in store.succeed("cat /etc/devloop-ingest/gitea-mq-lines.txt").splitlines() if QUEUE.search(line)]
            entries = [
                json.loads(line)
                for line in store.succeed("journalctl -u gitea-mq.service -o json --output-fields=MESSAGE --no-pager").splitlines()
            ]
            printed = [
                (entry["MESSAGE"], int(entry["__REALTIME_TIMESTAMP"]))
                for entry in entries
                if isinstance(entry.get("MESSAGE"), str) and QUEUE.search(entry["MESSAGE"])
            ]
            assert [message for message, _ in printed] == fixture, printed
            # The poller's line, which mq_event must not hold, is in the journal the receiver reads.
            assert any(
                'msg="enqueued PR from api"' in entry["MESSAGE"] for entry in entries if isinstance(entry.get("MESSAGE"), str)
            ), "the stub printed no `enqueued PR from api` line"
            wait_rows("mq_event", len(fixture))
            want = sorted(
                [number(m, "pr"), QUEUE.findall(m)[0], number(m, "position"), kv(m, "head"), number(m, "batch"), kv(m, "reason"), ts]
                for m, ts in printed
            )
            got = gsql('SELECT "pr", "msg", "position", "head", "batch", "reason", "ts" FROM "mq_event" ORDER BY "pr", "msg", "ts"')
            assert got == want, (got, want)
            assert [row[:6] for row in got] == [
                [4712, "enqueued PR", 1, "b85d0e837ea8b67b41005c637df41d06daba203e", None, None],
                [4712, "pr batched", None, None, 1019, None],
                [4712, "pr dequeued", None, None, 1019, "merged"],
                [4713, "pr dequeued", None, None, None, "closed"],
            ], got
            assert send_failed("mq_event") == 0, send_failed("mq_event")
            wait_rows("main_head", 2)
            got = gsql('SELECT "project", "commit_sha", "skip_ci", "ts" FROM "main_head" ORDER BY "project"')
            read_at = int(dt.datetime(2026, 10, 21, 10, 4, tzinfo=dt.timezone.utc).timestamp()) * 1000000
            assert got == [
                ["cameronraysmith/vanixiets", "b85d0e837ea8b67b41005c637df41d06daba203e", False, read_at + 250000],
                ["sciexp/orbifold", "c0ffee0000000000000000000000000000000000", True, read_at + 1000000],
            ], got
            print(f"ok: mqEvents: {len(got)} rows equal the journal's queue records; the poller's line is not stored")
          '';

          # Three lines appended to the transition file reach alert_event field
          # for field.
          alertEvents = ''
            now = int(store.succeed("date -u +%s").strip())


            def iso(s):
                return dt.datetime.fromtimestamp(s, dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


            fired = {"rule": "HostMemoryPressure", "instance": "host_name=store", "host": "store", "severity": "warning", "state": "fired", "ts": iso(now - 120)}
            fired |= {"audience": "person", "fired_at": iso(now - 120)}
            told = dict(fired, state="told", told_person_at=iso(now - 120), ts=iso(now - 119))
            resolved = dict(told, state="resolved", ts=iso(now - 60))
            lines = "\n".join(json.dumps(line) for line in (fired, told, resolved))
            store.succeed(f"cat >> {ALERT_TRANSITIONS} <<'EOF'\n{lines}\nEOF")
            since = f'"ts" >= to_timestamp({now - 120})'
            retry(
                lambda _last: gsql(f'SELECT count(*) FROM "alert_event" WHERE {since}') == [[3]],
                timeout=dt.timedelta(minutes=3),
            )
            got = gsql(f'SELECT "rule", "instance", "host", "severity", "state", "fired_at", "audience", "told_person_at", "ts" FROM "alert_event" WHERE {since} ORDER BY "ts"')
            want = [
                ["HostMemoryPressure", "host_name=store", "store", "warning", "fired", (now - 120) * 10**6, "person", None, (now - 120) * 10**6],
                ["HostMemoryPressure", "host_name=store", "store", "warning", "told", (now - 120) * 10**6, "person", (now - 120) * 10**6, (now - 119) * 10**6],
                ["HostMemoryPressure", "host_name=store", "store", "warning", "resolved", (now - 120) * 10**6, "person", (now - 120) * 10**6, (now - 60) * 10**6],
            ]
            assert got == want, (got, want)
            assert send_failed("alert_event") == 0, send_failed("alert_event")
            print("ok: alertEvents: a fired, a told and a resolved transition reach alert_event field for field")
          '';

          # Every stored build carries its nixbot project as owner/name, its
          # commit and the pull request a merge push took it over from.
          ciBuildProject = ''
            want = [
                [int(build), project, commit, int(merged) if merged else None]
                for build, project, commit, merged in (
                    line.split("|")
                    for line in psql(
                        "SELECT b.id, p.owner || '/' || p.name, b.commit_sha, coalesce(b.merged_pr_number::text, ''') "
                        "FROM builds b JOIN projects p ON p.id = b.project_id "
                        "WHERE b.finished_at IS NOT NULL ORDER BY b.id"
                    ).split()
                )
            ]
            assert want, want
            retry(
                lambda _last: gsql('SELECT DISTINCT "build_id", "project", "commit_sha", "merged_pr_number" FROM "ci_build" ORDER BY "build_id"') == want,
                timeout=dt.timedelta(minutes=3),
            )
            print(f"ok: ciBuildProject: ci_build carries each build's project, commit and merged pull request: {want}")
          '';

          # The delivery view's lead-time, attribution and change-failure
          # queries, read from the view file, by <panel>/<index>.
          delivery = lib.importJSON ../nixos/perses/resources/dashboard-delivery.json;
          viewQuery =
            key:
            let
              parts = lib.splitString "/" key;
            in
            (lib.elemAt delivery.spec.panels.${lib.head parts}.spec.queries (lib.toInt (lib.last parts)))
            .spec.plugin.spec.query;
          flowViewQueries = lib.genAttrs [
            "recent-changes/0"
            "lead-build-to-land/0"
            "lead-land-to-deploy/0"
            "change-failure-rate/0"
            "time-to-restore/0"
          ] viewQuery;

          # Those queries over rows the collector itself wrote: a batch
          # bisected into two landings, a pull request whose only build is
          # found through its queued head, attribution entries on four hosts
          # and alert transitions around their deploys; each compared with
          # rows named from the sources, and one mutant per join or predicate.
          flowQueries = ''
            FLOW_QUERIES = json.loads(${builtins.toJSON (builtins.toJSON flowViewQueries)})
            FLOW_LINES = "/etc/devloop-ingest/gitea-mq-flow-lines.txt"
            QUEUED = re.compile(r'msg="(enqueued PR|pr batched|pr dequeued|batch formed|batch built|batch bisecting|batch landed|batch done)"')
            L1 = "a101900000000000000000000000000000001019"
            L2 = "b101900000000000000000000000000000001019"
            store.succeed("systemctl stop gitea-mq.service")
            reset_devloop()
            store.succeed(
                "journalctl --rotate",
                "journalctl --vacuum-size=1",
                "chgrp systemd-journal /var/log/journal/*/system.journal",
            )
            # The vacuum leaves no line of the stub's earlier start.
            assert store.succeed("journalctl -q -u gitea-mq.service -o cat").strip() == ""
            store.succeed(
                f"ln -sfn {FLOW_LINES} /run/devloop-ingest/gitea-mq-lines",
            )
            whole = "date_trunc('second', now())"
            nixbot_rows(
                "INSERT INTO projects (id, forge, forge_repo_id, owner, name, default_branch, url) OVERRIDING SYSTEM VALUE "
                "VALUES (2, 'gitea', '2', 'cameronraysmith', 'vanixiets', 'main', 'https://gitea.example/cameronraysmith/vanixiets'); "
                "INSERT INTO builds (id, project_id, number, commit_sha, branch, pr_number, status, created_at, started_at, finished_at, eval_completed) "
                "OVERRIDING SYSTEM VALUE VALUES "
                f"(9301, 2, 9301, 'b85d0e837ea8b67b41005c637df41d06daba203e', 'main', NULL, 'succeeded', {whole} - interval '30 minutes', {whole} - interval '29 minutes', {whole} - interval '20 minutes', true), "
                f"(9302, 2, 9302, 'd471400000000000000000000000000000004714', 'pr/4714', 4714, 'succeeded', {whole} - interval '25 minutes', {whole} - interval '24 minutes', {whole} - interval '15 minutes', true); "
                "INSERT INTO build_attributes (build_id, attr, system, status, cached, started_at, finished_at) VALUES "
                f"(9301, 'checks.x86_64-linux.flow', 'x86_64-linux', 'succeeded', false, {whole} - interval '21 minutes', {whole} - interval '20 minutes'), "
                f"(9302, 'checks.x86_64-linux.flow', 'x86_64-linux', 'succeeded', false, {whole} - interval '16 minutes', {whole} - interval '15 minutes')"
            )
            created = {
                int(build): int(epoch) * 10**6
                for build, epoch in (
                    line.split("|")
                    for line in psql("SELECT id, extract(epoch FROM created_at)::bigint FROM builds WHERE id IN (9301, 9302)").split()
                )
            }
            store.succeed("systemctl restart gitea-mq.service")
            want_lines = [line for line in store.succeed(f"cat {FLOW_LINES}").splitlines() if QUEUED.search(line)]


            def journal():
                out = store.succeed("journalctl -u gitea-mq.service -o json --output-fields=MESSAGE --no-pager")
                return [
                    (entry["MESSAGE"], int(entry["__REALTIME_TIMESTAMP"]))
                    for entry in map(json.loads, out.splitlines())
                    if isinstance(entry.get("MESSAGE"), str) and QUEUED.search(entry["MESSAGE"])
                ]


            retry(lambda _last: len(journal()) == len(want_lines), timeout=dt.timedelta(minutes=1))
            printed = journal()
            assert [message for message, _ in printed] == want_lines, printed


            def printed_at(fragment):
                hits = [ts for message, ts in printed if fragment in message]
                assert len(hits) == 1, (fragment, hits)
                return hits[0]


            enqueued_4712 = printed_at('msg="enqueued PR" pr=4712')
            enqueued_4714 = printed_at('msg="enqueued PR" pr=4714')
            landed_1 = printed_at(f"sha={L1}")
            landed_2 = printed_at(f"sha={L2}")
            base = (landed_2 // 10**6 + 1) * 10**6


            def after(seconds):
                return base + seconds * 10**6


            def iso(us):
                return dt.datetime.fromtimestamp(us // 10**6, dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


            def hold(host, name, until):
                return {"host": host, "kind": "hold", "hold": name, "by": "flow", "commit": L2, "closure": f"/nix/store/flow-{host}", "until": iso(after(until)), "ts": iso(after(60))}


            def activation(host, closure, at):
                return {"host": host, "kind": "activation", "closure": f"/nix/store/flow-{closure}", "previous_closure": f"/nix/store/flow-{host}-0", "ts": iso(after(at))}


            # alpha deploys the second landing through its hold; delta
            # activates alpha's closure with no hold of its own; gamma's hold
            # is released and theta's expires before their activations.
            deploys = [
                hold("alpha", "H1", 3600),
                activation("alpha", "alpha", 120),
                activation("delta", "alpha", 130),
                hold("gamma", "H2", 3600),
                {"host": "gamma", "kind": "release", "release": "H2", "by": "flow", "ts": iso(after(90))},
                activation("gamma", "gamma", 120),
                hold("theta", "H3", 100),
                activation("theta", "theta", 150),
            ]
            # alpha's warning starts 30 min after its deploy and resolves 20
            # min later; theta's starts 2 h and 1 s after its deploy.
            alpha_alert = {"rule": "HostMemoryPressure", "instance": "host_name=alpha", "host": "alpha", "severity": "warning"}
            transitions = [
                dict(alpha_alert, state="fired", ts=iso(after(1920))),
                dict(alpha_alert, state="resolved", fired_at=iso(after(1920)), ts=iso(after(3120))),
                {"rule": "HostOOMKill", "instance": "host_name=theta", "host": "theta", "severity": "critical", "state": "fired", "ts": iso(after(7351))},
            ]
            store.succeed(
                f"cat >> {DEPLOY_RECORD} <<'EOF'\n" + "\n".join(map(json.dumps, deploys)) + "\nEOF",
                f"cat >> {ALERT_TRANSITIONS} <<'EOF'\n" + "\n".join(map(json.dumps, transitions)) + "\nEOF",
            )
            collector_restart()
            for table, rows in [("mq_event", 7), ("batch_event", 6), ("deploy_record", len(deploys)), ("alert_event", len(transitions))]:
                assert wait_rows(table, rows) == rows, (table, rows)
            retry(
                lambda _last: gsql('SELECT count(*) FROM "ci_build" WHERE "build_id" IN (9301, 9302)') == [[2]]
                and gsql('SELECT count(*) FROM "ci_attribute" WHERE "build_id" IN (9301, 9302)') == [[2]],
                timeout=dt.timedelta(minutes=3),
            )

            from_ms = (landed_1 // 10**6 - 3600) * 1000
            to_ms = from_ms + 86400 * 1000
            deployed = after(120)

            import zoneinfo


            def new_york(us):
                return dt.datetime.fromtimestamp(us // 10**6, zoneinfo.ZoneInfo("America/New_York")).strftime("%b %-d, %H:%M")


            def merged(pr, first_build, enqueued, landing, landed):
                """The row of a pull request that alpha alone took."""
                times = [new_york(t) for t in (first_build, enqueued, landed)]
                return [landed, 0, f"vanixiets #{pr}", *times, landing[:12], new_york(deployed), new_york(deployed), 1, to_ms]


            expected = {
                "recent-changes/0": [
                    merged(4714, created[9302], enqueued_4714, L2, landed_2),
                    merged(4712, created[9301], enqueued_4712, L1, landed_1),
                ],
                "lead-build-to-land/0": [[from_ms, ((landed_1 - created[9301]) + (landed_2 - created[9302])) / 7.2e9]],
                "lead-land-to-deploy/0": [[from_ms, ((deployed - landed_1) + (deployed - landed_2)) / 7.2e9]],
                "change-failure-rate/0": [[from_ms, 0.25]],
                "time-to-restore/0": [[from_ms, 1200 / 3600]],
            }


            def rows(text):
                return gsql(text.replace("$__from", str(from_ms)).replace("$__to", str(to_ms)))


            def same(got, want):
                def cell(a, b):
                    if isinstance(a, float) or isinstance(b, float):
                        return isinstance(a, (int, float)) and isinstance(b, (int, float)) and abs(a - b) <= 1e-6 * max(abs(a), abs(b), 1.0)
                    return a == b

                return len(got) == len(want) and all(len(g) == len(w) and all(cell(a, b) for a, b in zip(g, w)) for g, w in zip(got, want))


            for key, text in FLOW_QUERIES.items():
                got = rows(text)
                assert same(got, expected[key]), (key, got, expected[key])
                print(f"ok: flowQueries: {key} returns {got}")
            MUTANTS = {
                "oldestLanding": ("recent-changes/0", 'ORDER BY l."ts" DESC', 'ORDER BY l."ts" ASC'),
                "firstBuildNoHead": ("recent-changes/0", 'b."merged_pr_number", e."pr"))', 'b."merged_pr_number"))'),
                "attributionAnyHost": ("recent-changes/0", "h.\"host\" = a.\"host\" AND h.\"kind\" = 'hold'", "h.\"kind\" = 'hold'"),
                "attributionAfterRelease": ("recent-changes/0", 'x."ts" <= a."ts"', 'x."ts" < h."ts"'),
                "attributionAfterExpiry": ("recent-changes/0", ' AND a."ts" < h."until"', ""),
                "sameLandingOnly": ("recent-changes/0", 'l."ts" >= p."landed_at"', 'l."ts" = p."landed_at"'),
                "windowPlusOneSecond": ("change-failure-rate/0", "<= 7200000000", "<= 7201000000"),
            }
            for name, (key, old, new) in MUTANTS.items():
                assert old in FLOW_QUERIES[key], f"mutant {name} finds nothing to replace in {key}"
                got = rows(FLOW_QUERIES[key].replace(old, new))
                assert not same(got, expected[key]), f"mutant {name} accepted: {key} returns {got}"
                print(f"mutant {name} rejected: {key} returns {got}")
            store.succeed(
                "ln -sfn /etc/devloop-ingest/gitea-mq-lines.txt /run/devloop-ingest/gitea-mq-lines",
                "systemctl restart gitea-mq.service",
            )
            print("ok: flowQueries")
          '';

          cases = {
            inherit
              firstStart
              releaseRecord
              noAutoCreate
              overlap
              tableShape
              switch
              documentedQueries
              reconcile
              burnRule
              ietsHealthRule
              runtimeRules
              convergenceRule
              mqEvents
              alertEvents
              ciBuildProject
              flowQueries
              ;
          };
          # The named cases, each inside a subtest of its name.
          subtests =
            names:
            lib.concatMapStringsSep "\n" (
              name:
              "with subtest(${builtins.toJSON name}):\n"
              + lib.concatMapStringsSep "\n" (line: if line == "" then line else "    " + line) (
                lib.splitString "\n" cases.${name}
              )
            ) names;

          # The delivery collection path: the queue and alert receivers,
          # the build's project, and the view's queries over what they wrote.
          flowCases = [
            "firstStart"
            "mqEvents"
            "alertEvents"
            "ciBuildProject"
            "flowQueries"
          ];

          # The collection path, the documented queries and six SQL alert
          # rules: a large run.
          ingestCases = [
            "firstStart"
            "releaseRecord"
            "noAutoCreate"
            "overlap"
            "tableShape"
            "switch"
            "documentedQueries"
            "burnRule"
            "ietsHealthRule"
            "runtimeRules"
            "convergenceRule"
          ];
          # devloop-reconcile and its mutant legs, which wait out the
          # receiver's 60 s polls: an enormous run, weekly or on demand
          # after a run notice. firstStart is reconcile's precondition (the
          # store, its schema job and the collector up, each exporter's
          # first send done), not a second subject of the test.
          reconcileCases = [
            "firstStart"
            "reconcile"
          ];

          # One container definition and one helper file; the tests
          # differ only in their name and their cases.
          devloopIngest =
            name: caseNames:
            assert lib.assertMsg (reference.services.greptimedb.databases == databases)
              "devloop-ingest: magnetite does not declare flake.lib.otelCollectorSchema.databases: magnetite ${builtins.toJSON reference.services.greptimedb.databases}, flake data ${builtins.toJSON databases}";
            pkgs.testers.runNixOSTest {
              inherit name;
              requiredFeatures = {
                nixos-test = true;
                uid-range = true;
              };
              node.pkgs = lib.mkForce nodePkgs;
              containers.store =
                {
                  config,
                  extendModules,
                  pkgs,
                  ...
                }:
                let
                  # The deploy-record snippet as the reconcile case runs it,
                  # reading the previous closure from a scratch link that the
                  # case relinks after each run, as activation relinks
                  # /run/current-system after its snippets (design D9).
                  deployRecord = self.lib.deployRecordScript {
                    inherit pkgs;
                    hostName = config.networking.hostName;
                    currentSystem = currentSystemLink;
                  };
                  misplaced =
                    tables: misplacedTables tables config.services.opentelemetry-collector.settings.service.pipelines;
                  # C7's mutant: the same snippet's line with closure and
                  # previous_closure swapped, appended to the real file.
                  mutantLine = self.lib.deployRecordScript {
                    inherit pkgs;
                    hostName = config.networking.hostName;
                    file = "/run/devloop-ingest/mutant-line.jsonl";
                    currentSystem = currentSystemLink;
                  };
                  snippetSwapsClosures = pkgs.writeShellScript "deploy-record-swapped" ''
                    set -euo pipefail
                    rm -f /run/devloop-ingest/mutant-line.jsonl
                    ${mutantLine} "$1"
                    line=$(cat /run/devloop-ingest/mutant-line.jsonl)
                    swapped=$(printf '%s\n' "$line" | ${pkgs.gnused}/bin/sed -E 's/"closure":"([^"]*)","previous_closure":"([^"]*)"/"closure":"\2","previous_closure":"\1"/')
                    if [ "$swapped" = "$line" ]; then
                      echo "snippetSwapsClosures: nothing swapped in $line" >&2
                      exit 1
                    fi
                    printf '%s\n' "$swapped" >> /var/log/deploy-record.jsonl
                  '';
                in
                {
                  imports = [
                    self.modules.nixos.greptimedb
                    self.modules.nixos.otel-collector-agent
                    self.modules.nixos.otel-collector-ingress
                    self.modules.nixos.devloop-collection
                    self.modules.nixos.deploy-record
                    # Declares the option the agent's collation receiver reads
                    # on a host running PostgreSQL; hosts get it from `base`.
                    self.modules.nixos.postgresql-collation
                    # Marks the switch case's second system, so it does not
                    # build a variant of itself.
                    {
                      options.devloopIngest.isVariant = lib.mkOption {
                        type = lib.types.bool;
                        default = false;
                        internal = true;
                      };
                    }
                  ];
                  system.stateVersion = lib.trivial.release;
                  environment.systemPackages = [ pkgs.curl ];

                  # Task 4's mutants rebuild these lists; they must equal the
                  # configuration's when given the real values.
                  assertions = [
                    {
                      assertion =
                        let
                          receivers = config.services.opentelemetry-collector.settings.receivers;
                        in
                        receivers."sqlquery/ci_attribute".queries == [
                          (queryElement "ci_attribute" devloop.queries.ci_attribute)
                        ]
                        && receivers."sqlquery/ci_build".queries == [ (queryElement "ci_build" devloop.queries.ci_build) ]
                        && receivers."journald/gitea-mq".operators == journaldOperators
                        && receivers."journald/nixbot-eval".operators == nixbotEvalOperators;
                      message = "devloop-ingest: queryElement, journaldOperators or nixbotEvalOperators no longer rebuilds the collector's receiver lists, so a Task 4 mutant would change more than its clause";
                    }
                    {
                      assertion = misplaced schema.devloop.tables == [ ];
                      message = "devloop-ingest: ${builtins.toJSON (misplaced schema.devloop.tables)} must each either have a receiver in this container or be listed in unfedTables with the test that proves its rows, and not both";
                    }
                    {
                      assertion = lib.elem "mutant_event" (misplaced (schema.devloop.tables // { mutant_event = { }; }));
                      message = "devloop-ingest: mutant tableWithoutReceiver, a table added to the schema alone, was accepted";
                    }
                  ];

                  # The reconcile under test: devloop-collection's unit with
                  # the container's credential and the scratch current-system
                  # link; started by the case, never by its timer.
                  systemd.services.devloop-reconcile.serviceConfig = {
                    LoadCredential = [ "regulator-password:${vars}/regulator-password" ];
                    ExecStart = lib.mkForce (
                      lib.getExe (
                        self.lib.devloopReconcile pkgs {
                          psql = lib.getExe' config.services.postgresql.package "psql";
                          journalctl = lib.getExe' config.systemd.package "journalctl";
                          hostName = config.networking.hostName;
                          currentSystem = currentSystemLink;
                        }
                      )
                    );
                  };
                  systemd.timers.devloop-reconcile.wantedBy = lib.mkForce [ ];

                  services.greptimedb = {
                    inherit databases;
                  };

                  # magnetite's PostgreSQL; the stand-in nixbot.service applies
                  # the nixbot input's migrations, as nixbot's own start does,
                  # and devloop-pg-grants orders after it.
                  services.postgresql = {
                    enable = true;
                    inherit (reference.services.postgresql) package;
                    ensureDatabases = [ "nixbot" ];
                  };
                  systemd.services.nixbot = {
                    description = "Stand-in for nixbot: the input's migrations, the baseline rows and its evaluation records";
                    wantedBy = [ "multi-user.target" ];
                    after = [ "postgresql.target" ];
                    requires = [ "postgresql.target" ];
                    path = [
                      config.services.postgresql.package
                      pkgs.bash
                    ];
                    # The records are printed after the migrations and again at
                    # each reload, from the unit's own cgroup, so the journal
                    # files them under nixbot.service as it does nixbot's.
                    serviceConfig = {
                      Type = "oneshot";
                      RemainAfterExit = true;
                      User = "postgres";
                      Group = "postgres";
                      ExecStartPost = "${nixbotEvalStub}";
                      ExecReload = "${nixbotEvalStub}";
                    };
                    script = "bash ${./devloop-ingest/nixbot-schema.sh} ${inputs.nixbot}/nixbot/nixbot/migrations ${baselineFixtures}";
                  };

                  # gitea-mq writes slog text to stdout under its own unit
                  # (logs/s2/grounding.md §2.1); the stub does the same with
                  # the lines its runtime symlink names, which a case may point
                  # at gitea-mq-empty.txt.
                  systemd.services.gitea-mq = {
                    description = "Stand-in for gitea-mq: prints fixture slog lines";
                    wantedBy = [ "multi-user.target" ];
                    serviceConfig = {
                      Type = "oneshot";
                      RemainAfterExit = true;
                      ExecStart = "${giteaMqStub}";
                    };
                  };
                  systemd.tmpfiles.rules = [
                    "d /run/devloop-ingest 0755 root root -"
                    "L+ /run/devloop-ingest/gitea-mq-lines - - - - /etc/devloop-ingest/gitea-mq-lines.txt"
                    "L+ /run/devloop-ingest/nixbot-eval-lines - - - - /etc/devloop-ingest/nixbot-eval-lines.txt"
                  ];

                  # Credentials from magnetite's own generator script, run at
                  # boot, so no credential value exists in the repository; the
                  # netrc files keep passwords out of the driver's log.
                  systemd.services.devloop-ingest-vars = {
                    description = "Test credentials from magnetite's greptimedb-users generator";
                    requiredBy = credentialConsumers;
                    before = credentialConsumers;
                    path = [
                      pkgs.bash
                      pkgs.coreutils
                    ];
                    serviceConfig = {
                      Type = "oneshot";
                      RemainAfterExit = true;
                    };
                    script = ''
                      install -d -m 0700 ${vars}
                      out=${vars} bash ${usersGenerator.finalScript}
                      for user in admin collector perses regulator; do
                        printf 'machine 127.0.0.1 login %s password %s\n' \
                          "$user" "$(cat "${vars}/$user-password")" > "${vars}/$user.netrc"
                      done
                    '';
                  };

                  # The weekly run's result file, shipped as pyrite ships it
                  # (declare-test-size-classes design D11), with one seeded
                  # `present` line, so firstStart sees runtime_test_result's
                  # first send and row like every other table's; the
                  # cases may append fixture records here.
                  vanixiets.otelCollector.devloopRecordFiles.runtime-test-result = {
                    file = devloop.runtimeTestResultFile;
                    table = "runtime_test_result";
                  };
                  # release-record over the fixture repository, run at boot so
                  # firstStart sees both its tables' first rows.
                  services.release-record = {
                    remote = "file://${deployRepository}";
                    allowedSigners = "${releaseFixture}/allowed";
                  };
                  systemd.services.release-record = {
                    wantedBy = [ "multi-user.target" ];
                    after = lib.mkForce [ "devloop-ingest-deploy-fixture.service" ];
                    wants = lib.mkForce [ "devloop-ingest-deploy-fixture.service" ];
                  };
                  systemd.timers.release-record.wantedBy = lib.mkForce [ ];
                  systemd.services.devloop-ingest-deploy-fixture = {
                    description = "A writable copy of the fixture's deploy branch";
                    serviceConfig = {
                      Type = "oneshot";
                      RemainAfterExit = true;
                    };
                    script = ''
                      cp -r --no-preserve=mode ${releaseFixture}/origin.git ${deployRepository}
                      chown -R release-record: ${deployRepository}
                    '';
                  };
                  # fleet-alert's transition file, shipped as magnetite ships
                  # it, with one seeded transition of an earlier day, so
                  # firstStart sees alert_event's first send and row.
                  vanixiets.otelCollector.devloopRecordFiles.alert-transition = {
                    file = devloop.alertTransitionFile;
                    table = "alert_event";
                  };
                  systemd.services.devloop-ingest-alert-seed = {
                    description = "One seeded alert transition line";
                    wantedBy = [ "multi-user.target" ];
                    before = [ "opentelemetry-collector.service" ];
                    serviceConfig = {
                      Type = "oneshot";
                      RemainAfterExit = true;
                    };
                    script = ''
                      install -d -m 0755 ${dirOf devloop.alertTransitionFile}
                      if [ ! -s ${devloop.alertTransitionFile} ]; then
                        install -m 0644 ${
                          pkgs.writeText "alert-transition-seed.jsonl" (
                            builtins.toJSON {
                              rule = "RuleSignalMissing";
                              instance = "host_name=seed";
                              host = "seed";
                              severity = "warning";
                              state = "fired";
                              ts = "2026-11-24T00:00:00Z";
                            }
                            + "\n"
                          )
                        } ${devloop.alertTransitionFile}
                      fi
                    '';
                  };
                  systemd.services.devloop-ingest-runtime-seed = {
                    description = "One seeded runtime-test result line";
                    wantedBy = [ "multi-user.target" ];
                    before = [ "opentelemetry-collector.service" ];
                    serviceConfig = {
                      Type = "oneshot";
                      RemainAfterExit = true;
                    };
                    script = ''
                      if [ ! -s ${devloop.runtimeTestResultFile} ]; then
                        install -m 0644 ${
                          pkgs.writeText "runtime-test-seed.jsonl" (
                            builtins.toJSON {
                              host = "store";
                              test = "seed";
                              revision = "seed";
                              drv_path = null;
                              class = "small";
                              limit_s = 60;
                              outcome = "present";
                              script_ms = null;
                              build_ms = null;
                              available_mib = null;
                              zfs_cache_mib = null;
                              needed_mib = null;
                              reason = null;
                              finished_at = "2026-11-24T00:00:00.000000Z";
                            }
                            + "\n"
                          )
                        } ${devloop.runtimeTestResultFile}
                      fi
                    '';
                  };
                  systemd.services.greptimedb.serviceConfig.LoadCredential = [ "users:${vars}/users" ];
                  systemd.services.greptimedb-schema.serviceConfig.LoadCredential = [
                    "admin-password:${vars}/admin-password"
                  ];
                  systemd.services.opentelemetry-collector.serviceConfig.LoadCredential = [
                    "collector-password:${vars}/collector-password"
                    "otel-cert:${pki}/ingress.crt"
                    "otel-key:${pki}/ingress.key"
                  ];

                  # otlp/mesh on loopback with throwaway
                  # certificates, never the real vars, and the agent's
                  # notified-unit assertion satisfied; the envelope is
                  # fleet-ingress's subject, so its timer stays off here.
                  vanixiets.otelCollector.caFile = "${pki}/ca.crt";
                  services.opentelemetry-collector.settings.receivers."otlp/mesh".protocols.http.endpoint =
                    lib.mkForce "127.0.0.1:4319";
                  services.observability-notify.units = [
                    "opentelemetry-collector"
                    "otel-envelope"
                  ];
                  systemd.timers.otel-envelope.wantedBy = lib.mkForce [ ];

                  environment.etc = {
                    "devloop-ingest/gitea-mq-lines.txt".source = ./devloop-ingest/gitea-mq-lines.txt;
                    "devloop-ingest/gitea-mq-empty.txt".text = "";
                    "devloop-ingest/gitea-mq-flow-lines.txt".source = ./devloop-ingest/gitea-mq-flow-lines.txt;
                    "devloop-ingest/nixbot-eval-lines.txt".source = ./devloop-ingest/nixbot-eval-lines.txt;
                    # The switch case's second system: nixpkgs' nspawn module
                    # disallows `specialisation`, so the variant is this
                    # configuration extended, linked from /etc.
                    "devloop-ingest/variant-system" = lib.mkIf (!config.devloopIngest.isVariant) {
                      source =
                        (extendModules {
                          modules = [
                            {
                              devloopIngest.isVariant = true;
                              environment.etc."devloop-ingest/variant".text = "devloop-switch";
                            }
                          ];
                        }).config.system.build.toplevel;
                    };
                    "devloop-ingest/config.json".text = builtins.toJSON {
                      inherit vars;
                      psql = "${config.services.postgresql.package}/bin/psql";
                      inherit (schema.devloop) tables;
                      inherit unfedTables;
                      fedTables = fedTables schema.devloop.tables;
                      inherit (devloop) questions;
                    };
                    "devloop-ingest/deploy-record".source = deployRecord;
                    "devloop-ingest/mutants/snippet-swaps-closures".source = snippetSwapsClosures;
                    # C1's table mutant: ci_attribute in append mode.
                    "devloop-ingest/mutants/append-mode-ci_attribute.sql".text =
                      replaceOnce "appendModeAttribute" "'append_mode' = 'false'" "'append_mode' = 'true'"
                        devloop.ddl.ci_attribute;
                    # C5's pipeline mutant: devloop_batch_event without flaky.
                    "devloop-ingest/mutants/pipeline-without-flaky.yaml".text =
                      replaceOnce "pipelineWithoutFlaky"
                        "        .flaky = if a.flaky == null || a.flaky == \"\" { null } else { to_bool!(a.flaky) }\n"
                        ""
                        devloop.pipelines.batch_event;
                  }
                  // lib.concatMapAttrs (name: mutant: {
                    "devloop-ingest/mutants/${name}.unit".text = mutant.unit;
                    "devloop-ingest/mutants/${name}.conf".text = ''
                      [Service]
                      ExecStart=
                      ${lib.concatMapStringsSep "\n" (command: "ExecStart=${command}") (
                        lib.toList
                          (extendModules { modules = [ mutant.module ]; })
                          .config.systemd.services.${mutant.unit}.serviceConfig.ExecStart
                      )}
                    '';
                  }) unitMutants;
                };
              testScript = builtins.readFile ./devloop-ingest/helpers.py + subtests caseNames;
            };
        in
        lib.optionalAttrs (system == "x86_64-linux") {
          devloop-ingest = devloopIngest "devloop-ingest" ingestCases;
          devloop-ingest-reconcile = devloopIngest "devloop-ingest-reconcile" reconcileCases;
          devloop-ingest-flow = devloopIngest "devloop-ingest-flow" flowCases;
        };
    };
}
