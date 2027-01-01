# checks.x86_64-linux.fleet-alert: regulator R9.2 (ADR-009 R9.2; design D10,
# D11, D13-D16, D19; tasks.md 4.5, 4.6; stand-up-devloop-collection design
# D17, tasks.md 5.1, 5.3-5.5).
#
# Seven parts, each a derivation in passthru so it can be built alone:
# - promtoolRehearsal: `promtool check rules` over the YAML rendered from
#   modules/nixos/fleet-alert/rules.nix, and a malformed-expression mutant
#   that promtool must reject; `promtool test rules` over a drifted and a
#   matching database for PostgresqlCollationDrift (F61), which must fire
#   on the drifted one only, and must fail on the mutant driftAnyValue;
#   over 2026-11-18's node_exporter loop for SystemdUnitRestartLoop (F77),
#   which must hold while the unit stays failed, and must fail on the
#   mutant windowOnly; over omnigraph-probe's series for
#   OmnigraphNotServing, which must fire after 5 min not ready or with a
#   blocked graph, and must fail on the mutant notServingFor; over the
#   omnigraph backup stamp for OmnigraphBackupStale, which must fire 36 h
#   10 min after the last success, and must fail on the mutant
#   omnigraphStaleThreshold; over zpool-probe's error series for
#   ZfsPoolErrors, which must fire 10 min after a pool reports a data error
#   or a device error, and must fail on the mutant zpoolErrorsThreshold;
#   over its capacity series for ZfsPoolCapacityWarn and
#   ZfsPoolCapacityCritical, which must fire after their `for` above 0.75
#   and 0.85, and must fail on the mutants zpoolWarnThreshold and
#   zpoolCriticalThreshold; over its dataset series for
#   ZfsDatasetQuotaFilling, which must fire 15 min after USED passes 0.85
#   of the quota, and must fail on the mutant datasetQuotaThreshold; over
#   the probes' worker age for NixDaemonWorkerStuck, which must fire
#   once it passes 4 h, and must fail on the mutant workerStuckThreshold;
#   over start-up-probe's series for RestartChangesSystem, which must fire
#   after 20 min of 1 and not after 19, and must fail on the mutant
#   startUpSoon;
#   over one failed unit on hosts that notify it and hosts that do not for
#   SystemdUnitFailed, which must fire on the second only, and must fail on
#   the mutants notifiedAnywhere and unlistedHostIgnored; over one failed
#   job on Macs that notify it and Macs that do not for LaunchdJobFailed,
#   likewise, with the mutants jobNotifiedAnywhere and unlistedMacIgnored;
#   and
#   over planted end dates for SecretValueEndsSoon and SecretValueEnded,
#   which must fire from 14 days before a date and from its first second,
#   and must fail on the mutants endsSoonLater, endsSoonEarlier and
#   endedDayLate.
# - r2PromtoolRehearsal (track-r2-usage): `promtool test rules` cases for
#   R2MultipartUploadPending, R2CostProjected, R2BucketGrowthAnomalous,
#   R2BucketUndeclared (rendered with a fixture external bucket) and
#   R2UsageStale, each failing on its mutants: moreThanOne, noProjection,
#   noClamp, noBaseline, noExclusion, externalIgnored and r2StaleThreshold.
# - fixtureRehearsal: the evaluator, flake.lib.fleetAlertEvaluator built with
#   a recording ntfy-send, runs in the build sandbox against
#   fleet-alert/fixture_server.py, which replays canned answers to the
#   store's PromQL and SQL APIs per run and answers 400 to a query sent to
#   any database but the one its rule declares. A leg is a timeline of runs
#   at FLEET_ALERT_NOW, with every evaluator deadline out of reach of a run,
#   over the rule table rendered with fixed fixture checks and enormous
#   tests rather than the repository's. Every run must record one heartbeat at priority min
#   and post only with NTFY_TOKEN_FILE naming the fixture credential, must
#   append its alert transitions before its first post, and the alert posts
#   of the leg must equal its list, as its transitions must where it lists
#   them; the two-database leg
#   also requires the server to record each rule's query once on its path
#   and database. The runtime mutants (no state write, transitions
#   appended after the posts, `for` 0, no
#   store freeze, no absence freeze, no update of when each host last
#   reported, every query sent to fleet, every instance frozen when any
#   database fails, magnetite the only always-on host,
#   LaunchdJobNotRunning's unloaded arm without its kept-alive exclusion,
#   LaunchdJobFailed without its kept-alive arm's launch window, a daily
#   window read as a weekday,
#   a windowed rule queried outside its window, and the host freeze applied
#   to a rule that sets storedEvents)
#   must each fail their leg with exactly the misses they state, the posts
#   and transitions they make among them; the store freezes only the
#   instances of the database that failed (review F7). The legs about pyrite render
#   the host table with its `collect` forced each way, so they hold whatever
#   pyrite's row says. Each leg, each mutant and the server's controls is a
#   derivation of its own in fixtureRehearsal's passthru, which requires
#   them all, so they build in parallel.
# - propertyRehearsal: fleet-alert/test_transition.py compares transition.jq
#   with the reference model fleet-alert/model.py over derandomized
#   Hypothesis timelines over two databases, holds both to leaving fleet's
#   posts unchanged by a devloop failure (stand-up-devloop-collection
#   review F7), and must fail on the no-re-post mutant.
# - deadmanPingRehearsal (R9.6; CAM-76 design D7): the dead-man, built with
#   flake.lib.fleetDeadmanPing, runs against fleet-alert/ntfy_stub.py and
#   fleet-alert/ping_stub.py, which share one request log; each leg compares
#   the recorded requests with the expectation it writes, and the mutants
#   deadmanPingFirst, deadmanPingNoHeartbeat, deadmanPingBeforePosts,
#   pingAcceptsAny200 and pingPrintsConfig must each fail a named leg.
# - boundedRehearsal: a run that a busy host holds up fails the unit only when
#   no run has ended by itself for a while.
# - pingTransport (CAM-76 design D5): flake.lib.fleetDeadmanPing built with a
#   recording curl must read the ping URL on stdin and put it on no argv,
#   and the mutant pingOnArgv, which passes the URL as an argument, must fail.
# - sizeRuleClause (declare-test-size-classes design D10): CheckOutgrewItsClass
#   renders one VALUES tuple per gated check with its class limit and one
#   IN-list entry per gated check, opens every day and posts at priority
#   low; the mutants sizeRenderLimitOff,
#   sizeRenderDropped, sizeInListDropped, sizeEveryMinute and sizeWarning
#   must each fail, and the store-flush assertion must reject a 13 h
#   auto-flush interval (sizeFlushThirteenHours) and a window at 00:10 UTC
#   (sizeWindowAfterMidnight). The fixture leg dailyListLeg also requires
#   each windowed rule's query to be sent only inside its window, and
#   sizeWindowLeg, the one leg with every declared check, that the window's
#   five evaluations post one check once and that the query the evaluator
#   reads lists every check the gated systems declare once in each list.
# - readyRuleClause: ChecksReadyToClassify scans only the checks declared
#   `measured = false`, opens on Mondays only, posts at priority low
#   and returns no row with nothing to list; the mutants
#   readyEveryDay, readyWarning, readyNoHaving and readyMeasuredListed must
#   each fail. The fixture leg readyWeeklyLeg requires one post on a Monday,
#   none on the other six days, and one again the next Monday, and the
#   runtime mutant readyDailyWindow, the rule opening every day, must fail it.
# - withdrawnClause: a withdrawn rule is in neither the evaluator's rule
#   list nor promtool's file, CheckOutgrewItsClass is deployed, and
#   LangfuseSendFailing exactly while flake.lib.sendToLangfuse is on; the
#   mutants withdrawnReEnabled, sizeWithdrawnByDefault and
#   langfuseAgainstSwitch must fail.
# - staleRenderClause (declare-test-size-classes design D11):
#   EnormousTestStale renders one VALUES row per lib.enormousTests entry, and
#   the mutant staleRenderDropped must fail.
# - ietsSettlementClause: IetsEvaluationUnhealthy judges an evaluation by its
#   build's first settlement after it and leaves out a cancelled one, and
#   the mutants cancelledJudged and anySettlement must each fail.
# - declaredLoginsClause: flake.lib.fleetAlertDeclaredLogins puts a fixture
#   set's VALUES rows into SshLoginWithUndeclaredKey's placeholder, giving
#   the expression the rule renders with those rows, and passes every other
#   rule and setting through byte for byte; its program refuses a set with
#   no row, a table with no rule holding the placeholder and one with two;
#   magnetite's deployed configuration holds the real set, no placeholder,
#   and Gitea's account as the one exemption.
# - convergenceRenderClause:
#   ConvergenceBehind renders every host of the plan with its holding
#   time and converging only when enrolled and not observe-only, and the
#   mutants convergenceLongerHolding, convergenceHostDropped and
#   convergenceEnrollmentIgnored must each fail. Rendered for a
#   followed repository, a built one and one of `builtBefore` it reads the
#   builds of each under its own check names; the mutants convergenceBuilderIgnored,
#   convergencePrefixDropped and convergenceFormerForgotten must each fail.
# - dailyListRenderClause: ConvergenceHeldOrWaiting posts at
#   priority low, its window opens every day, and it reads only the
#   converging hosts' rows, none with nothing enrolled; the mutants
#   dailyListWeekly, dailyListWarning and
#   dailyListEnrollmentIgnored must each fail. The fixture leg
#   dailyListLeg posts its list once a day there.
# - signalsClause: each series a PromQL rule reads stands in that rule's
#   presence selectors or in the rules' `mayBeAbsent` with a reason, which
#   names no other series; the mutants signalUnnamed, signalUnwatched,
#   signalWithoutReason, signalStale and signalWatchedToo must each fail.
# - storeTextClause: what NixStoreStillFull says for each state of the clean-up.
# - storeDiskClause: where it begins and ends, by promtool, and that the two
#   rules that warn at 85 % leave its disk to it.
# - audienceClause: a rule for agents is not critical, has no window and sets
#   a time after which its alert is posted to a person; no other rule sets one.
# - factsClause: every rule states `subjectPrivate` and `endsByClock` in the
#   rules file; one whose labels name a user, a login or a key says so, and an
#   expression holds the span its rule states.
# - mainRulesClause: the rules about main and about scheduled steps are
#   warnings, but for MainTextFindings, which is quieter, and each has a text
#   for its end.
# - releaseRulesClause: ReleaseAwaited posts at
#   priority low, its window opening every day; ConvergenceWaitingForKey,
#   which reads only the converging hosts' rows, DeployHeadUnverified and
#   HandDeployUnfinished are warnings on every run, the last without a
#   further wait; and the mutants awaitedWarning, awaitedEveryRun, keyInfo,
#   keyEnrollmentIgnored, headInfo, handInfo, handMorningOnly,
#   handLater and handFrozen must each fail. The fixture legs releaseAwaitedLeg and
#   releaseWarningsLeg post each once.
#
# Relations within one host are assertions where the units are declared,
# which CI already pays for when it evaluates the host (S1 review F5, S3
# review F3): the notifier's resolve hooks in
# modules/nixos/observability-notify.nix, the dead-man's ntfy listener and
# access entries in modules/nixos/fleet-alert.nix, and its ordering in
# cinnabar's configuration. Two dead-man parts remain here: its rehearsal,
# against the configuration flake.lib.fleetAlertDeadmanConfig renders from
# the option defaults, and the relations between cinnabar and magnetite.
#
# The fixtures cannot see the store's real metric names (ADR-009
# Consequences); RuleSignalMissing watches those after deploy. The label
# sets in fleet-alert/fixtures/series.json are those measured on magnetite's
# `fleet` database on 2026-10-18 (logs/s3/series-labels.md), except the
# file-system rules', which no host stored when those rules were added, and
# the pool error, pool capacity and dataset quota rules', which no host
# stored either: theirs are their expressions' `by` labels;
# OmnigraphNotServing's, which no host stored when that rule was added: its
# labels are those PostgresqlBackupStale's textfile series carries, under
# its first arm's metric name, which a comparison keeps; and
# OmnigraphBackupStale's and NixDaemonWorkerStuck's, which no host stored
# either: PostgresqlBackupStale's. The NVMe rules' names and label sets are
# pyrite's as stored on 2026-11-01
# (logs/s4-evidence/5.3-smart-20261101T063202Z.log), where the exporter's
# counter-typed fields carry `_total`. The darwin rules' label sets and the
# names in its `selectors` are stibnite's as stored on 2026-11-06, read as
# regulator with the shapes the store answers to those rules' expressions,
# which carry no __name__ (logs/s5-evidence/6.1-replay-20261106T144527Z.log).
# The fixture server cannot evaluate PromQL,
# so promtoolRehearsal decides which failed units SystemdUnitFailed leaves
# out, LaunchdJobNotRunning's legs replay
# the probe's four state series for one label as the rendered expression's
# two arms select them (design D9; tasks.md 8.3a), and LaunchdJobFailed's
# legs replay one job's last exit and the minute its launch count last
# rose on stibnite as that expression's arms for stibnite select it, while
# promtoolRehearsal decides which jobs it leaves out on which host.
# Nor can it run SQL: vmTests.x86_64-linux.devloop-ingest's burnRule and
# ietsHealthRule cases run PullRequestQueueWaitBurn's and
# IetsEvaluationUnhealthy's queries on the packaged GreptimeDB,
# and its convergenceRule case ConvergenceBehind's;
# vmTests.x86_64-linux.alert-rule-sql runs CheckOutgrewItsClass's,
# ChecksReadyToClassify's and the other convergence and release rules'.
{
  self,
  lib,
  withSystem,
  ...
}:
{
  perSystem =
    {
      config,
      pkgs,
      system,
      ...
    }:
    let
      magnetite = self.nixosConfigurations.magnetite.config;
      hosts = self.lib.observabilityHosts;
      # The whole table, a rule that is withdrawn by default included, so that
      # its expression and its legs are tested all the same. withdrawnClause
      # judges the table as deployed.
      rules = self.lib.fleetAlertRules {
        inherit lib hosts;
        withdrawn = [ ];
      };
      wholeTable = builtins.fromJSON rules.json;
      # The fixture legs' table renders CheckOutgrewItsClass and
      # EnormousTestStale over these instead of the repository's checks and
      # enormous tests, so adding a check rebuilds only sizeWindowLeg. The
      # checks span every class, measured and not, on both gated systems.
      fixtureCheckSizes = {
        "checks.x86_64-linux.fixture-small" = {
          class = "small";
          measured = true;
        };
        "checks.x86_64-linux.fixture-medium" = {
          class = "medium";
          measured = true;
        };
        "checks.x86_64-linux.fixture-unmeasured" = {
          class = "medium";
          measured = false;
        };
        "checks.aarch64-darwin.fixture-large" = {
          class = "large";
          measured = true;
        };
        "checks.aarch64-darwin.fixture-enormous" = {
          class = "enormous";
          measured = true;
        };
      };
      fixtureEnormousTests = [
        "fixture-enormous-a"
        "fixture-enormous-b"
      ];
      # The names count from day20260101, the day secretEndsTest judges.
      fixtureSecretEnds = {
        "vars:fixture-passed" = "2025-12-19";
        "vars:fixture-today" = "2026-01-01";
        "sops:fixture-in-13-days" = "2026-01-14";
        "legacy:secrets/fixture.yaml#in-14-days" = "2026-01-15";
        "outside:fixture-in-15-days" = "2026-01-16";
        "vars:fixture/leap-day" = "2028-02-29";
      };
      tableOf =
        args:
        self.lib.fleetAlertRules (
          {
            inherit lib hosts;
            checkSizes = fixtureCheckSizes;
            enormousTests = fixtureEnormousTests;
            secretEnds = fixtureSecretEnds;
            withdrawn = [ ];
          }
          // args
        );
      evaluatorRules = builtins.fromJSON (tableOf { }).json;
      # Every check the gated systems declare, the source CheckOutgrewItsClass
      # renders from, for sizeWindowLeg to compare with what it renders.
      declaredChecks = lib.concatMap (
        s:
        withSystem s (
          { config, ... }: map (n: "checks.${s}.${n}") (builtins.attrNames config.testSizes.checks)
        )
      ) self.lib.gatedSystems;
      transitionJq = ../nixos/fleet-alert/transition.jq;
      fixtureServer = ./fleet-alert/fixture_server.py;
      fixtures = lib.importJSON ./fleet-alert/fixtures/series.json;

      # ADR-009 item 10, stated here independently of transition.jq.
      priorityOf =
        severity:
        {
          critical = "high";
          warning = "default";
          info = "low";
        }
        .${severity};

      ruleIn =
        rulesList: alert:
        lib.findFirst (r: r.alert == alert) (throw "fleet-alert check: no rule ${alert}") rulesList;
      ruleNamed = ruleIn wholeTable;

      # --- promtool -----------------------------------------------------------

      rulesYaml = pkgs.writeText "fleet-alert-rules.yaml" rules.yaml;

      # back-up-postgresql-off-host D11: PromQL's own semantics for a backup
      # stamp rule, PostgresqlBackupStale or OmnigraphBackupStale, over 41 h
      # of minute samples. The stale series, that of magnetite's Rauthy or of
      # its OmniGraph, stops advancing at hour 2, so the value is exactly
      # 36 h old at 38 h, not yet stale; the condition holds from 38 h 1 min,
      # is pending at 38 h 5 min and fires at 38 h 11 min. The current one,
      # that of magnetite's PostgreSQL or of pyrite's OmniGraph, succeeds
      # every 24 h and never fires. The mutants staleThreshold and omnigraphStaleThreshold, ten times the
      # threshold, must fail theirs.
      stampStaleTest =
        alert: metric: stale: current: rulesFile:
        let
          series =
            labels:
            "${metric}{${
              lib.concatStringsSep "," (lib.mapAttrsToList (name: value: ''${name}="${value}"'') labels)
            }}";
          at = minutes: alerts: {
            eval_time = "${toString minutes}m";
            alertname = alert;
            exp_alerts = map (labels: {
              exp_labels = labels // {
                severity = "warning";
              };
              exp_annotations = (ruleNamed alert).annotations;
            }) alerts;
          };
        in
        pkgs.writeText "fleet-alert-${alert}-test.yaml" (
          builtins.toJSON {
            rule_files = [ "${rulesFile}" ];
            evaluation_interval = "1m";
            tests = [
              {
                interval = "1m";
                input_series = [
                  {
                    series = series stale;
                    values = "0+60x120 7200x2340";
                  }
                  {
                    series = series current;
                    values = "0x1439 86400x1021";
                  }
                ];
                alert_rule_test = [
                  (at 2280 [ ])
                  (at 2285 [ ])
                  (at 2291 [ stale ])
                  (at 2460 [ stale ])
                ];
              }
            ];
          }
        );
      backupStaleTest =
        stampStaleTest "PostgresqlBackupStale" "vanixiets_postgresql_backup_last_success_timestamp_seconds"
          {
            host_name = "magnetite";
            part = "rauthy-main";
          }
          {
            host_name = "magnetite";
            part = "postgresql";
          };
      omnigraphBackupStaleTest =
        stampStaleTest "OmnigraphBackupStale" "vanixiets_omnigraph_backup_last_success_timestamp_seconds"
          { host_name = "magnetite"; }
          { host_name = "pyrite"; };
      staleThresholdYaml = pkgs.writeText "fleet-alert-rules-stale-threshold.yaml" (
        mutateText "staleThreshold" "vanixiets_postgresql_backup_last_success_timestamp_seconds > 129600"
          "vanixiets_postgresql_backup_last_success_timestamp_seconds > 1296000"
          rules.yaml
      );
      omnigraphStaleThresholdYaml = pkgs.writeText "fleet-alert-rules-omnigraph-stale-threshold.yaml" (
        mutateText "omnigraphStaleThreshold"
          "vanixiets_omnigraph_backup_last_success_timestamp_seconds > 129600"
          "vanixiets_omnigraph_backup_last_success_timestamp_seconds > 1296000"
          rules.yaml
      );

      # PromQL's own semantics for OmnigraphNotServing over minute samples
      # of omnigraph-probe's series. magnetite is not ready from minute 0 to
      # 6, pending until the rule fires at 5 min and still firing at 6;
      # pyrite is not ready from minute 0 to 4 and ready from 5, so it never
      # fires. In the second case magnetite is ready and serves one blocked
      # graph from minute 0 to 6, which fires under the blocked series'
      # labels. The mutant notServingFor, a `for` of 50 min, must fail it.
      notServingTest =
        rulesFile:
        let
          series =
            name: labels:
            "${name}{${lib.concatStringsSep "," (lib.mapAttrsToList (k: v: ''${k}="${v}"'') labels)}}";
          ready = host: series "vanixiets_omnigraph_ready" { host_name = host; };
          graphs =
            host: state:
            series "vanixiets_omnigraph_graphs" {
              host_name = host;
              inherit state;
            };
          at = minutes: labelSets: {
            eval_time = "${toString minutes}m";
            alertname = "OmnigraphNotServing";
            exp_alerts = map (labels: {
              exp_labels = labels // {
                severity = "warning";
              };
              exp_annotations = (ruleNamed "OmnigraphNotServing").annotations;
            }) labelSets;
          };
        in
        pkgs.writeText "fleet-alert-omnigraph-not-serving-test.yaml" (
          builtins.toJSON {
            rule_files = [ "${rulesFile}" ];
            evaluation_interval = "1m";
            tests = [
              {
                interval = "1m";
                input_series = [
                  {
                    series = ready "magnetite";
                    values = "0x6 1x10";
                  }
                  {
                    series = ready "pyrite";
                    values = "0x4 1x12";
                  }
                ];
                alert_rule_test = [
                  (at 4 [ ])
                  (at 5 [ { host_name = "magnetite"; } ])
                  (at 6 [ { host_name = "magnetite"; } ])
                  (at 8 [ ])
                ];
              }
              {
                interval = "1m";
                input_series = [
                  {
                    series = ready "magnetite";
                    values = "1x16";
                  }
                  {
                    series = graphs "magnetite" "blocked";
                    values = "1x6 0x10";
                  }
                  {
                    series = graphs "magnetite" "ready";
                    values = "9x16";
                  }
                ];
                alert_rule_test = [
                  (at 4 [ ])
                  (at 6 [
                    {
                      host_name = "magnetite";
                      state = "blocked";
                    }
                  ])
                  (at 8 [ ])
                ];
              }
            ];
          }
        );
      notServingForYaml = pkgs.writeText "fleet-alert-rules-not-serving-for.yaml" (
        mutateText "notServingFor" ''${builtins.toJSON (ruleNamed "OmnigraphNotServing").expr},"for":"5m"''
          ''${builtins.toJSON (ruleNamed "OmnigraphNotServing").expr},"for":"50m"''
          rules.yaml
      );

      mutateText =
        name: from: to: text:
        assert lib.assertMsg (lib.hasInfix from text)
          "fleet-alert check: mutant ${name} found nothing to replace";
        builtins.replaceStrings [ from ] [ to ] text;

      malformedYaml = pkgs.writeText "fleet-alert-rules-malformed.yaml" (
        mutateText "malformedExpression" "increase(node_vmstat_oom_kill[10m]) > 0"
          "increase(node_vmstat_oom_kill[10m] > 0"
          rules.yaml
      );

      # F61: PromQL's own semantics for PostgresqlCollationDrift, which the
      # fixture server cannot evaluate: over 20 min of the receiver's series on
      # magnetite, nixbot drifted (1) and gitea matching (0), the rule is
      # pending at 5 min and at 15 min fires one alert, nixbot's. The mutant
      # driftAnyValue, firing on every value, must fail the test.
      collationDriftTest =
        rulesFile:
        let
          series =
            labels:
            "vanixiets_postgresql_collation_drift{${
              lib.concatStringsSep "," (lib.mapAttrsToList (k: v: ''${k}="${v}"'') labels)
            }}";
          drifted = {
            host_name = "magnetite";
            datname = "nixbot";
            collversion_recorded = "2.42";
            collversion_actual = "2.44";
          };
          matching = drifted // {
            datname = "gitea";
            collversion_recorded = "2.44";
          };
        in
        pkgs.writeText "fleet-alert-collation-test.yaml" (
          builtins.toJSON {
            rule_files = [ "${rulesFile}" ];
            evaluation_interval = "1m";
            tests = [
              {
                interval = "1m";
                input_series = [
                  {
                    series = series drifted;
                    values = "1x20";
                  }
                  {
                    series = series matching;
                    values = "0x20";
                  }
                ];
                alert_rule_test = [
                  {
                    eval_time = "5m";
                    alertname = "PostgresqlCollationDrift";
                    exp_alerts = [ ];
                  }
                  {
                    eval_time = "15m";
                    alertname = "PostgresqlCollationDrift";
                    exp_alerts = [
                      {
                        exp_labels = drifted // {
                          severity = "warning";
                        };
                        exp_annotations = (ruleNamed "PostgresqlCollationDrift").annotations;
                      }
                    ];
                  }
                ];
              }
            ];
          }
        );
      driftAnyValueYaml = pkgs.writeText "fleet-alert-rules-drift-any-value.yaml" (
        mutateText "driftAnyValue" "vanixiets_postgresql_collation_drift == 1"
          "vanixiets_postgresql_collation_drift >= 0"
          rules.yaml
      );

      # F77: the 2026-11-18 sequence on magnetite, minute 0 being 22:00:
      # prometheus-node-exporter.service restarts twice a minute from 22:05
      # to 22:15, is failed from 22:15 to 22:37, and is started by hand at
      # 22:38, which resets its restart counter. SystemdUnitRestartLoop
      # fires at 22:10 and 22:20, still fires at 22:30 and 22:37, when the
      # 15 min increase is 0 but the unit is failed, under the same labels,
      # and is gone at 22:40. The mutant windowOnly, the rule before F77,
      # must fail it at 22:30, where it resolved while the unit was failed.
      restartLoopTest =
        rulesFile:
        let
          unit = {
            host_name = "magnetite";
            systemd_unit_name = "prometheus-node-exporter.service";
          };
          series =
            name: labels:
            "${name}{${lib.concatStringsSep "," (lib.mapAttrsToList (k: v: ''${k}="${v}"'') labels)}}";
          firing = minute: {
            eval_time = "${toString minute}m";
            alertname = "SystemdUnitRestartLoop";
            exp_alerts = [
              {
                exp_labels = unit // {
                  severity = "warning";
                };
                exp_annotations = (ruleNamed "SystemdUnitRestartLoop").annotations;
              }
            ];
          };
        in
        pkgs.writeText "fleet-alert-restart-loop-test.yaml" (
          builtins.toJSON {
            rule_files = [ "${rulesFile}" ];
            evaluation_interval = "1m";
            tests = [
              {
                interval = "1m";
                input_series = [
                  {
                    series = series "systemd_service_restarts_total" unit;
                    values = "0x4 2+2x10 22x21 0x10";
                  }
                  {
                    series = series "systemd_unit_state" (unit // { systemd_unit_active_state = "failed"; });
                    values = "0x14 1x22 0x10";
                  }
                  {
                    series = series "systemd_unit_state" (unit // { systemd_unit_active_state = "active"; });
                    values = "1x14 0x22 1x10";
                  }
                ];
                alert_rule_test =
                  map firing [
                    10
                    20
                    30
                    37
                  ]
                  ++ [
                    {
                      eval_time = "40m";
                      alertname = "SystemdUnitRestartLoop";
                      exp_alerts = [ ];
                    }
                  ];
              }
            ];
          }
        );
      windowOnlyYaml = pkgs.writeText "fleet-alert-rules-window-only.yaml" (
        mutateText "windowOnly" (builtins.toJSON (ruleNamed "SystemdUnitRestartLoop")
          .expr) (builtins.toJSON "increase(systemd_service_restarts_total[15m]) > 5") rules.yaml
      );

      # PromQL's own semantics for SystemdUnitFailed's exclusion, over a
      # table of its own. shared.service fails on every host: a and b notify
      # it, c and d, whose rows are equal, notify only only-c, e's row names
      # it but does not collect, so e has no notifier, and f has no row. It
      # must fire after 5 min on c, d, e and f and not on a or b, and
      # only-c.service on a and not on c. unnotified.service is on no list.
      # The mutant notifiedAnywhere excludes a unit on every host once one
      # notifies it, and unlistedHostIgnored has no arm for a host that
      # notifies nothing.
      unitFailedRules = tableOf {
        hosts =
          let
            row = notifiedUnits: {
              collect = true;
              platform = "nixos";
              alwaysOn = false;
              smartDevices = [ ];
              textfile = false;
              inherit notifiedUnits;
            };
          in
          {
            a = row [ "shared" ];
            b = row [
              "only-b"
              "shared"
            ];
            c = row [ "only-c" ];
            d = row [ "only-c" ];
            e = row [ "shared" ] // {
              collect = false;
            };
          };
      };
      unitFailedYaml = pkgs.writeText "fleet-alert-rules-unit-failed.yaml" unitFailedRules.yaml;
      unitFailedMutantYaml =
        name: expr:
        pkgs.writeText "fleet-alert-rules-${name}.yaml" (
          mutateText name
            (builtins.toJSON (ruleIn (builtins.fromJSON unitFailedRules.json) "SystemdUnitFailed").expr)
            (builtins.toJSON expr)
            unitFailedRules.yaml
        );
      notifiedAnywhereYaml = unitFailedMutantYaml "notifiedAnywhere" ''systemd_unit_state{systemd_unit_active_state="failed", systemd_unit_name!~"(only-b|only-c|shared)[.]service"} == 1'';
      unlistedHostIgnoredYaml = unitFailedMutantYaml "unlistedHostIgnored" ''systemd_unit_state{systemd_unit_active_state="failed", host_name="a", systemd_unit_name!~"(shared)[.]service"} == 1 or systemd_unit_state{systemd_unit_active_state="failed", host_name="b", systemd_unit_name!~"(only-b|shared)[.]service"} == 1 or systemd_unit_state{systemd_unit_active_state="failed", host_name=~"c|d", systemd_unit_name!~"(only-c)[.]service"} == 1'';
      unitFailedTest =
        rulesFile:
        let
          labels = host: unit: {
            host_name = host;
            systemd_unit_name = "${unit}.service";
            systemd_unit_active_state = "failed";
          };
          series = host: unit: {
            series = "systemd_unit_state{${
              lib.concatStringsSep "," (lib.mapAttrsToList (k: v: ''${k}="${v}"'') (labels host unit))
            }}";
            values = "1x10";
          };
          at = minutes: alerts: {
            eval_time = "${toString minutes}m";
            alertname = "SystemdUnitFailed";
            exp_alerts = map (l: {
              exp_labels = l // {
                severity = "warning";
              };
              exp_annotations = (ruleNamed "SystemdUnitFailed").annotations;
            }) alerts;
          };
        in
        pkgs.writeText "fleet-alert-unit-failed-test.yaml" (
          builtins.toJSON {
            rule_files = [ "${rulesFile}" ];
            evaluation_interval = "1m";
            tests = [
              {
                interval = "1m";
                input_series =
                  map (host: series host "shared") [
                    "a"
                    "b"
                    "c"
                    "d"
                    "e"
                    "f"
                  ]
                  ++ [
                    (series "a" "only-c")
                    (series "c" "only-c")
                    (series "a" "unnotified")
                  ];
                alert_rule_test = [
                  (at 4 [ ])
                  (at 5 [
                    (labels "a" "only-c")
                    (labels "a" "unnotified")
                    (labels "c" "shared")
                    (labels "d" "shared")
                    (labels "e" "shared")
                    (labels "f" "shared")
                  ])
                ];
              }
            ];
          }
        );

      # The same for LaunchdJobFailed. The rows bear the Macs' names, because
      # the kept-alive list is looked up by name; blackphos does not collect
      # and unlisted has no row. shared's last exit is 1 on every host, and
      # nix-daemon, kept alive, was relaunched after an abnormal exit on
      # stibnite and rosegold. The mutant jobNotifiedAnywhere excludes a job
      # on every host once one notifies it, and unlistedMacIgnored has no
      # arm for a host that notifies nothing.
      jobFailedRules = tableOf {
        hosts =
          let
            row = notifiedUnits: {
              collect = true;
              platform = "darwin";
              alwaysOn = false;
              smartDevices = [ ];
              textfile = false;
              inherit notifiedUnits;
            };
          in
          {
            stibnite = row [ "shared" ];
            argentum = row [ "shared" ];
            rosegold = row [ "nix-daemon" ];
            blackphos = row [ "shared" ] // {
              collect = false;
            };
            # Another rule refuses a table with no collecting NixOS host.
            magnetite = row [ ] // {
              platform = "nixos";
            };
          };
      };
      jobFailedYaml = pkgs.writeText "fleet-alert-rules-job-failed.yaml" jobFailedRules.yaml;
      jobNotifiedAnywhereYaml =
        let
          rulesList = builtins.fromJSON jobFailedRules.json;
          inherit ((failedArms rulesList).relaunched) kept;
          notified = "org[.]nixos[.]nix-daemon|org[.]nixos[.]shared";
        in
        pkgs.writeText "fleet-alert-rules-job-notified-anywhere.yaml" (
          mutateText "jobNotifiedAnywhere" (builtins.toJSON (ruleIn rulesList "LaunchdJobFailed").expr)
            (builtins.toJSON ''launchd_job_last_exit_code{launchd_label!~"${notified}|${kept}"} != 0 or (launchd_job_last_exit_code{launchd_label=~"${kept}", launchd_label!~"${notified}"} != 0 and on (host_name, launchd_label) increase(launchd_job_runs_total[30m]) > 0)'')
            jobFailedRules.yaml
        );
      unlistedMacIgnoredYaml = pkgs.writeText "fleet-alert-rules-unlisted-mac-ignored.yaml" (
        mutateText "unlistedMacIgnored" (lib.escape [ "\"" ] ''host_name!~"argentum|rosegold|stibnite"'') (
          lib.escape
            [ "\"" ]
            ''host_name=~"none"''
        ) jobFailedRules.yaml
      );
      jobFailedTest =
        rulesFile:
        let
          labels = host: job: {
            host_name = host;
            launchd_label = "org.nixos.${job}";
          };
          series = name: values: l: {
            series = "${name}{${lib.concatStringsSep "," (lib.mapAttrsToList (k: v: ''${k}="${v}"'') l)}}";
            inherit values;
          };
          at = minutes: alerts: {
            eval_time = "${toString minutes}m";
            alertname = "LaunchdJobFailed";
            exp_alerts = map (l: {
              exp_labels = l // {
                severity = "warning";
              };
              exp_annotations = (ruleNamed "LaunchdJobFailed").annotations;
            }) alerts;
          };
          relaunched = [
            (labels "stibnite" "nix-daemon")
            (labels "rosegold" "nix-daemon")
          ];
        in
        pkgs.writeText "fleet-alert-job-failed-test.yaml" (
          builtins.toJSON {
            rule_files = [ "${rulesFile}" ];
            evaluation_interval = "1m";
            tests = [
              {
                interval = "1m";
                input_series =
                  map (host: series "launchd_job_last_exit_code" "1x10" (labels host "shared")) [
                    "stibnite"
                    "argentum"
                    "rosegold"
                    "blackphos"
                    "unlisted"
                  ]
                  ++ map (series "launchd_job_last_exit_code" "-1x10") relaunched
                  ++ map (series "launchd_job_runs_total" "1 2x9") relaunched;
                alert_rule_test = [
                  (at 4 [ ])
                  (at 7 [
                    (labels "blackphos" "shared")
                    (labels "rosegold" "shared")
                    (labels "stibnite" "nix-daemon")
                    (labels "unlisted" "shared")
                  ])
                ];
              }
            ];
          }
        );

      # LaunchdJobFailed around an activation at minute 10, over nix-daemon on
      # one host per case, its last exit -1 since its first relaunch.
      activationTest =
        rulesFile:
        let
          series = name: extra: host: values: {
            series = "${name}{host_name=\"${host}\"${extra}}";
            inherit values;
          };
          job = '',launchd_label="org.nixos.nix-daemon"'';
          host =
            name:
            {
              activated ? "-100000x9 600x80",
              exit ? "0x9 -1x80",
              runs,
              running ? "1x90",
            }:
            [
              (series "launchd_job_last_exit_code" job name exit)
              (series "launchd_job_runs_total" job name runs)
              (series "launchd_job_state" ''${job},launchd_state="running"'' name running)
            ]
            ++ lib.optional (activated != null) (
              series "vanixiets_activation_timestamp_seconds" "" name activated
            );
          at = minutes: hosts: {
            eval_time = "${toString minutes}m";
            alertname = "LaunchdJobFailed";
            exp_alerts = map (name: {
              exp_labels = {
                host_name = name;
                launchd_label = "org.nixos.nix-daemon";
                severity = "warning";
              };
              exp_annotations = (ruleNamed "LaunchdJobFailed").annotations;
            }) hosts;
          };
        in
        pkgs.writeText "fleet-alert-activation-test.yaml" (
          builtins.toJSON {
            rule_files = [ "${rulesFile}" ];
            evaluation_interval = "1m";
            tests = [
              {
                interval = "1m";
                input_series = lib.concatLists (
                  lib.mapAttrsToList host {
                    restarted.runs = "1x9 2x80";
                    # Seen by the probe 9 min after the activation.
                    restarted-late = {
                      runs = "1x18 2x71";
                      exit = "0x18 -1x71";
                    };
                    reloaded.runs = "40x9 1x80";
                    down = {
                      runs = "1x9 2x80";
                      running = "1x9 0x80";
                    };
                    failing.runs = "1x9 2+1x80";
                    crashed-later = {
                      runs = "1x23 2x66";
                      exit = "0x23 -1x66";
                    };
                    not-activated = {
                      activated = "-100000x90";
                      runs = "1x9 2x80";
                    };
                    # Past minute 35, since the test's clock begins at 0,
                    # the time that stands for no activation.
                    no-time = {
                      activated = null;
                      runs = "1x39 2x50";
                      exit = "0x39 -1x50";
                    };
                  }
                );
                alert_rule_test = [
                  (at 14 [ ])
                  (at 16 [
                    "down"
                    "failing"
                    "not-activated"
                  ])
                  (at 30 [
                    "down"
                    "failing"
                    "not-activated"
                  ])
                  (at 48 [
                    "failing"
                    "no-time"
                  ])
                  (at 51 [
                    "crashed-later"
                    "failing"
                    "no-time"
                  ])
                ];
              }
            ];
          }
        );
      activationMutants =
        lib.mapAttrs
          (
            name:
            { from, to }:
            pkgs.writeText "fleet-alert-rules-${name}.yaml" (mutateText name from to rules.yaml)
          )
          {
            activationTold = {
              from = " < 2100";
              to = " < 0";
            };
            activationForgetsLateRestart = {
              from = " < 2100";
              to = " < 1500";
            };
            activationHidesStopped = {
              from = lib.escape [ "\"" ] ''launchd_job_state{launchd_state="running"} == 1 and on'';
              to = lib.escape [ "\"" ] ''launchd_job_state{launchd_state="running"} >= 0 and on'';
            };
            activationHidesFailing = {
              from = "[30m]) < 2)";
              to = "[30m]) < 2000)";
            };
            activationNotAsked = {
              from = " * 0) < 2100";
              to = " * 0) < 1e12";
            };
          };

      # PromQL's own semantics for the pool capacity rules over minute
      # samples of zpool-probe's series, which carry the scrape's job label
      # the rules' `max by` drops. magnetite's zroot is 0.70 allocated to
      # minute 9, 0.80 to minute 60 and 0.90 after: ZfsPoolCapacityWarn is
      # pending at 39 min and fires at 40, ZfsPoolCapacityCritical is
      # pending at 70 min and fires at 71. pyrite's zroot stays at exactly
      # 0.75 and never fires. The mutants zpoolWarnThreshold and
      # zpoolCriticalThreshold, each its rule's threshold raised by 0.10,
      # must fail their rule's case.
      zpoolCapacityTest =
        alert: rulesFile:
        let
          pool = host: ''vanixiets_zpool_capacity_ratio{host_name="${host}",zpool="zroot",job="node"}'';
          at = minutes: hosts: {
            eval_time = "${toString minutes}m";
            alertname = alert;
            exp_alerts = map (host: {
              exp_labels = {
                host_name = host;
                zpool = "zroot";
                severity = (ruleNamed alert).severity;
              };
              exp_annotations = (ruleNamed alert).annotations;
            }) hosts;
          };
          checkpoints = {
            ZfsPoolCapacityWarn = [
              (at 39 [ ])
              (at 40 [ "magnetite" ])
            ];
            ZfsPoolCapacityCritical = [
              (at 70 [ ])
              (at 71 [ "magnetite" ])
            ];
          };
        in
        pkgs.writeText "fleet-alert-${alert}-test.yaml" (
          builtins.toJSON {
            rule_files = [ "${rulesFile}" ];
            evaluation_interval = "1m";
            tests = [
              {
                interval = "1m";
                input_series = [
                  {
                    series = pool "magnetite";
                    values = "0.7x9 0.8x50 0.9x30";
                  }
                  {
                    series = pool "pyrite";
                    values = "0.75x90";
                  }
                ];
                alert_rule_test = checkpoints.${alert};
              }
            ];
          }
        );
      zpoolThresholdYaml =
        name: alert: threshold:
        pkgs.writeText "fleet-alert-rules-${name}.yaml" (
          mutateText name (builtins.toJSON (ruleNamed alert).expr)
            (builtins.toJSON "max by (host_name, zpool) (vanixiets_zpool_capacity_ratio) > ${threshold}")
            rules.yaml
        );
      zpoolWarnThresholdYaml = zpoolThresholdYaml "zpoolWarnThreshold" "ZfsPoolCapacityWarn" "0.85";
      zpoolCriticalThresholdYaml =
        zpoolThresholdYaml "zpoolCriticalThreshold" "ZfsPoolCapacityCritical"
          "0.95";

      # PromQL's own semantics for ZfsDatasetQuotaFilling over minute
      # samples of zpool-probe's dataset series, which carry the scrape's
      # job label the rule's `max by` drops. On magnetite zroot/root/podman,
      # quota 20 GB, holds 16 GB to minute 9 and 18 GB after: the rule is
      # pending at 24 min and fires at 25. zroot/root/nix stays at exactly
      # 0.85 of its quota and never fires. The mutant datasetQuotaThreshold,
      # the threshold raised to 0.95, must fail it.
      datasetQuotaTest =
        rulesFile:
        let
          series = name: dataset: ''${name}{host_name="magnetite",dataset="${dataset}",job="node"}'';
          at = minutes: datasets: {
            eval_time = "${toString minutes}m";
            alertname = "ZfsDatasetQuotaFilling";
            exp_alerts = map (dataset: {
              exp_labels = {
                host_name = "magnetite";
                inherit dataset;
                severity = "warning";
              };
              exp_annotations = (ruleNamed "ZfsDatasetQuotaFilling").annotations;
            }) datasets;
          };
        in
        pkgs.writeText "fleet-alert-dataset-quota-test.yaml" (
          builtins.toJSON {
            rule_files = [ "${rulesFile}" ];
            evaluation_interval = "1m";
            tests = [
              {
                interval = "1m";
                input_series = [
                  {
                    series = series "vanixiets_zfs_dataset_used_bytes" "zroot/root/podman";
                    values = "16000000000x9 18000000000x30";
                  }
                  {
                    series = series "vanixiets_zfs_dataset_quota_bytes" "zroot/root/podman";
                    values = "20000000000x40";
                  }
                  {
                    series = series "vanixiets_zfs_dataset_used_bytes" "zroot/root/nix";
                    values = "85000000000x40";
                  }
                  {
                    series = series "vanixiets_zfs_dataset_quota_bytes" "zroot/root/nix";
                    values = "100000000000x40";
                  }
                ];
                alert_rule_test = [
                  (at 24 [ ])
                  (at 25 [ "zroot/root/podman" ])
                ];
              }
            ];
          }
        );
      datasetQuotaThresholdYaml = pkgs.writeText "fleet-alert-rules-dataset-quota-threshold.yaml" (
        mutateText "datasetQuotaThreshold" "(vanixiets_zfs_dataset_quota_bytes) > 0.85"
          "(vanixiets_zfs_dataset_quota_bytes) > 0.95"
          rules.yaml
      );

      # PromQL's own semantics for ZfsPoolErrors over minute samples of
      # zpool-probe's error series, which carry the scrape's job label the
      # rule's `max by` drops. magnetite's zroot lists one data error from
      # minute 5, its device counters at zero, as after 2026-11-27's reset:
      # pending at 14 min, firing at 15. cinnabar's zroot lists none and
      # counts one checksum error from minute 20: firing at 30. pyrite's
      # zroot reports zero throughout and never fires. The mutant
      # zpoolErrorsThreshold, both thresholds raised to 1, must fail it.
      zpoolErrorsTest =
        rulesFile:
        let
          series = name: host: ''${name}{host_name="${host}",zpool="zroot",job="node"}'';
          at = minutes: hosts: {
            eval_time = "${toString minutes}m";
            alertname = "ZfsPoolErrors";
            exp_alerts = map (host: {
              exp_labels = {
                host_name = host;
                zpool = "zroot";
                severity = "warning";
              };
              exp_annotations = (ruleNamed "ZfsPoolErrors").annotations;
            }) hosts;
          };
        in
        pkgs.writeText "fleet-alert-zpool-errors-test.yaml" (
          builtins.toJSON {
            rule_files = [ "${rulesFile}" ];
            evaluation_interval = "1m";
            tests = [
              {
                interval = "1m";
                input_series = [
                  {
                    series = series "vanixiets_zpool_data_errors" "magnetite";
                    values = "0x4 1x40";
                  }
                  {
                    series = series "vanixiets_zpool_device_errors" "magnetite";
                    values = "0x45";
                  }
                  {
                    series = series "vanixiets_zpool_data_errors" "cinnabar";
                    values = "0x45";
                  }
                  {
                    series = series "vanixiets_zpool_device_errors" "cinnabar";
                    values = "0x19 1x25";
                  }
                  {
                    series = series "vanixiets_zpool_data_errors" "pyrite";
                    values = "0x45";
                  }
                  {
                    series = series "vanixiets_zpool_device_errors" "pyrite";
                    values = "0x45";
                  }
                ];
                alert_rule_test = [
                  (at 14 [ ])
                  (at 15 [ "magnetite" ])
                  (at 29 [ "magnetite" ])
                  (at 30 [
                    "cinnabar"
                    "magnetite"
                  ])
                ];
              }
            ];
          }
        );
      zpoolErrorsThresholdYaml = pkgs.writeText "fleet-alert-rules-zpool-errors-threshold.yaml" (
        mutateText "zpoolErrorsThreshold" (builtins.toJSON (ruleNamed "ZfsPoolErrors").expr)
          (builtins.toJSON "max by (host_name, zpool) (vanixiets_zpool_data_errors) > 1 or max by (host_name, zpool) (vanixiets_zpool_device_errors) > 1")
          rules.yaml
      );

      # PromQL's own semantics for NixDaemonWorkerStuck over minute samples
      # of the probes' worker age, which carry the scrape's job label. One
      # host's worker ages 60 s a minute from 14280 s: 14400 at minute 2
      # does not fire, 14460 at minute 3 does, with no pending. Another
      # host's idle 0 never fires. The mutant
      # workerStuckThreshold, 14460, must fail it.
      workerStuckTest =
        rulesFile:
        let
          at = minutes: hosts: {
            eval_time = "${toString minutes}m";
            alertname = "NixDaemonWorkerStuck";
            exp_alerts = map (host: {
              exp_labels = {
                host_name = host;
                job = "node";
                severity = "warning";
              };
              exp_annotations = (ruleNamed "NixDaemonWorkerStuck").annotations;
            }) hosts;
          };
        in
        pkgs.writeText "fleet-alert-worker-stuck-test.yaml" (
          builtins.toJSON {
            rule_files = [ "${rulesFile}" ];
            evaluation_interval = "1m";
            tests = [
              {
                interval = "1m";
                input_series = [
                  {
                    series = ''nix_daemon_busy_worker_age_seconds{host_name="stibnite",job="node"}'';
                    values = "14280+60x10";
                  }
                  {
                    series = ''nix_daemon_busy_worker_age_seconds{host_name="magnetite",job="node"}'';
                    values = "0x10";
                  }
                ];
                alert_rule_test = [
                  (at 2 [ ])
                  (at 3 [ "stibnite" ])
                  (at 10 [ "stibnite" ])
                ];
              }
            ];
          }
        );
      workerStuckThresholdYaml = pkgs.writeText "fleet-alert-rules-worker-stuck-threshold.yaml" (
        mutateText "workerStuckThreshold" (builtins.toJSON (ruleNamed "NixDaemonWorkerStuck")
          .expr) (builtins.toJSON "nix_daemon_busy_worker_age_seconds > 14460") rules.yaml
      );

      # The series is 1 for 19 minutes on one host, all the time on another,
      # and never on a third.
      startUpTest =
        rulesFile:
        let
          at = minutes: hosts: {
            eval_time = "${toString minutes}m";
            alertname = "RestartChangesSystem";
            exp_alerts = map (host: {
              exp_labels = {
                host_name = host;
                job = "node";
                severity = "warning";
              };
              exp_annotations = (ruleNamed "RestartChangesSystem").annotations;
            }) hosts;
          };
        in
        pkgs.writeText "fleet-alert-start-up-test.yaml" (
          builtins.toJSON {
            rule_files = [ "${rulesFile}" ];
            evaluation_interval = "1m";
            tests = [
              {
                interval = "1m";
                input_series =
                  lib.mapAttrsToList
                    (host: values: {
                      series = ''vanixiets_restart_changes_system{host_name="${host}",job="node"}'';
                      inherit values;
                    })
                    {
                      cinnabar = "1x18 0x20";
                      magnetite = "1x40";
                      pyrite = "0x40";
                    };
                alert_rule_test = [
                  (at 19 [ ])
                  (at 20 [ "magnetite" ])
                  (at 40 [ "magnetite" ])
                ];
              }
            ];
          }
        );
      startUpSoonYaml = pkgs.writeText "fleet-alert-rules-start-up-soon.yaml" (
        builtins.toJSON {
          groups = map (
            g:
            g
            // {
              rules = map (
                r: r // lib.optionalAttrs (r.alert == "RestartChangesSystem") { for = "10m"; }
              ) g.rules;
            }
          ) (builtins.fromJSON (tableOf { }).yaml).groups;
        }
      );

      # The rules hold their dates as constants, so the test reads no series
      # and moves the clock instead: day n is n days after 1970-01-01.
      secretEndsRulesYaml = pkgs.writeText "fleet-alert-secret-ends-rules.yaml" secretEndsYaml;
      secretEndsYaml = builtins.toJSON {
        groups = map (
          g:
          g
          // {
            rules = lib.filter (r: lib.hasPrefix "SecretValue" r.alert) g.rules;
          }
        ) (builtins.fromJSON (tableOf { }).yaml).groups;
      };
      secretEndsTest =
        rulesFile:
        let
          day20260101 = 20454;
          day20280229 = 21243;
          at = day: alertname: ids: {
            eval_time = "${toString day}d";
            inherit alertname;
            exp_alerts = map (id: {
              exp_labels = {
                secret = id;
                ends = fixtureSecretEnds.${id};
                severity = "warning";
              };
              exp_annotations = (ruleNamed alertname).annotations;
            }) ids;
          };
          passed = [
            "vars:fixture-passed"
            "vars:fixture-today"
          ];
          beforeLeapDay = lib.remove "vars:fixture/leap-day" (builtins.attrNames fixtureSecretEnds);
        in
        pkgs.writeText "fleet-alert-secret-ends-test.yaml" (
          builtins.toJSON {
            rule_files = [ "${rulesFile}" ];
            evaluation_interval = "1d";
            tests = [
              {
                interval = "1d";
                input_series = [ ];
                alert_rule_test = [
                  (at day20260101 "SecretValueEndsSoon" (
                    passed
                    ++ [
                      "sops:fixture-in-13-days"
                      "legacy:secrets/fixture.yaml#in-14-days"
                    ]
                  ))
                  (at day20260101 "SecretValueEnded" passed)
                  (at (day20280229 - 15) "SecretValueEndsSoon" beforeLeapDay)
                  (at (day20280229 - 14) "SecretValueEndsSoon" (builtins.attrNames fixtureSecretEnds))
                  (at (day20280229 - 1) "SecretValueEnded" beforeLeapDay)
                  (at day20280229 "SecretValueEnded" (builtins.attrNames fixtureSecretEnds))
                ];
              }
            ];
          }
        );
      secretEndsMutants =
        lib.mapAttrs
          (
            name: change:
            pkgs.writeText "fleet-alert-${name}.yaml" (mutateText name change.from change.to secretEndsYaml)
          )
          {
            endsSoonLater = {
              from = "/ 86400) <= 14";
              to = "/ 86400) <= 12";
            };
            endsSoonEarlier = {
              from = "/ 86400) <= 14";
              to = "/ 86400) <= 15";
            };
            endedDayLate = {
              from = "/ 86400) >= 0";
              to = "/ 86400) >= 1";
            };
          };

      # --- R2 usage (track-r2-usage design D7, D8) ------------------------------

      r2Series =
        name: labels:
        "${name}{${
          lib.concatStringsSep "," (
            lib.mapAttrsToList (k: v: ''${k}="${v}"'') ({ host_name = "magnetite"; } // labels)
          )
        }}";
      r2Alerts = alert: minutes: labelSets: {
        eval_time = "${toString minutes}m";
        alertname = alert;
        exp_alerts = map (labels: {
          exp_labels = labels // {
            severity = (ruleNamed alert).severity;
          };
          exp_annotations = (ruleNamed alert).annotations;
        }) labelSets;
      };
      r2Test =
        name: interval: input_series: alert_rule_test: rulesFile:
        pkgs.writeText "fleet-alert-${name}-test.yaml" (
          builtins.toJSON {
            rule_files = [ "${rulesFile}" ];
            evaluation_interval = interval;
            tests = [ { inherit interval input_series alert_rule_test; } ];
          }
        );
      # A mutant that replaces one rule's whole expression.
      r2Mutant =
        name: alert: expr: text:
        pkgs.writeText "fleet-alert-rules-${name}.yaml" (
          mutateText name (builtins.toJSON (ruleNamed alert).expr) (builtins.toJSON expr) text
        );

      # F74: one upload pending in sciexp-nix-cache from minute 0, none in
      # sciexp; R2MultipartUploadPending is pending at 23 h 50 min and fires
      # sciexp-nix-cache's at 24 h 10 min. The mutant moreThanOne, reading
      # "pending uploads" as more than one, must fail it.
      r2PendingTest =
        r2Test "r2-pending" "10m"
          [
            {
              series = r2Series "vanixiets_r2_bucket_pending_uploads" { bucket = "sciexp-nix-cache"; };
              values = "1x160";
            }
            {
              series = r2Series "vanixiets_r2_bucket_pending_uploads" { bucket = "sciexp"; };
              values = "0x160";
            }
          ]
          [
            (r2Alerts "R2MultipartUploadPending" 1430 [ ])
            (r2Alerts "R2MultipartUploadPending" 1450 [
              {
                host_name = "magnetite";
                bucket = "sciexp-nix-cache";
              }
            ])
          ];
      moreThanOneYaml =
        r2Mutant "moreThanOne" "R2MultipartUploadPending" "vanixiets_r2_bucket_pending_uploads > 1"
          rules.yaml;

      # D4: a 30-day billing period from time 0; class A grows 1,700 an hour
      # over two buckets (1.22M projected), class B 12,000 an hour (8.64M
      # projected), and 310 GB stored. At 12 h only storage fires: the elapsed
      # time is held at a day, so 20,400 class A operations project to
      # 612,000. At 10 d 2 h class A fires too, at 411,400 so far. The
      # mutant noProjection compares the operations so far and must miss
      # class A at 10 d 2 h; noClamp divides by the bare elapsed time and
      # must fire class A at 12 h.
      r2CostTest =
        r2Test "r2-cost" "1h"
          [
            {
              series = r2Series "vanixiets_r2_billing_period_start_timestamp_seconds" { };
              values = "0x300";
            }
            {
              series = r2Series "vanixiets_r2_billing_period_end_timestamp_seconds" { };
              values = "2592000x300";
            }
            {
              series = r2Series "vanixiets_r2_operations" {
                bucket = "sciexp";
                class = "A";
              };
              values = "0+1000x300";
            }
            {
              series = r2Series "vanixiets_r2_operations" {
                bucket = "sciexp-nix-cache";
                class = "A";
              };
              values = "0+700x300";
            }
            {
              series = r2Series "vanixiets_r2_operations" {
                bucket = "sciexp-nix-cache";
                class = "B";
              };
              values = "0+12000x300";
            }
            {
              series = r2Series "vanixiets_r2_bucket_payload_bytes" { bucket = "sciexp-nix-cache"; };
              values = "309000000000x300";
            }
            {
              series = r2Series "vanixiets_r2_bucket_metadata_bytes" { bucket = "sciexp-nix-cache"; };
              values = "1000000000x300";
            }
          ]
          [
            (r2Alerts "R2CostProjected" 720 [ { class = "storage"; } ])
            (r2Alerts "R2CostProjected" 14520 [
              { class = "A"; }
              { class = "storage"; }
            ])
          ];
      r2CostExpr = (ruleNamed "R2CostProjected").expr;
      noProjectionYaml = r2Mutant "noProjection" "R2CostProjected" (builtins.replaceStrings
        [
          " * scalar(max(vanixiets_r2_billing_period_end_timestamp_seconds) - max(vanixiets_r2_billing_period_start_timestamp_seconds)) / scalar(clamp_min(time() - max(vanixiets_r2_billing_period_start_timestamp_seconds), 86400))"
        ]
        [ "" ]
        r2CostExpr
      ) rules.yaml;
      noClampYaml = r2Mutant "noClamp" "R2CostProjected" (builtins.replaceStrings
        [ "scalar(clamp_min(time() - max(vanixiets_r2_billing_period_start_timestamp_seconds), 86400))" ]
        [ "scalar(time() - max(vanixiets_r2_billing_period_start_timestamp_seconds))" ]
        r2CostExpr
      ) rules.yaml;

      # D7: 35 days of hourly sizes. spiky grows 1 GB a day for 28 days,
      # then 20 GB a day; steady grows 2 GB a day throughout; young appears
      # 3 days before the end and grows 5 GB a day. At 700 h nothing fires;
      # at 839 h only spiky does (its 7-day fit 140 GB a week against a
      # 30-day fit of 25), steady's windows agree, and young's hold the same
      # samples. The mutant noBaseline, the 1 GB a week floor alone, must
      # fire steady and young too.
      r2GrowthTest =
        r2Test "r2-growth" "1h"
          [
            {
              series = r2Series "vanixiets_r2_bucket_payload_bytes" { bucket = "spiky"; };
              values = "0+41666667x672 28833333557+833333333x166";
            }
            {
              series = r2Series "vanixiets_r2_bucket_payload_bytes" { bucket = "steady"; };
              values = "0+83333333x839";
            }
            {
              series = r2Series "vanixiets_r2_bucket_payload_bytes" { bucket = "young"; };
              values = "_x767 0+208333333x71";
            }
          ]
          [
            (r2Alerts "R2BucketGrowthAnomalous" (700 * 60) [ ])
            (r2Alerts "R2BucketGrowthAnomalous" (839 * 60) [
              {
                host_name = "magnetite";
                bucket = "spiky";
              }
            ])
          ];
      noBaselineYaml =
        r2Mutant "noBaseline" "R2BucketGrowthAnomalous"
          "deriv(vanixiets_r2_bucket_payload_bytes[7d]) * 604800 > 1000000000"
          rules.yaml;

      # F87, rendered with the fixture bucket fixture-external listed in
      # externalBuckets, `for` being 4 h: sciexp, declared, never fires;
      # scratch, in neither list, fires at 4 h; fixture-external is empty
      # until 100 min, then holds 3 objects and fires at 5 h 40 min;
      # gone-bucket, in neither list, is reported for 2 h 40 min and then
      # dropped by the poller, as omicsberg was polled after its deletion,
      # and never fires. The mutant noExclusion loses the declared list and
      # must fire sciexp; externalIgnored drops the non-empty arm and must
      # miss fixture-external; forOneHour, the rule before its `for` covered
      # the poller's freshness bound, must fire gone-bucket at 150 min.
      r2ExternalRules = self.lib.fleetAlertRules {
        inherit lib hosts;
        r2ExternalBuckets.fixture-external = "a fixture: empty, owned elsewhere";
      };
      r2ExternalRulesYaml = pkgs.writeText "fleet-alert-rules-r2-external.yaml" r2ExternalRules.yaml;
      r2UndeclaredExpr =
        (lib.findFirst (
          r: r.alert == "R2BucketUndeclared"
        ) (throw "no R2BucketUndeclared") r2ExternalRules.rules).expr;
      r2UndeclaredMutant =
        name: expr:
        pkgs.writeText "fleet-alert-rules-${name}.yaml" (
          mutateText name (builtins.toJSON r2UndeclaredExpr) (builtins.toJSON expr) r2ExternalRules.yaml
        );
      r2UndeclaredTest =
        r2Test "r2-undeclared" "10m"
          [
            {
              series = r2Series "vanixiets_r2_bucket_payload_bytes" { bucket = "sciexp"; };
              values = "1x40";
            }
            {
              series = r2Series "vanixiets_r2_bucket_payload_bytes" { bucket = "scratch"; };
              values = "5x40";
            }
            {
              series = r2Series "vanixiets_r2_bucket_payload_bytes" { bucket = "fixture-external"; };
              values = "0x40";
            }
            {
              series = r2Series "vanixiets_r2_bucket_objects" { bucket = "fixture-external"; };
              values = "0x9 3x31";
            }
            {
              series = r2Series "vanixiets_r2_bucket_payload_bytes" { bucket = "gone-bucket"; };
              values = "0x15 _x25";
            }
          ]
          [
            (r2Alerts "R2BucketUndeclared" 150 [ ])
            (r2Alerts "R2BucketUndeclared" 250 [ { bucket = "scratch"; } ])
            (r2Alerts "R2BucketUndeclared" 350 [
              { bucket = "fixture-external"; }
              { bucket = "scratch"; }
            ])
          ];
      forOneHourYaml = pkgs.writeText "fleet-alert-rules-for-one-hour.yaml" (
        mutateText "forOneHour" ''${builtins.toJSON r2UndeclaredExpr},"for":"4h"''
          ''${builtins.toJSON r2UndeclaredExpr},"for":"1h"''
          r2ExternalRules.yaml
      );
      noExclusionYaml = r2UndeclaredMutant "noExclusion" (
        mutateText "noExclusion" ''bucket!~"${lib.concatStringsSep "|" self.lib.r2Usage.declaredBuckets}|''
          ''bucket!~"''
          r2UndeclaredExpr
      );
      externalIgnoredYaml = r2UndeclaredMutant "externalIgnored" (
        lib.head (
          lib.splitString " or count by (bucket) (vanixiets_r2_bucket_payload_bytes{bucket=~" r2UndeclaredExpr
        )
      );

      # D7: the poll's last success advances every 10 min to 2 h, then stops;
      # it is exactly 2 h old at 4 h, R2UsageStale is pending at 4 h 10 min
      # and fires at 4 h 20 min. The mutant r2StaleThreshold, ten times the
      # threshold, must fail it.
      r2StaleTest =
        r2Test "r2-stale" "10m"
          [
            {
              series = r2Series "vanixiets_r2_last_success_timestamp_seconds" { };
              values = "0+600x12 7200x30";
            }
          ]
          [
            (r2Alerts "R2UsageStale" 250 [ ])
            (r2Alerts "R2UsageStale" 260 [ { host_name = "magnetite"; } ])
          ];
      r2StaleThresholdYaml =
        r2Mutant "r2StaleThreshold" "R2UsageStale"
          "time() - vanixiets_r2_last_success_timestamp_seconds > 72000"
          rules.yaml;

      # The last success of fleet-records stops at 2 h, is an hour old at 3 h
      # and fires at 3 h 11 min.
      fleetRecordsStaleTest =
        r2Test "fleet-records-stale" "1m"
          [
            {
              series = r2Series self.lib.fleetRecords.seriesName { };
              values = "0+60x120 7200x90";
            }
          ]
          [
            (r2Alerts "FleetRecordsStale" 190 [ ])
            (r2Alerts "FleetRecordsStale" 191 [ { host_name = "magnetite"; } ])
          ];
      fleetRecordsThresholdYaml =
        r2Mutant "fleetRecordsThreshold" "FleetRecordsStale"
          "time() - ${self.lib.fleetRecords.seriesName} > 36000"
          rules.yaml;

      # Each regulator passes on the rendered rules, and fails on each of its
      # mutants.
      r2Cases = [
        {
          test = r2PendingTest;
          rulesFile = rulesYaml;
          mutants.moreThanOne = moreThanOneYaml;
        }
        {
          test = r2CostTest;
          rulesFile = rulesYaml;
          mutants = {
            noProjection = noProjectionYaml;
            noClamp = noClampYaml;
          };
        }
        {
          test = r2GrowthTest;
          rulesFile = rulesYaml;
          mutants.noBaseline = noBaselineYaml;
        }
        {
          test = r2UndeclaredTest;
          rulesFile = r2ExternalRulesYaml;
          mutants = {
            noExclusion = noExclusionYaml;
            externalIgnored = externalIgnoredYaml;
            forOneHour = forOneHourYaml;
          };
        }
        {
          test = r2StaleTest;
          rulesFile = rulesYaml;
          mutants.r2StaleThreshold = r2StaleThresholdYaml;
        }
        {
          test = fleetRecordsStaleTest;
          rulesFile = rulesYaml;
          mutants.fleetRecordsThreshold = fleetRecordsThresholdYaml;
        }
      ];
      r2PromtoolRehearsal =
        pkgs.runCommand "fleet-alert-r2-promtool"
          {
            nativeBuildInputs = [ pkgs.prometheus.cli ];
            meta.description = "track-r2-usage D4, D7, D8, F74, F87: the five R2 rules fire as their cases say, and each mutant fails its case";
          }
          (
            ''
              set -euo pipefail
              promtool check rules ${r2ExternalRulesYaml}
            ''
            + lib.concatMapStrings (
              c:
              ''
                promtool test rules ${c.test c.rulesFile}
              ''
              + lib.concatStrings (
                lib.mapAttrsToList (name: mutant: ''
                  if promtool test rules ${c.test mutant} > ${name}.log 2>&1; then
                    cat ${name}.log
                    echo "FAIL: the R2 test accepted the ${name} mutant" >&2
                    exit 1
                  fi
                  cat ${name}.log
                  echo "mutant ${name} rejected"
                '') c.mutants
              )
            ) r2Cases
            + ''
              touch "$out"
            ''
          );

      promtoolRehearsal =
        pkgs.runCommand "fleet-alert-promtool"
          {
            nativeBuildInputs = [ pkgs.prometheus.cli ];
            meta.description = "Every rendered rule parses as PromQL, and a malformed expression is rejected; PostgresqlCollationDrift fires on a drifted database only; SystemdUnitRestartLoop holds while a looped unit stays failed; SystemdUnitFailed and LaunchdJobFailed fire for a unit or job on the hosts that do not notify it only; OmnigraphNotServing fires after 5 min not serving; OmnigraphBackupStale fires 36 h 10 min after the last backup; ZfsPoolErrors fires 10 min after a data or device error; ZfsPoolCapacityWarn, ZfsPoolCapacityCritical and ZfsDatasetQuotaFilling fire after their `for` above their thresholds";
          }
          ''
            set -euo pipefail
            promtool check rules ${rulesYaml}
            promtool test rules ${backupStaleTest rulesYaml}
            if promtool test rules ${backupStaleTest staleThresholdYaml} > stale-threshold.log 2>&1; then
              cat stale-threshold.log
              echo "FAIL: the backup stale test accepted the staleThreshold mutant" >&2
              exit 1
            fi
            cat stale-threshold.log
            echo "mutant staleThreshold rejected"
            promtool test rules ${notServingTest rulesYaml}
            if promtool test rules ${notServingTest notServingForYaml} > not-serving-for.log 2>&1; then
              cat not-serving-for.log
              echo "FAIL: the omnigraph not-serving test accepted the notServingFor mutant" >&2
              exit 1
            fi
            cat not-serving-for.log
            echo "mutant notServingFor rejected"
            promtool test rules ${omnigraphBackupStaleTest rulesYaml}
            if promtool test rules ${omnigraphBackupStaleTest omnigraphStaleThresholdYaml} > omnigraph-stale-threshold.log 2>&1; then
              cat omnigraph-stale-threshold.log
              echo "FAIL: the omnigraph backup stale test accepted the omnigraphStaleThreshold mutant" >&2
              exit 1
            fi
            cat omnigraph-stale-threshold.log
            echo "mutant omnigraphStaleThreshold rejected"
            if promtool check rules ${malformedYaml} > malformed.log 2>&1; then
              cat malformed.log
              echo "FAIL: promtool accepted the malformed-expression mutant" >&2
              exit 1
            fi
            cat malformed.log
            echo "mutant malformedExpression rejected"
            promtool test rules ${collationDriftTest rulesYaml}
            if promtool test rules ${collationDriftTest driftAnyValueYaml} > drift-any-value.log 2>&1; then
              cat drift-any-value.log
              echo "FAIL: the collation drift test accepted the driftAnyValue mutant" >&2
              exit 1
            fi
            cat drift-any-value.log
            echo "mutant driftAnyValue rejected"
            promtool test rules ${restartLoopTest rulesYaml}
            if promtool test rules ${restartLoopTest windowOnlyYaml} > window-only.log 2>&1; then
              cat window-only.log
              echo "FAIL: the restart loop test accepted the windowOnly mutant" >&2
              exit 1
            fi
            cat window-only.log
            echo "mutant windowOnly rejected"
            promtool test rules ${unitFailedTest unitFailedYaml}
            promtool test rules ${jobFailedTest jobFailedYaml}
            promtool test rules ${activationTest rulesYaml}
            ${lib.concatStrings (
              lib.mapAttrsToList (name: mutant: ''
                if promtool test rules ${activationTest mutant} > ${name}.log 2>&1; then
                  cat ${name}.log
                  echo "FAIL: the activation test accepted the ${name} mutant" >&2
                  exit 1
                fi
                echo "mutant ${name} rejected"
              '') activationMutants
            )}
            ${lib.concatMapStrings
              (c: ''
                if promtool test rules ${c.test c.mutant} > ${c.name}.log 2>&1; then
                  cat ${c.name}.log
                  echo "FAIL: the ${c.alert} test accepted the ${c.name} mutant" >&2
                  exit 1
                fi
                cat ${c.name}.log
                echo "mutant ${c.name} rejected"
              '')
              [
                {
                  alert = "SystemdUnitFailed";
                  test = unitFailedTest;
                  name = "notifiedAnywhere";
                  mutant = notifiedAnywhereYaml;
                }
                {
                  alert = "SystemdUnitFailed";
                  test = unitFailedTest;
                  name = "unlistedHostIgnored";
                  mutant = unlistedHostIgnoredYaml;
                }
                {
                  alert = "LaunchdJobFailed";
                  test = jobFailedTest;
                  name = "jobNotifiedAnywhere";
                  mutant = jobNotifiedAnywhereYaml;
                }
                {
                  alert = "LaunchdJobFailed";
                  test = jobFailedTest;
                  name = "unlistedMacIgnored";
                  mutant = unlistedMacIgnoredYaml;
                }
              ]
            }
            ${lib.concatMapStrings
              (c: ''
                promtool test rules ${c.test rulesYaml}
                if promtool test rules ${c.test c.mutant} > ${c.name}.log 2>&1; then
                  cat ${c.name}.log
                  echo "FAIL: the ${c.alert} test accepted the ${c.name} mutant" >&2
                  exit 1
                fi
                cat ${c.name}.log
                echo "mutant ${c.name} rejected"
              '')
              [
                {
                  alert = "ZfsPoolErrors";
                  test = zpoolErrorsTest;
                  name = "zpoolErrorsThreshold";
                  mutant = zpoolErrorsThresholdYaml;
                }
                {
                  alert = "ZfsPoolCapacityWarn";
                  test = zpoolCapacityTest "ZfsPoolCapacityWarn";
                  name = "zpoolWarnThreshold";
                  mutant = zpoolWarnThresholdYaml;
                }
                {
                  alert = "ZfsPoolCapacityCritical";
                  test = zpoolCapacityTest "ZfsPoolCapacityCritical";
                  name = "zpoolCriticalThreshold";
                  mutant = zpoolCriticalThresholdYaml;
                }
                {
                  alert = "ZfsDatasetQuotaFilling";
                  test = datasetQuotaTest;
                  name = "datasetQuotaThreshold";
                  mutant = datasetQuotaThresholdYaml;
                }
                {
                  alert = "NixDaemonWorkerStuck";
                  test = workerStuckTest;
                  name = "workerStuckThreshold";
                  mutant = workerStuckThresholdYaml;
                }
                {
                  alert = "RestartChangesSystem";
                  test = startUpTest;
                  name = "startUpSoon";
                  mutant = startUpSoonYaml;
                }
              ]
            }
            promtool check rules ${secretEndsRulesYaml}
            promtool test rules ${secretEndsTest secretEndsRulesYaml}
            ${lib.concatStrings (
              lib.mapAttrsToList (name: mutant: ''
                if promtool test rules ${secretEndsTest mutant} > ${name}.log 2>&1; then
                  cat ${name}.log
                  echo "FAIL: the secret end date test accepted the ${name} mutant" >&2
                  exit 1
                fi
                cat ${name}.log
                echo "mutant ${name} rejected"
              '') secretEndsMutants
            )}
            touch "$out"
          '';

      # --- fixture legs -------------------------------------------------------

      fixturePassword = "00112233445566778899aabbccddeeff"; # gitleaks:allow
      fixtureCredentials = pkgs.runCommand "fleet-alert-fixture-credentials" { } ''
        mkdir "$out"
        printf '%s' ${fixturePassword} > "$out/regulator-password"
        printf '%s' tk_fixture00000000000000000000000 > "$out/alerter-token"
      '';

      # Records each call as { topic, message, headers, tokenFile,
      # transitionLines }, the last the transition file's line count when the
      # call came, and exits with FLEET_ALERT_POST_STATUS. An alert post it
      # refuses goes to FLEET_ALERT_POSTS.refused as its title, answered as
      # curl does under -f and -w '%{http_code}' with FLEET_ALERT_REFUSE:
      # each post past the run's first FLEET_ALERT_REFUSE_AFTER, or each whose
      # title holds FLEET_ALERT_REFUSE_TITLE.
      ntfySendStub = pkgs.writeShellScriptBin "ntfy-send" ''
        set -euo pipefail
        message=$1
        topic=$2
        shift 2
        headers=()
        while [ "$#" -gt 0 ]; do
          if [ "$1" = -H ]; then
            headers+=("$2")
            shift 2
          else
            shift
          fi
        done
        if [ -n "''${FLEET_ALERT_REFUSE:-}" ] && [ "$topic" != fleet-heartbeat ]; then
          if [ "$(wc -l < "$FLEET_ALERT_POSTS")" -ge "''${FLEET_ALERT_REFUSE_AFTER:-1000}" ] \
            || [[ "''${headers[0]}" == *"''${FLEET_ALERT_REFUSE_TITLE:-no such title}"* ]]; then
            printf '%s\n' "''${headers[0]}" >> "$FLEET_ALERT_POSTS.refused"
            printf '%s' "$FLEET_ALERT_REFUSE"
            [ "$FLEET_ALERT_REFUSE" != 000 ] || exit 7
            exit 22
          fi
        fi
        lines=0
        if [ -n "''${FLEET_ALERT_TRANSITIONS:-}" ] && [ -e "$FLEET_ALERT_TRANSITIONS" ]; then
          lines=$(wc -l < "$FLEET_ALERT_TRANSITIONS")
        fi
        ${lib.getExe pkgs.jq} -nc --arg topic "$topic" --arg message "$message" \
          --arg tokenFile "''${NTFY_TOKEN_FILE:-}" --argjson transitionLines "$lines" \
          '{topic: $topic, message: $message, headers: $ARGS.positional, tokenFile: $tokenFile, transitionLines: $transitionLines}' \
          --args "''${headers[@]}" >> "$FLEET_ALERT_POSTS"
        exit "''${FLEET_ALERT_POST_STATUS:-0}"
      '';

      cinnabar = self.nixosConfigurations.cinnabar.config;

      # The dead-man (tasks.md 5.1; design D12, "Failure path"; ADR-009 R9.3,
      # R9.4), built from the function cinnabar deploys with the recording
      # ntfy-send, and run against the configuration rendered from the
      # module's defaults with only ntfyUrl and stateFile pointed at the
      # sandbox.
      deadmanRehearsed = self.lib.fleetAlertDeadman pkgs { ntfySend = lib.getExe ntfySendStub; };
      deadmanConfigFile = pkgs.writeText "fleet-deadman.json" (
        builtins.toJSON (self.lib.fleetAlertDeadmanConfig { })
      );
      deadmanSampledConfigFile = pkgs.writeText "fleet-deadman-sampled.json" (
        builtins.toJSON (self.lib.fleetAlertDeadmanConfig { samplerStatusFiles = [ "sampled.json" ]; })
      );

      # R9.4's build-time negative control: a dead-man that passes any HTTP
      # answer to its probe. --replace-fail proves the edit hit the script.
      deadmanProbeMutant = pkgs.runCommand "fleet-deadman-probe-mutant" { } ''
        mkdir -p "$out/bin"
        cp ${lib.getExe deadmanRehearsed} "$out/bin/fleet-deadman"
        chmod +w "$out/bin/fleet-deadman"
        substituteInPlace "$out/bin/fleet-deadman" \
          --replace-fail '[ "$probe" != 403 ]' '[ "$probe" = 000 ]'
      '';

      # HostStreamsSilent's negative control: a dead-man that counts a
      # host silent after a clean stop.
      deadmanSilenceMutant = pkgs.runCommand "fleet-deadman-silence-mutant" { } ''
        mkdir -p "$out/bin"
        cp ${lib.getExe deadmanRehearsed} "$out/bin/fleet-deadman"
        chmod +w "$out/bin/fleet-deadman"
        substituteInPlace "$out/bin/fleet-deadman" \
          --replace-fail 'select(.silent == true and .ended != true)' 'select(.silent == true)'
      '';

      # The legs take the dead-man executable and fail at the first broken
      # expectation, printing `FAIL: <leg>`; the stand-in serves
      # binwiederhier/ntfy@v2.28.0's answers (ntfy_stub.py).
      deadmanLegs = pkgs.writeShellScript "fleet-deadman-legs" ''
        set -euo pipefail
        deadman="$1"
        work=$(mktemp -d)
        export FLEET_ALERT_POSTS="$work/posts" NTFY_TOKEN_FILE="${fixtureCredentials}/alerter-token"
        touch "$FLEET_ALERT_POSTS"
        hb_topic=$(jq -er .heartbeatTopic ${deadmanConfigFile})
        alert_topic=$(jq -er .topic ${deadmanConfigFile})
        host=$(jq -er .evaluatorHost ${deadmanConfigFile})
        empty="$work/empty.jsonl"
        : > "$empty"
        heartbeat="$work/heartbeat.jsonl"
        jq -nc --arg t "$hb_topic" '{id: "hb1", time: 1000, expires: 44200, event: "message", topic: $t, message: "ok 1000", priority: 1}' > "$heartbeat"

        stub_pid=
        stop_stub() {
          if [ -n "$stub_pid" ]; then
            kill "$stub_pid"
            wait "$stub_pid" || true
            stub_pid=
          fi
        }
        trap stop_stub EXIT
        fail() {
          echo "FAIL: $*" >&2
          sed 's/^/  request: /' "$work/requests" >&2
          sed 's/^/  post: /' "$FLEET_ALERT_POSTS" >&2
          exit 1
        }
        reset() {
          rm -f "$work/state.json"
          : > "$FLEET_ALERT_POSTS"
        }
        # run PROBE_STATUS|closed POLL_STATUS POLL_BODY NOW [POST_STATUS]:
        # one dead-man run; its exit status in $code.
        run() {
          local url
          : > "$work/requests"
          if [ "$1" = closed ]; then
            url=http://127.0.0.1:9
          else
            rm -f "$work/port"
            python3 ${./fleet-alert/ntfy_stub.py} --topic "$hb_topic" --probe-status "$1" --poll-status "$2" \
              --poll-body "$3" --port-file "$work/port" --log "$work/requests" &
            stub_pid=$!
            for _ in $(seq 100); do [ -s "$work/port" ] && break; sleep 0.1; done
            [ -s "$work/port" ] || fail "ntfy stub did not start"
            url="http://127.0.0.1:$(cat "$work/port")"
          fi
          jq --arg url "$url" --arg state "$work/state.json" --arg sampled "$work/sampled.json" \
            '.ntfyUrl = $url | .stateFile = $state | if has("samplerStatusFiles") then .samplerStatusFiles = [$sampled] else . end' \
            "$config_file" > "$work/config.json"
          code=0
          FLEET_DEADMAN_CONFIG="$work/config.json" FLEET_ALERT_NOW="$4" FLEET_ALERT_POST_STATUS="''${5:-0}" \
            "$deadman" > "$work/out" 2>&1 || code=$?
          stop_stub
          sed 's/^/    /' "$work/out"
        }
        # posts TITLE: posts with that title, priority high (critical), the
        # alert topic and the token file.
        posts() {
          jq -s --arg title "Title: $1" --arg topic "$alert_topic" --arg token "$NTFY_TOKEN_FILE" \
            '[.[] | select(any(.headers[]; . == $title) and any(.headers[]; . == "Priority: high") and .topic == $topic and .tokenFile == $token)] | length' \
            "$FLEET_ALERT_POSTS"
        }
        total() { jq -s length "$FLEET_ALERT_POSTS"; }
        probe_line="POST /$hb_topic? auth=no"
        poll_line="GET /$hb_topic/json?poll=1&since=10m auth=no"
        firing="[FIRING] AlertEvaluatorSilent $host"
        resolved="[RESOLVED] AlertEvaluatorSilent $host"

        config_file=${deadmanConfigFile}
        reset
        run 403 200 "$heartbeat" 1000
        [ "$code" = 0 ] || fail "a refused probe and one heartbeat: exit $code, expected 0"
        [ "$(cat "$work/requests")" = "$probe_line"$'\n'"$poll_line" ] \
          || fail "a refused probe and one heartbeat: requests are not the anonymous probe then the anonymous poll"
        grep -qxF "fleet-deadman: R9.4 probe refused with HTTP 403" "$work/out" || fail "no probe-refused line"
        [ "$(total)" = 0 ] || fail "a heartbeat in the window raised a post"
        echo "ok: a refused probe and one heartbeat exit 0 with no post"

        for status in 200 500 closed; do
          reset
          run "$status" 200 "$heartbeat" 1000
          [ "$code" != 0 ] || fail "an anonymous publish answered $status exited 0"
          answered=$([ "$status" = closed ] && echo 000 || echo "$status")
          grep -qF "answered HTTP $answered, expected 403" "$work/out" || fail "probe answered $status: no R9.4 failure line"
          if [ "$status" != closed ]; then
            [ "$(cat "$work/requests")" = "$probe_line" ] || fail "probe answered $status: the run polled anyway"
          fi
          [ "$(total)" = 0 ] || fail "probe answered $status: a post was made"
          echo "ok: a probe answered $status fails the run before the poll"
        done

        reset
        run 403 500 "$heartbeat" 1000
        [ "$code" != 0 ] || fail "a failed poll exited 0"
        grep -qF "fleet-deadman: poll of $hb_topic failed" "$work/out" || fail "a failed poll: no poll failure line"
        echo "ok: a failed poll fails the run"

        reset
        run 403 200 "$empty" 1000
        [ "$code" = 0 ] || fail "an empty window: exit $code"
        [ "$(posts "$firing")" = 1 ] && [ "$(total)" = 1 ] || fail "an empty window did not post exactly one $firing"
        run 403 200 "$empty" 1300
        [ "$(total)" = 1 ] || fail "a second empty window posted again"
        run 403 200 "$heartbeat" 1600
        run 403 200 "$heartbeat" 1900
        [ "$code" = 0 ] || fail "heartbeats resumed: exit $code"
        [ "$(posts "$resolved")" = 1 ] && [ "$(total)" = 2 ] || fail "resumed heartbeats did not post exactly one $resolved"
        echo "ok: an empty window posts one FIRING, resumed heartbeats one RESOLVED"

        reset
        run 403 200 "$empty" 1000 1
        [ "$code" != 0 ] || fail "a failed post exited 0"
        [ "$(tail -n 1 "$work/out")" = "fleet-deadman: post failed: ''${firing#Title: }" ] || fail "a failed post is not named by the last line"
        [ -s "$work/state.json" ] || fail "a failed post left no state"
        run 403 200 "$empty" 1300
        [ "$code" = 0 ] || fail "the retry run: exit $code"
        run 403 200 "$empty" 1600
        [ "$(posts "$firing")" = 2 ] || fail "a failed FIRING was not retried exactly once"
        echo "ok: a failed post fails the run and the next run posts it once"

        # HostStreamsSilent from a host-sampler receiver's status file, beside
        # a heartbeat that keeps AlertEvaluatorSilent quiet.
        config_file=${deadmanSampledConfigFile}
        sampled() {
          jq -nc --argjson silent "$1" --argjson ended "$2" \
            '{host: "sampled", silent: $silent, ended: $ended, lastSample: 1, lastEcho: 1, updated: 1}' > "$work/sampled.json"
        }
        reset
        sampled true false
        run 403 200 "$heartbeat" 1000
        [ "$code" = 0 ] || fail "a silent sampled host: exit $code"
        [ "$(posts "[FIRING] HostStreamsSilent sampled")" = 1 ] && [ "$(total)" = 1 ] \
          || fail "a silent sampled host did not post exactly one FIRING HostStreamsSilent"
        rm "$work/sampled.json"
        run 403 200 "$heartbeat" 1300
        [ "$code" = 0 ] && [ "$(total)" = 1 ] || fail "a missing status file failed the run or resolved the instance"
        sampled false false
        run 403 200 "$heartbeat" 1600
        run 403 200 "$heartbeat" 1900
        [ "$(posts "[RESOLVED] HostStreamsSilent sampled")" = 1 ] && [ "$(total)" = 2 ] \
          || fail "a sampled host heard again did not post exactly one RESOLVED HostStreamsSilent"
        reset
        sampled true true
        run 403 200 "$heartbeat" 1000
        [ "$code" = 0 ] && [ "$(total)" = 0 ] || fail "a host silent after a clean stop raised a post"
        echo "ok: a silent sampled host posts one FIRING, none after a clean stop, one RESOLVED when heard"
      '';

      deadmanRehearsal =
        pkgs.runCommand "fleet-deadman-rehearsal"
          {
            nativeBuildInputs = [
              pkgs.coreutils
              pkgs.gnugrep
              pkgs.gnused
              pkgs.jq
              pkgs.python3
            ];
            meta.description = "behavioural check: the dead-man passes only on a refused probe and posts one FIRING and one RESOLVED";
          }
          ''
            ${deadmanLegs} ${lib.getExe deadmanRehearsed}
            if ${deadmanLegs} ${deadmanProbeMutant}/bin/fleet-deadman > mutant.log 2>&1; then
              cat mutant.log
              echo "FAIL: the legs accepted a dead-man that passes any HTTP answer to its probe" >&2
              exit 1
            fi
            grep -qF "FAIL: an anonymous publish answered 200 exited 0" mutant.log \
              || { cat mutant.log; echo "FAIL: the probe mutant failed for another reason" >&2; exit 1; }
            echo "ok: the probe mutant is rejected"
            if ${deadmanLegs} ${deadmanSilenceMutant}/bin/fleet-deadman > silence-mutant.log 2>&1; then
              cat silence-mutant.log
              echo "FAIL: the legs accepted a dead-man that counts a host silent after a clean stop" >&2
              exit 1
            fi
            grep -qF "FAIL: a host silent after a clean stop raised a post" silence-mutant.log \
              || { cat silence-mutant.log; echo "FAIL: the silence mutant failed for another reason" >&2; exit 1; }
            echo "ok: the silence mutant is rejected"
            touch "$out"
          '';

      # R9.6 (CAM-76, design D7): the dead-man with its external ping, against
      # the ntfy stand-in and a ping stand-in. The legs compare the stand-ins'
      # recorded requests with the expectations written here.
      pingExe = lib.getExe (self.lib.fleetDeadmanPing pkgs { });
      deadmanPinged = self.lib.fleetAlertDeadman pkgs {
        ntfySend = lib.getExe ntfySendStub;
        ping = pingExe;
      };
      pingUuid = "5bf66975-d4c7-4bf5-bcc8-b8d8a82ea278";

      deadmanPingLegs = pkgs.writeShellScript "fleet-deadman-ping-legs" ''
        set -euo pipefail
        deadman="$1"
        work=$(mktemp -d)
        export FLEET_ALERT_POSTS="$work/posts" NTFY_TOKEN_FILE="${fixtureCredentials}/alerter-token"
        touch "$FLEET_ALERT_POSTS"
        hb_topic=$(jq -er .heartbeatTopic ${deadmanConfigFile})
        empty="$work/empty.jsonl"
        : > "$empty"
        heartbeat="$work/heartbeat.jsonl"
        jq -nc --arg t "$hb_topic" '{id: "hb1", time: 1000, expires: 44200, event: "message", topic: $t, message: "ok 1000", priority: 1}' > "$heartbeat"

        pids=()
        stop_stubs() {
          for p in "''${pids[@]}"; do kill "$p" 2>/dev/null || true; wait "$p" 2>/dev/null || true; done
          pids=()
        }
        trap stop_stubs EXIT
        fail() {
          echo "FAIL: $*" >&2
          sed 's/^/  request: /' "$work/requests" >&2 || true
          sed 's/^/  out: /' "$work/out" >&2 || true
          exit 1
        }
        reset() {
          rm -f "$work/state.json"
          : > "$FLEET_ALERT_POSTS"
        }
        wait_port() {
          for _ in $(seq 100); do [ -s "$1" ] && return 0; sleep 0.1; done
          fail "a stand-in did not start"
        }
        # run PROBE|closed POLL_STATUS POLL_BODY NOW [POST_STATUS] [ANSWER] [PING_URL]:
        # one dead-man run with its ping; exit status in $code. Both stand-ins
        # log to $work/requests, so a leg sees the order of probe, poll and ping.
        run() {
          local url ping_url
          : > "$work/requests"
          rm -f "$work/ntfy-port" "$work/ping-port"
          if [ "$1" = closed ]; then
            url=http://127.0.0.1:9
          else
            python3 ${./fleet-alert/ntfy_stub.py} --topic "$hb_topic" --probe-status "$1" --poll-status "$2" \
              --poll-body "$3" --port-file "$work/ntfy-port" --log "$work/requests" &
            pids+=($!)
            wait_port "$work/ntfy-port"
            url="http://127.0.0.1:$(cat "$work/ntfy-port")"
          fi
          python3 ${./fleet-alert/ping_stub.py} --answer "''${6:-OK}" --port-file "$work/ping-port" --log "$work/requests" &
          pids+=($!)
          wait_port "$work/ping-port"
          if [ -n "''${7:-}" ]; then
            ping_url="$7"
          else
            ping_url="http://127.0.0.1:$(cat "$work/ping-port")/${pingUuid}"
          fi
          printf 'url = "%s"\n' "$ping_url" > "$work/ping.conf"
          jq --arg url "$url" --arg state "$work/state.json" '.ntfyUrl = $url | .stateFile = $state' \
            ${deadmanConfigFile} > "$work/config.json"
          code=0
          FLEET_DEADMAN_CONFIG="$work/config.json" FLEET_DEADMAN_PING_CONFIG="$work/ping.conf" \
            FLEET_ALERT_NOW="$4" FLEET_ALERT_POST_STATUS="''${5:-0}" \
            "$deadman" > "$work/out" 2>&1 || code=$?
          stop_stubs
          sed 's/^/    /' "$work/out"
        }
        # The ping stand-in's lines are the only ones with "body=".
        pings() { grep -c ' body=' "$work/requests" || true; }

        # The failing legs come first, so a dead-man that pings before its
        # probe is caught by a probe leg rather than by the passing leg.
        for status in 200 500 closed; do
          reset
          run "$status" 200 "$heartbeat" 1000
          [ "$code" != 0 ] || fail "a probe answered $status exited 0"
          [ "$(pings)" = 0 ] || fail "a probe answered $status pinged"
          echo "ok: a probe answered $status sends no ping"
        done

        reset
        run 403 500 "$heartbeat" 1000
        [ "$code" != 0 ] || fail "a failed poll exited 0"
        [ "$(pings)" = 0 ] || fail "a failed poll pinged"
        echo "ok: a failed poll sends no ping"

        reset
        run 403 200 "$heartbeat" 1000
        [ "$code" = 0 ] || fail "a passing run: exit $code"
        [ "$(pings)" = 1 ] || fail "a passing run did not ping exactly once"
        printf '%s\n' "POST /fleet-heartbeat? auth=no" "GET /fleet-heartbeat/json?poll=1&since=10m auth=no" "GET /${pingUuid} body=0" > "$work/expected"
        cmp -s "$work/requests" "$work/expected" || fail "a passing run: the requests are not the probe, the poll and one ping to the configured path, in that order"
        grep -qxF "fleet-deadman: external ping accepted" "$work/out" || fail "a passing run: no accepted line"
        echo "ok: a passing run with a heartbeat pings once"

        reset
        run 403 200 "$empty" 1000
        [ "$code" = 0 ] || fail "an empty window: exit $code"
        [ "$(jq -s length "$FLEET_ALERT_POSTS")" = 1 ] || fail "an empty window did not post one FIRING"
        [ "$(pings)" = 0 ] || fail "an empty window pinged"
        grep -qF "no external ping" "$work/out" || fail "an empty window: no no-ping line"
        echo "ok: an empty window posts one FIRING and sends no ping"

        # The FIRING above is in the state, its absenceFrom 1000. A heartbeat
        # run before 300 s have passed has nothing to post and pings; the run
        # at 1300 has the RESOLVED due (transition.jq resolve_after), its post
        # fails, and that run must fail without pinging.
        run 403 200 "$heartbeat" 1100
        [ "$code" = 0 ] && [ "$(pings)" = 1 ] || fail "heartbeat back with nothing to post: expected exit 0 and one ping"
        run 403 200 "$heartbeat" 1300 1
        [ "$code" != 0 ] || fail "the RESOLVED post never came due"
        [ "$(pings)" = 0 ] || fail "a failed post pinged"
        echo "ok: a failed post sends no ping"

        reset
        run 403 200 "$heartbeat" 1000 0 "OK (not found)"
        [ "$code" != 0 ] || fail "an unknown check answered OK (not found) exited 0"
        grep -qF "answered 'OK (not found)', expected OK" "$work/out" || fail "an unknown check: no answer line"
        if grep -qF "${pingUuid}" "$work/out"; then fail "an unknown check: the URL was printed"; fi
        echo "ok: an unknown check fails the run without printing the URL"

        # The ping's egress fails: curl cannot connect (port 9 is closed, as in
        # the probe-closed leg), the run fails, and the URL stays unprinted.
        reset
        run 403 200 "$heartbeat" 1000 0 OK "http://127.0.0.1:9/${pingUuid}"
        [ "$code" != 0 ] || fail "an unreachable ping exited 0"
        grep -qxF "fleet-deadman: external ping failed" "$work/out" || fail "an unreachable ping: no failure line"
        if grep -qF "${pingUuid}" "$work/out"; then fail "an unreachable ping: the URL was printed"; fi
        echo "ok: an unreachable ping fails the run without printing the URL"
      '';

      deadmanPingRehearsal =
        pkgs.runCommand "fleet-deadman-ping-rehearsal"
          {
            nativeBuildInputs = [
              pkgs.coreutils
              pkgs.diffutils
              pkgs.gnugrep
              pkgs.gnused
              pkgs.jq
              pkgs.python3
            ];
            meta.description = "behavioural check: the dead-man pings the external check only after a passing run with a heartbeat";
          }
          ''
            ${deadmanPingLegs} ${lib.getExe deadmanPinged}
            if ${deadmanPingLegs} ${deadmanPingFirst}/bin/fleet-deadman > first.log 2>&1; then
              cat first.log; echo "FAIL: the legs accepted a dead-man that pings before its probe" >&2; exit 1
            fi
            grep -qF "FAIL: a probe answered 200 pinged" first.log \
              || { cat first.log; echo "FAIL: deadmanPingFirst failed for another reason" >&2; exit 1; }
            echo "mutant deadmanPingFirst rejected"
            if ${deadmanPingLegs} ${lib.getExe deadmanPingAny200} > any200.log 2>&1; then
              cat any200.log; echo "FAIL: the legs accepted a ping step that accepts any 200" >&2; exit 1
            fi
            grep -qF "FAIL: an unknown check answered OK (not found) exited 0" any200.log \
              || { cat any200.log; echo "FAIL: pingAcceptsAny200 failed for another reason" >&2; exit 1; }
            echo "mutant pingAcceptsAny200 rejected"
            if ${deadmanPingLegs} ${deadmanPingNoHeartbeat}/bin/fleet-deadman > nohb.log 2>&1; then
              cat nohb.log; echo "FAIL: the legs accepted a dead-man that pings without a heartbeat" >&2; exit 1
            fi
            grep -qF "FAIL: an empty window pinged" nohb.log \
              || { cat nohb.log; echo "FAIL: deadmanPingNoHeartbeat failed for another reason" >&2; exit 1; }
            echo "mutant deadmanPingNoHeartbeat rejected"
            if ${deadmanPingLegs} ${deadmanPingBeforePosts}/bin/fleet-deadman > beforeposts.log 2>&1; then
              cat beforeposts.log; echo "FAIL: the legs accepted a dead-man that pings before its posts" >&2; exit 1
            fi
            grep -qF "FAIL: a failed post pinged" beforeposts.log \
              || { cat beforeposts.log; echo "FAIL: deadmanPingBeforePosts failed for another reason" >&2; exit 1; }
            echo "mutant deadmanPingBeforePosts rejected"
            if ${deadmanPingLegs} ${lib.getExe deadmanPingPrints} > prints.log 2>&1; then
              cat prints.log; echo "FAIL: the legs accepted a ping step that prints its configuration" >&2; exit 1
            fi
            grep -qF "FAIL: an unknown check: the URL was printed" prints.log \
              || { cat prints.log; echo "FAIL: pingPrintsConfig failed for another reason" >&2; exit 1; }
            echo "mutant pingPrintsConfig rejected"
            touch "$out"
          '';

      # A dead-man that pings before its probe: rejected by the probe legs.
      deadmanPingFirst = pkgs.runCommand "fleet-deadman-ping-first" { } ''
        mkdir -p "$out/bin"
        cp ${lib.getExe deadmanPinged} "$out/bin/fleet-deadman"
        chmod +w "$out/bin/fleet-deadman"
        substituteInPlace "$out/bin/fleet-deadman" \
          --replace-fail 'config="''${FLEET_DEADMAN_CONFIG:?}"' 'config="''${FLEET_DEADMAN_CONFIG:?}"; ${pingExe}'
      '';
      # A ping step that accepts any 200 body: rejected by the unknown-check leg.
      pingAcceptsAny200 = pkgs.runCommand "fleet-deadman-ping-any-200" { } ''
        mkdir -p "$out/bin"
        cp ${pingExe} "$out/bin/fleet-deadman-ping"
        chmod +w "$out/bin/fleet-deadman-ping"
        substituteInPlace "$out/bin/fleet-deadman-ping" \
          --replace-fail '[ "$answer" != OK ]' '[ -z "$answer" ]'
      '';
      deadmanPingAny200 = self.lib.fleetAlertDeadman pkgs {
        ntfySend = lib.getExe ntfySendStub;
        ping = "${pingAcceptsAny200}/bin/fleet-deadman-ping";
      };
      # A dead-man that pings without a heartbeat: rejected by the empty-window leg.
      deadmanPingNoHeartbeat = pkgs.runCommand "fleet-deadman-ping-no-heartbeat" { } ''
        mkdir -p "$out/bin"
        cp ${lib.getExe deadmanPinged} "$out/bin/fleet-deadman"
        chmod +w "$out/bin/fleet-deadman"
        substituteInPlace "$out/bin/fleet-deadman" \
          --replace-fail 'if [ "$heartbeats" -gt 0 ]; then' 'if true; then'
      '';
      # A dead-man that pings before its post loop: rejected by the failed-post
      # leg. The two replacements run in this order; a mutant that only inserts
      # an early ping is caught at the passing leg as a double ping instead.
      deadmanPingBeforePosts = pkgs.runCommand "fleet-deadman-ping-before-posts" { } ''
        mkdir -p "$out/bin"
        cp ${lib.getExe deadmanPinged} "$out/bin/fleet-deadman"
        chmod +w "$out/bin/fleet-deadman"
        substituteInPlace "$out/bin/fleet-deadman" \
          --replace-fail 'if [ "$heartbeats" -gt 0 ]; then' 'if false; then' \
          --replace-fail 'while IFS= read -r post; do' 'if [ "$heartbeats" -gt 0 ]; then ${pingExe}; fi; while IFS= read -r post; do'
      '';
      # A ping step whose failure line prints its configuration, and so the
      # URL: rejected by the unknown-check leg.
      pingPrintsConfig = pkgs.runCommand "fleet-deadman-ping-prints-config" { } ''
        mkdir -p "$out/bin"
        cp ${pingExe} "$out/bin/fleet-deadman-ping"
        chmod +w "$out/bin/fleet-deadman-ping"
        substituteInPlace "$out/bin/fleet-deadman-ping" \
          --replace-fail "expected OK\" >&2" "expected OK \$(cat \"\$config\")\" >&2"
      '';
      deadmanPingPrints = self.lib.fleetAlertDeadman pkgs {
        ntfySend = lib.getExe ntfySendStub;
        ping = "${pingPrintsConfig}/bin/fleet-deadman-ping";
      };

      # The ping URL reaches curl only on stdin (design D5): the step built
      # with a curl stub that records its argv and stdin and answers OK.
      recordingCurl = pkgs.writeShellScript "recording-curl" ''
        printf '%s\n' "$@" > "$REC/argv"
        cat > "$REC/stdin"
        printf OK
      '';
      pingRecorded = self.lib.fleetDeadmanPing pkgs { curl = "${recordingCurl}"; };
      pingOnArgv = pkgs.runCommand "fleet-deadman-ping-on-argv" { } ''
        mkdir -p "$out/bin"
        cp ${lib.getExe pingRecorded} "$out/bin/fleet-deadman-ping"
        chmod +w "$out/bin/fleet-deadman-ping"
        substituteInPlace "$out/bin/fleet-deadman-ping" \
          --replace-fail '-K - < "$config"' '"$(sed -n '"'"'s/^url = "\(.*\)"$/\1/p'"'"' "$config")" < /dev/null'
      '';
      pingTransportCases = pkgs.writeShellScript "fleet-deadman-ping-transport-cases" ''
        set -uo pipefail
        step="$1"
        work=$(mktemp -d)
        url="https://hc-ping.com/${pingUuid}"
        printf 'url = "%s"\n' "$url" > "$work/ping.conf"
        REC=$(mktemp -d)
        export REC
        out=$(FLEET_DEADMAN_PING_CONFIG="$work/ping.conf" "$step" 2>&1) || { echo "FAIL: exit $?: $out"; exit 1; }
        if grep -qF "$url" "$REC/argv"; then echo "FAIL: the URL is on curl's argv"; exit 1; fi
        cmp -s "$REC/stdin" "$work/ping.conf" || { echo "FAIL: stdin is not the configuration file"; exit 1; }
        [ "$out" = "fleet-deadman: external ping accepted" ] || { echo "FAIL: output: $out"; exit 1; }
        echo "ok: the URL on stdin and on no argv"
      '';
      # fleet-alert-bounded: a run that ends by itself gives its status and
      # stamps the time; one that had to be ended is quiet while the stamp is
      # young, fails once it is old, and never renews it. Each mutant breaks one
      # of these.
      boundedCases = pkgs.writeShellScript "fleet-alert-bounded-cases" ''
        set -u
        run=$1 stamp=$(mktemp) log=$(mktemp)
        fail() { echo "FAIL: $1" >&2; exit 1; }
        aged() { echo $(($(date +%s) - $1)) > "$stamp"; }
        age() { echo $(($(date +%s) - $(< "$stamp"))); }
        aged 500
        "$run" 5 100 "$stamp" bash -c 'exit 3'; [ $? = 3 ] || fail "a failed run lost its status"
        [ "$(age)" -lt 100 ] || fail "a failed run that ended by itself was not stamped"
        aged 500
        "$run" 5 100 "$stamp" true || fail "a good run failed"
        [ "$(age)" -lt 100 ] || fail "a good run was not stamped"
        aged 50
        "$run" 1 100 "$stamp" sleep 30 2> "$log" || fail "a held-up run failed while the stamp was young"
        grep -q '^fleet-alert: this run was ended after 1s; none has ended by itself for [0-9]*s$' "$log" || fail "a held-up run said nothing"
        [ "$(age)" -ge 50 ] || fail "a held-up run renewed the stamp"
        "$run" 1 100 "$stamp" bash -c 'trap "" TERM; while :; do :; done' 2> /dev/null || fail "a run that ignores the signal failed while the stamp was young"
        aged 200
        "$run" 1 100 "$stamp" sleep 30 2> /dev/null && fail "held-up runs stayed quiet for ever"
        rm "$stamp"
        "$run" 1 100 "$stamp" sleep 30 2> /dev/null || fail "the first run ever failed at once"
        [ -s "$stamp" ] || fail "the first run ever left no stamp"
        echo "ok: held-up runs are quiet only for a while"
      '';
      boundedRehearsal =
        let
          bounded = self.lib.fleetAlertBounded pkgs;
          mutants = {
            neverFails = [
              ''[ "$ago" -lt "$quiet" ]''
              ''[ "$ago" -lt "$((quiet * 1000))" ]''
            ];
            failsAtOnce = [
              ''[ "$ago" -lt "$quiet" ]''
              ''[ "$ago" -ge "$quiet" ]''
            ];
            stampAlwaysRenewed = [
              ''[ -s "$stamp" ] || echo''
              "echo"
            ];
            failureHidden = [
              ''exit "$code"''
              "exit 0"
            ];
            signalIgnored = [
              "--kill-after=1 "
              ""
            ];
          };
        in
        pkgs.runCommand "fleet-alert-bounded-rehearsal" { } ''
          ${boundedCases} ${lib.getExe bounded}
          ${lib.concatStrings (
            lib.mapAttrsToList (name: change: ''
              if timeout 60 ${boundedCases} ${
                lib.getExe (
                  bounded.overrideAttrs (old: {
                    text = mutateText name (lib.head change) (lib.last change) old.text;
                  })
                )
              } > mutant.log 2>&1; then
                echo "FAIL: mutant ${name} passed every case" >&2
                exit 1
              fi
              echo "mutant ${name} rejected: $(tail -n 1 mutant.log)"
            '') mutants
          )}
          touch $out
        '';
      pingTransport =
        pkgs.runCommand "fleet-deadman-ping-transport"
          {
            nativeBuildInputs = [
              pkgs.coreutils
              pkgs.diffutils
              pkgs.gnugrep
              pkgs.gnused
            ];
          }
          ''
            ${pingTransportCases} ${lib.getExe pingRecorded}
            if ${pingTransportCases} ${pingOnArgv}/bin/fleet-deadman-ping > mutant.log 2>&1; then
              cat mutant.log
              echo "FAIL: the mutant passing the URL on argv was accepted" >&2
              exit 1
            fi
            grep -qF "FAIL: the URL is on curl's argv" mutant.log \
              || { cat mutant.log; echo "FAIL: the argv mutant failed for another reason" >&2; exit 1; }
            echo "mutant passing the URL on argv rejected"
            touch "$out"
          '';

      # Relations between independently written values on cinnabar and
      # magnetite (tasks.md 5.1; design D12).
      deadmanInput = {
        deadman = cinnabar.services.fleet-alert.deadman;
        pollTopic = cinnabar.services.fleet-alert.evaluator.heartbeatTopic;
        evaluator = magnetite.services.fleet-alert.evaluator;
        evaluatorHostName = magnetite.networking.hostName;
        convergenceTopic = self.lib.fleetConvergence.topic;
      };

      deadmanFailures =
        i:
        let
          check = name: ok: lib.optional (!ok) name;
        in
        lib.concatLists [
          (check
            "deadman: the dead-man polls a heartbeat topic other than the one magnetite's evaluator posts to"
            (i.pollTopic == i.evaluator.heartbeatTopic)
          )
          (check "deadman: the dead-man posts to a topic other than magnetite's evaluator" (
            i.deadman.topic == i.evaluator.topic
          ))
          (check "deadman: a server's convergence posts go to a topic other than magnetite's evaluator" (
            i.convergenceTopic == i.evaluator.topic
          ))
          (check "deadman: evaluatorHost is not the host whose evaluator is enabled" (
            i.evaluator.enable && i.deadman.evaluatorHost == i.evaluatorHostName
          ))
        ];

      deadmanActual = deadmanFailures deadmanInput;

      deadmanMutants = {
        evaluatorHeartbeatRenamed =
          i:
          i
          // {
            evaluator = i.evaluator // {
              heartbeatTopic = "fleet-beat";
            };
          };
        deadmanTopicOther =
          i:
          i
          // {
            deadman = i.deadman // {
              topic = "fleet-alert";
            };
          };
        convergenceTopicOther = i: i // { convergenceTopic = "fleet-converge"; };
        evaluatorHostWrong =
          i:
          i
          // {
            deadman = i.deadman // {
              evaluatorHost = "cinnabar";
            };
          };
      };

      deadmanClause =
        assert lib.assertMsg (
          deadmanActual == [ ]
        ) "fleet-alert dead-man failures: ${builtins.toJSON deadmanActual}";
        assert lib.assertMsg
          (lib.all (mutant: deadmanFailures (mutant deadmanInput) != [ ]) (lib.attrValues deadmanMutants))
          "fleet-alert accepted a dead-man mutant: ${
            builtins.toJSON (
              builtins.attrNames (lib.filterAttrs (_: m: deadmanFailures (m deadmanInput) == [ ]) deadmanMutants)
            )
          }";
        pkgs.runCommand "fleet-alert-deadman-clause" { } ''
          echo "ok: dead-man relations hold and ${toString (builtins.length (lib.attrNames deadmanMutants))} mutants are rejected"
          touch "$out"
        '';

      # declare-test-size-classes design D10, regulator G5: the
      # CheckOutgrewItsClass query carries one VALUES tuple per gated check,
      # each with its declared class's limit from flake.lib.testSizeLimits,
      # and one IN-list entry per gated check, every check this system
      # declares among them; the rule opens every day and posts at priority
      # low.
      sizeRuleFindings =
        checkSizes: rule:
        let
          inherit (rule) expr;
          names = builtins.attrNames checkSizes;
          tuple =
            n:
            let
              e = checkSizes.${n};
            in
            "('${n}', '${e.class}', ${
              toString self.lib.testSizeLimits.${e.class}
            }, ${lib.boolToString e.measured})";
          ends = s: builtins.length (lib.splitString s expr) - 1;
          tuples = ends ", true)" + ends ", false)";
          inList = lib.splitString ", " (
            builtins.head (lib.splitString ")" (lib.elemAt (lib.splitString "WHERE attr IN (" expr) 1))
          );
        in
        map (n: "no VALUES tuple ${tuple n}") (lib.filter (n: !lib.hasInfix (tuple n) expr) names)
        ++ map (n: "checks.${system}.${n} is declared and not rendered") (
          lib.filter (n: !(checkSizes ? "checks.${system}.${n}")) (builtins.attrNames config.testSizes.checks)
        )
        ++ lib.optional (
          tuples != builtins.length names
        ) "the VALUES list has ${toString tuples} tuples for ${toString (builtins.length names)} checks"
        ++
          lib.optional (inList != map (n: "'${n}'") names)
            "the IN list has ${toString (builtins.length inList)} entries, not the ${toString (builtins.length names)} checks"
        ++
          lib.optional ((rule.window.daily or false) != true || rule.window ? weekday)
            "its window ${builtins.toJSON (rule.window or null)} does not open every day"
        ++ lib.optional (
          rule.severity != "info"
        ) "its severity ${rule.severity} does not post at priority low";
      sizeRuleOf =
        checkSizes:
        lib.findFirst (r: r.alert == "CheckOutgrewItsClass")
          (throw "fleet-alert check: no CheckOutgrewItsClass")
          (self.lib.fleetAlertRules { inherit lib hosts checkSizes; }).rules;
      sizeDeployed = sizeRuleOf self.lib.checkSizes;
      sizeActual = sizeRuleFindings self.lib.checkSizes sizeDeployed;
      sizeMutants = {
        sizeRenderLimitOff = sizeRuleFindings self.lib.checkSizes (
          sizeDeployed
          // {
            expr = builtins.replaceStrings [ "'medium', 300, " ] [ "'medium', 3000, " ] sizeDeployed.expr;
          }
        );
        sizeRenderDropped =
          let
            dropped = builtins.removeAttrs self.lib.checkSizes [ "checks.${system}.fleet-alert" ];
          in
          sizeRuleFindings dropped (sizeRuleOf dropped);
        sizeInListDropped = sizeRuleFindings self.lib.checkSizes (
          sizeDeployed
          // {
            expr =
              builtins.replaceStrings
                [ "WHERE attr IN ('${builtins.head (builtins.attrNames self.lib.checkSizes)}', " ]
                [ "WHERE attr IN (" ]
                sizeDeployed.expr;
          }
        );
        sizeEveryMinute = sizeRuleFindings self.lib.checkSizes (removeAttrs sizeDeployed [ "window" ]);
        sizeWarning = sizeRuleFindings self.lib.checkSizes (sizeDeployed // { severity = "warning"; });
        # The flush assertion rejects an interval longer than the gap from
        # midnight UTC to the window, and a window opening soon after it.
        sizeFlushThirteenHours = sizeFlushRejected { autoFlushInterval = "13h"; };
        sizeWindowAfterMidnight = sizeFlushRejected {
          sizeWindow = {
            zone = "UTC";
            daily = true;
            start = "00:10";
            end = "00:15";
          };
        };
      };
      sizeRuleClause =
        assert lib.assertMsg (
          sizeActual == [ ]
        ) "fleet-alert CheckOutgrewItsClass rendering: ${builtins.toJSON sizeActual}";
        assert lib.assertMsg (lib.all (f: f != [ ]) (lib.attrValues sizeMutants))
          "fleet-alert accepted a size-rule rendering mutant: ${
            builtins.toJSON (builtins.attrNames (lib.filterAttrs (_: f: f == [ ]) sizeMutants))
          }";
        pkgs.runCommand "fleet-alert-size-rule-clause" { } ''
          echo "ok: CheckOutgrewItsClass renders ${toString (builtins.length (builtins.attrNames self.lib.checkSizes))} checks with their class limits and opens every day at priority low"
          ${lib.concatMapStrings (n: ''
            echo ${lib.escapeShellArg "mutant ${n} rejected: ${builtins.head sizeMutants.${n}}"}
          '') (builtins.attrNames sizeMutants)}
          touch "$out"
        '';

      # ChecksReadyToClassify scans only the checks declared
      # `measured = false`, opens on Mondays only, posts at priority low
      # and returns no row with nothing to list.
      readyRuleFindings =
        checkSizes: rule:
        let
          unmeasured = lib.filter (n: !checkSizes.${n}.measured) (builtins.attrNames checkSizes);
          clause =
            if unmeasured == [ ] then
              "WHERE false AND "
            else
              "WHERE attr IN (${lib.concatMapStringsSep ", " (n: "'${n}'") unmeasured}) AND ";
        in
        lib.optional (!lib.hasInfix clause rule.expr) "no scan clause ${builtins.toJSON clause}"
        ++
          lib.optional ((rule.window.weekday or null) != 1 || (rule.window.daily or false))
            "its window ${builtins.toJSON (rule.window or null)} does not open on Mondays only"
        ++ lib.optional (
          rule.severity != "info"
        ) "its severity ${rule.severity} does not post at priority low"
        ++ lib.optional (
          !lib.hasSuffix " HAVING count(*) > 0" rule.expr
        ) "it returns a row when no check is ready";
      readyRuleOf =
        checkSizes:
        lib.findFirst (r: r.alert == "ChecksReadyToClassify")
          (throw "fleet-alert check: no ChecksReadyToClassify")
          (self.lib.fleetAlertRules { inherit lib hosts checkSizes; }).rules;
      readyDeployed = readyRuleOf self.lib.checkSizes;
      readyActual =
        readyRuleFindings self.lib.checkSizes readyDeployed
        ++ readyRuleFindings fixtureCheckSizes (readyRuleOf fixtureCheckSizes);
      readyMutants = {
        readyEveryDay = readyRuleFindings self.lib.checkSizes (
          readyDeployed
          // {
            window = removeAttrs readyDeployed.window [ "weekday" ] // {
              daily = true;
            };
          }
        );
        readyWarning = readyRuleFindings self.lib.checkSizes (readyDeployed // { severity = "warning"; });
        readyNoHaving = readyRuleFindings self.lib.checkSizes (
          readyDeployed
          // {
            expr = lib.removeSuffix " HAVING count(*) > 0" readyDeployed.expr;
          }
        );
        # Every check scanned, the measured ones too.
        readyMeasuredListed = readyRuleFindings fixtureCheckSizes (
          readyRuleOf (lib.mapAttrs (_: e: e // { measured = false; }) fixtureCheckSizes)
        );
      };
      readyRuleClause =
        assert lib.assertMsg (
          readyActual == [ ]
        ) "fleet-alert ChecksReadyToClassify rendering: ${builtins.toJSON readyActual}";
        assert lib.assertMsg (lib.all (f: f != [ ]) (lib.attrValues readyMutants))
          "fleet-alert accepted a ChecksReadyToClassify rendering mutant: ${
            builtins.toJSON (builtins.attrNames (lib.filterAttrs (_: f: f == [ ]) readyMutants))
          }";
        pkgs.runCommand "fleet-alert-ready-rule-clause" { } ''
          echo "ok: ChecksReadyToClassify scans the ${
            toString (lib.count (e: !e.measured) (builtins.attrValues self.lib.checkSizes))
          } unmeasured checks and opens on Mondays at priority low"
          ${lib.concatMapStrings (n: ''
            echo ${lib.escapeShellArg "mutant ${n} rejected: ${builtins.head readyMutants.${n}}"}
          '') (builtins.attrNames readyMutants)}
          touch "$out"
        '';

      # A withdrawn rule stays in `rules`, rendered and tested, and is in
      # neither the evaluator's list nor promtool's file; the deployed table
      # holds CheckOutgrewItsClass, and LangfuseSendFailing exactly while
      # flake.lib.sendToLangfuse is on. The mutant withdrawnReEnabled, the table
      # with CheckOutgrewItsClass withdrawn rendered with nothing withdrawn,
      # sizeWithdrawnByDefault, the table with it withdrawn as deployed, and
      # langfuseAgainstSwitch, LangfuseSendFailing deployed while the switch is
      # off or withdrawn while it is on, must each fail.
      withdrawnRules = [ "CheckOutgrewItsClass" ];
      withdrawnFindings =
        rendered:
        let
          names = map (r: r.alert) (builtins.fromJSON rendered.json);
          promtoolNames =
            lib.concatMap (g: map (r: r.alert) g.rules)
              (builtins.fromJSON rendered.yaml).groups;
        in
        map (n: "${n} is withdrawn and in the evaluator's rules") (
          lib.filter (n: builtins.elem n names) withdrawnRules
        )
        ++ map (n: "${n} is withdrawn and in promtool's rules") (
          lib.filter (n: builtins.elem n promtoolNames) withdrawnRules
        );
      deployedFindings =
        rendered:
        let
          deploys = name: lib.any (r: r.alert == name) (builtins.fromJSON rendered.json);
        in
        lib.optional (
          !deploys "CheckOutgrewItsClass"
        ) "CheckOutgrewItsClass is not in the evaluator's rules"
        ++
          lib.optional (deploys "LangfuseSendFailing" != self.lib.sendToLangfuse)
            "LangfuseSendFailing is not in the evaluator's rules exactly while flake.lib.sendToLangfuse is on";
      withdrawnActual =
        withdrawnFindings (
          self.lib.fleetAlertRules {
            inherit lib hosts;
            withdrawn = withdrawnRules;
          }
        )
        ++ deployedFindings (self.lib.fleetAlertRules { inherit lib hosts; });
      withdrawnMutants = {
        withdrawnReEnabled = withdrawnFindings (
          self.lib.fleetAlertRules {
            inherit lib hosts;
            withdrawn = [ ];
          }
        );
        sizeWithdrawnByDefault = deployedFindings (
          self.lib.fleetAlertRules {
            inherit lib hosts;
            # LangfuseSendFailing as the switch has it, so that only the
            # missing CheckOutgrewItsClass can reject this mutant.
            withdrawn = withdrawnRules ++ lib.optional (!self.lib.sendToLangfuse) "LangfuseSendFailing";
          }
        );
        langfuseAgainstSwitch = deployedFindings (
          self.lib.fleetAlertRules {
            inherit lib hosts;
            withdrawn = lib.optional self.lib.sendToLangfuse "LangfuseSendFailing";
          }
        );
      };
      sizeFlushRejected =
        args:
        lib.optional (
          !(builtins.tryEval
            (lib.findFirst (r: r.alert == "CheckOutgrewItsClass") (throw "no CheckOutgrewItsClass")
              (self.lib.fleetAlertRules ({ inherit lib hosts; } // args)).rules
            ).window
          ).success
        ) "the flush assertion rejects ${builtins.toJSON args}";
      withdrawnClause =
        assert lib.assertMsg (
          withdrawnActual == [ ]
        ) "fleet-alert withdrawn rules deployed: ${builtins.toJSON withdrawnActual}";
        assert lib.assertMsg (lib.all (f: f != [ ]) (lib.attrValues withdrawnMutants))
          "fleet-alert accepted a withdrawn-rule mutant: ${
            builtins.toJSON (builtins.attrNames (lib.filterAttrs (_: f: f == [ ]) withdrawnMutants))
          }";
        pkgs.runCommand "fleet-alert-withdrawn-clause" { } ''
          echo ${lib.escapeShellArg "ok: a withdrawn rule is not deployed, CheckOutgrewItsClass is, and LangfuseSendFailing is ${lib.optionalString (!self.lib.sendToLangfuse) "not "}deployed, as flake.lib.sendToLangfuse says"}
          ${lib.concatMapStrings (n: ''
            echo ${lib.escapeShellArg "mutant ${n} rejected: ${builtins.head withdrawnMutants.${n}}"}
          '') (builtins.attrNames withdrawnMutants)}
          touch "$out"
        '';

      # declare-test-size-classes design D11, regulator G7: EnormousTestStale
      # renders one VALUES row per test lib.enormousTests names, and no other,
      # so its absent arm watches every enormous test. The mutant
      # staleRenderDropped (the rule rendered without one enormous test) must
      # fail. devloop-ingest's runtimeRules case runs the query itself.
      staleRuleFindings =
        expr:
        let
          rows = builtins.length (lib.splitString "'), ('" expr);
          rendered = lib.length (lib.filter (n: lib.hasInfix "('${n}')" expr) self.lib.enormousTests);
        in
        map (n: "no VALUES row ('${n}')") (
          lib.filter (n: !lib.hasInfix "('${n}')" expr) self.lib.enormousTests
        )
        ++
          lib.optional (rows != builtins.length self.lib.enormousTests)
            "the VALUES list has ${toString rows} rows for ${toString rendered} rendered of ${toString (builtins.length self.lib.enormousTests)} enormous tests";
      staleExprOf =
        enormousTests:
        (lib.findFirst (r: r.alert == "EnormousTestStale") (throw "fleet-alert check: no EnormousTestStale")
          (self.lib.fleetAlertRules { inherit lib hosts enormousTests; }).rules
        ).expr;
      staleActual = staleRuleFindings (ruleNamed "EnormousTestStale").expr;
      staleMutants = {
        staleRenderDropped = staleRuleFindings (staleExprOf (lib.tail self.lib.enormousTests));
      };
      staleRenderClause =
        assert lib.assertMsg (
          staleActual == [ ]
        ) "fleet-alert EnormousTestStale rendering: ${builtins.toJSON staleActual}";
        assert lib.assertMsg (lib.all (f: f != [ ]) (lib.attrValues staleMutants))
          "fleet-alert accepted a stale-rule rendering mutant: ${
            builtins.toJSON (builtins.attrNames (lib.filterAttrs (_: f: f == [ ]) staleMutants))
          }";
        pkgs.runCommand "fleet-alert-stale-rule-clause" { } ''
          echo "ok: EnormousTestStale renders the ${toString (builtins.length self.lib.enormousTests)} enormous tests ${builtins.toJSON self.lib.enormousTests}"
          ${lib.concatMapStrings (n: ''
            echo ${lib.escapeShellArg "mutant ${n} rejected: ${builtins.head staleMutants.${n}}"}
          '') (builtins.attrNames staleMutants)}
          touch "$out"
        '';

      # IetsEvaluationUnhealthy judges an evaluation record by the first
      # ci_build row of its build that finished at or after it, and only
      # when that row is not `cancelled`, so an evaluation nixbot killed
      # because its build was cancelled does not fire (the rule's comment in
      # modules/nixos/fleet-alert/rules.nix). The deployed rule must carry
      # each condition; the mutants cancelledJudged (the status condition
      # dropped) and anySettlement (every later row of the build, not the
      # first) must each fail. devloop-ingest's ietsHealthRule case runs the
      # query and the same mutants on GreptimeDB.
      ietsSettlementFindings =
        expr:
        map (f: "no ${builtins.toJSON f}") (
          lib.filter (f: !lib.hasInfix f expr) [
            "JOIN ci_build AS c ON c.build_id = e.build_id AND c.finished_at >= e.ts"
            "row_number() OVER (PARTITION BY e.build_id, e.ts ORDER BY c.finished_at) AS settlement"
            "WHERE settlement = 1 AND status <> 'cancelled'"
          ]
        );
      ietsExpr = (ruleNamed "IetsEvaluationUnhealthy").expr;
      ietsActual = ietsSettlementFindings ietsExpr;
      ietsMutants = {
        cancelledJudged = ietsSettlementFindings (
          mutateText "cancelledJudged" " AND status <> 'cancelled'" "" ietsExpr
        );
        anySettlement = ietsSettlementFindings (
          mutateText "anySettlement" "settlement = 1 AND " "" ietsExpr
        );
      };
      ietsSettlementClause =
        assert lib.assertMsg (
          ietsActual == [ ]
        ) "fleet-alert IetsEvaluationUnhealthy settlement: ${builtins.toJSON ietsActual}";
        assert lib.assertMsg (lib.all (f: f != [ ]) (lib.attrValues ietsMutants))
          "fleet-alert accepted an IetsEvaluationUnhealthy settlement mutant: ${
            builtins.toJSON (builtins.attrNames (lib.filterAttrs (_: f: f == [ ]) ietsMutants))
          }";
        pkgs.runCommand "fleet-alert-iets-settlement-clause" { } ''
          echo "ok: IetsEvaluationUnhealthy judges an evaluation by its build's first settlement after it, unless cancelled"
          ${lib.concatMapStrings (n: ''
            echo ${lib.escapeShellArg "mutant ${n} rejected: ${builtins.head ietsMutants.${n}}"}
          '') (builtins.attrNames ietsMutants)}
          touch "$out"
        '';

      # flake.lib.fleetAlertDeclaredLogins over the fixture table with two
      # fixture rows: the login rule's expression must equal the one the rule
      # renders with those rows spliced at evaluation, every other part of
      # the configuration must pass through jq byte for byte, and the
      # program must refuse each malformed input with its own message.
      loginRowsText = "('alpha', 'root', 'RSA', 'SHA256:fx-a', false, false),\n('beta', 'root', 'ED25519', 'SHA256:fx-b', true, false)";
      loginTemplate =
        rulesList:
        pkgs.writeText "fleet-alert-login-template.json" (
          builtins.toJSON {
            topic = "fleet-alerts";
            rules = rulesList;
          }
        );
      loginRowsFile = pkgs.writeText "fleet-alert-login-rows" (loginRowsText + "\n");
      loginSubstituted = self.lib.fleetAlertDeclaredLogins pkgs {
        config = loginTemplate evaluatorRules;
        rows = loginRowsFile;
      };
      loginExpected =
        (ruleIn (builtins.fromJSON
          (tableOf { declaredLogins = loginRowsText; }).json
        ) "SshLoginWithUndeclaredKey").expr;
      loginRefusals = {
        emptySet = {
          config = loginTemplate evaluatorRules;
          rows = pkgs.writeText "fleet-alert-login-rows-empty" "\n";
          message = "the declared login set holds no VALUES row";
        };
        noPlaceholder = {
          config = loginTemplate (
            builtins.fromJSON (tableOf { withdrawn = [ "SshLoginWithUndeclaredKey" ]; }).json
          );
          rows = loginRowsFile;
          message = "exactly one rule must hold ${loginSubstituted.placeholder} exactly once; 0 rules hold it";
        };
        twoPlaceholders = {
          config = loginTemplate (evaluatorRules ++ [ (ruleIn evaluatorRules "SshLoginWithUndeclaredKey") ]);
          rows = loginRowsFile;
          message = "exactly one rule must hold ${loginSubstituted.placeholder} exactly once; 2 rules hold it";
        };
      };
      magnetiteAlertConfig = magnetite.systemd.services.fleet-alert.environment.FLEET_ALERT_CONFIG;
      declaredLoginsClause =
        pkgs.runCommand "fleet-alert-declared-logins-clause" { nativeBuildInputs = [ pkgs.jq ]; }
          ''
            login=SshLoginWithUndeclaredKey
            jq -e --arg login "$login" --arg expected ${lib.escapeShellArg loginExpected} \
              '[.rules[] | select(.alert == $login) | .expr] == [$expected]' ${loginSubstituted} > /dev/null || {
              echo "FAIL: the substituted expression is not the rule rendered with the fixture rows" >&2
              exit 1
            }
            others='del(.rules[] | select(.alert == $login))'
            [ "$(jq -c --arg login "$login" "$others" ${loginSubstituted})" = "$(jq -c --arg login "$login" "$others" ${loginTemplate evaluatorRules})" ] || {
              echo "FAIL: the substitution changed another rule or setting" >&2
              exit 1
            }
            [ "$(jq -c . ${loginTemplate evaluatorRules})" = "$(cat ${loginTemplate evaluatorRules})" ] || {
              echo "FAIL: jq -c does not reproduce the rendered configuration byte for byte" >&2
              exit 1
            }
            echo "ok: the fixture rows replace the placeholder and nothing else changes"
            ${lib.concatStrings (
              lib.mapAttrsToList (name: r: ''
                if jq -c --arg p ${lib.escapeShellArg loginSubstituted.placeholder} --rawfile rows ${r.rows} \
                    -f ${loginSubstituted.program} ${r.config} > /dev/null 2> ${name}.err; then
                  echo ${lib.escapeShellArg "FAIL: ${name}: the program accepted it"} >&2
                  exit 1
                fi
                grep -qF ${lib.escapeShellArg r.message} ${name}.err || {
                  echo ${lib.escapeShellArg "FAIL: ${name}: the refusal does not say: ${r.message}"} >&2
                  cat ${name}.err >&2
                  exit 1
                }
                echo ${lib.escapeShellArg "ok: ${name} refused"}
              '') loginRefusals
            )}
            jq -e --arg login "$login" --arg p ${lib.escapeShellArg loginSubstituted.placeholder} \
              --arg row ${lib.escapeShellArg "('magnetite', 'root', "} \
              --arg exempt ${lib.escapeShellArg "l.host = 'magnetite' AND l.account = '${magnetite.services.gitea.user}'"} '
              [.rules[] | select(.alert == $login) | .expr] as $e
              | ($e | length) == 1 and ($e[0] | contains($p) | not) and ($e[0] | contains($row)) and ($e[0] | contains($exempt))
            ' ${magnetiteAlertConfig} > /dev/null || {
              echo "FAIL: magnetite's evaluator configuration lacks the real set or Gitea's exemption, or keeps the placeholder" >&2
              exit 1
            }
            echo "ok: magnetite's configuration holds the real set and Gitea's exemption"
            jq -e --arg p ${
              lib.escapeShellArg (self.lib.fleetAlertRules { inherit lib; }).declaredAttachesPlaceholder
            } '
              [.rules[] | select(.alert == "TernAttachWithUndeclaredKey") | .expr] as $e
              | ($e | length) == 1 and ([.rules[].expr // ""] | all(contains($p) | not))
                and ($e[0] | contains("(\u0027pyrite\u0027, \u0027cameron\u0027, \u0027ED25519\u0027, \u0027SHA256:"))
            ' ${magnetiteAlertConfig} > /dev/null || {
              echo "FAIL: magnetite's evaluator configuration lacks pyrite's declared attach keys, or keeps their placeholder" >&2
              exit 1
            }
            echo "ok: magnetite's configuration holds the declared attach keys"
            jq -e '[.rules[] | select(.alert == "TernAttachWithUndeclaredKey") | .expr | contains("(VALUES (")] == [true]' ${
              self.lib.fleetAlertDeclaredLogins pkgs {
                config = loginTemplate evaluatorRules;
                rows = self.lib.ternAttachRows pkgs [ ];
                placeholder = (self.lib.fleetAlertRules { inherit lib; }).declaredAttachesPlaceholder;
              }
            } > /dev/null || {
              echo "FAIL: with no declared attach key the rule holds no row to join" >&2
              exit 1
            }
            echo "ok: with no declared attach key the configuration still builds"
            touch "$out"
          '';

      # ConvergenceBehind's host table holds one tuple per host of
      # flake.lib.fleetConvergence.hosts with the spec's holding time,
      # converging only when enrolled and not observe-only, and its IN
      # lists name exactly the converging machine checks and laptops, or
      # are `false`, so with nothing enrolled the query reads no row. Each
      # mutant must fail; devloop-ingest's convergenceRule case runs the
      # query.
      convergencePlan = {
        argentum = {
          attr = "checks.aarch64-darwin.darwin-argentum";
          holding = 86400;
          laptop = true;
        };
        pyrite = {
          attr = "checks.x86_64-linux.nixos-pyrite";
          holding = 86400;
          laptop = true;
        };
        cinnabar = {
          attr = "checks.x86_64-linux.nixos-cinnabar";
          holding = 14400;
          laptop = false;
        };
        rosegold = {
          attr = "checks.aarch64-darwin.darwin-rosegold";
          holding = 86400;
          laptop = true;
        };
        magnetite = {
          attr = "checks.x86_64-linux.nixos-magnetite";
          holding = 14400;
          laptop = false;
        };
        stibnite = {
          attr = "checks.aarch64-darwin.darwin-stibnite";
          holding = 86400;
          laptop = true;
        };
      };
      convergenceFindings =
        convergence: expr:
        let
          converging = name: lib.elem name convergence.enrolled && !lib.elem name convergence.observeOnly;
          names = builtins.attrNames convergencePlan;
          tuple =
            name:
            let
              p = convergencePlan.${name};
            in
            "('${name}', '${p.attr}', ${toString p.holding}, ${lib.boolToString p.laptop}, ${lib.boolToString (converging name)})";
          # The tuples of the VALUES list alone; the IN lists quote the
          # machine checks too.
          valuesList = builtins.head (
            lib.splitString ") AS v (" (lib.last (lib.splitString "(VALUES " expr))
          );
          tuples = builtins.length (lib.splitString "', 'checks." valuesList) - 1;
          inList =
            column: values:
            if values == [ ] then
              "false"
            else
              "${column} IN (${lib.concatMapStringsSep ", " (v: "'${v}'") values})";
          ordered = lib.filter (lib.flip builtins.hasAttr convergencePlan) self.lib.fleetConvergence.hosts;
          convergingNames = lib.filter converging ordered;
          unprefixed = map (r: r.slug) (lib.filter (r: r.attrPrefix == "") convergence.builtBefore);
          projects =
            slugs: if lib.length slugs == 1 then "project = '${lib.head slugs}'" else inList "project" slugs;
          clauses = [
            "WHERE ${inList "attr" (map (n: convergencePlan.${n}.attr) convergingNames)} AND ${
              lib.optionalString (lib.length (self.lib.nixbotBuilds.repositoriesOf convergence) > 1)
                "${projects (lib.unique ([ convergence.sourceSlug ] ++ unprefixed))} AND "
            }outputs_out IS NOT NULL"
            "WHERE ${
              inList "host_name" (lib.filter (n: convergencePlan.${n}.laptop) convergingNames)
            } AND greptime_timestamp"
          ];
        in
        map (n: "no host tuple ${tuple n}") (lib.filter (n: !lib.hasInfix (tuple n) expr) names)
        ++ map (c: "no clause ${builtins.toJSON c}") (lib.filter (c: !lib.hasInfix c expr) clauses)
        ++ lib.optional (
          tuples != builtins.length names
        ) "the host table has ${toString tuples} tuples for ${toString (builtins.length names)} hosts";
      convergenceExprOf =
        convergence:
        (lib.findFirst (r: r.alert == "ConvergenceBehind") (throw "fleet-alert check: no ConvergenceBehind")
          (self.lib.fleetAlertRules { inherit lib hosts convergence; }).rules
        ).expr;
      convergenceDeployed = self.lib.fleetConvergence;
      convergenceAllEnrolled = convergenceDeployed // {
        enrolled = convergenceDeployed.hosts;
        observeOnly = [ ];
      };
      # The servers follow one repository, nixbot builds another, and it built a
      # third before.
      convergenceMoved = convergenceAllEnrolled // {
        sourceSlug = "example/followed";
        built = {
          slug = "example/builder";
          attrPrefix = "member-";
        };
        builtBefore = [
          {
            slug = "example/former";
            attrPrefix = "";
          }
        ];
      };
      convergenceBuilderFindings =
        change:
        let
          expr = convergenceExprOf (convergenceMoved // change);
          names =
            prefix:
            lib.concatMapStringsSep ", " (
              n:
              "'${
                lib.replaceStrings [ "-linux." "-darwin." ] [ "-linux.${prefix}" "-darwin.${prefix}" ]
                  convergencePlan.${n}.attr
              }'"
            ) convergenceDeployed.hosts;
          reads =
            projects: prefix:
            "WHERE attr IN (${names prefix}) AND project ${projects} AND outputs_out IS NOT NULL";
        in
        map (c: "no clause ${builtins.toJSON c}") (
          lib.filter (c: !lib.hasInfix c expr) [
            "WHERE project IN ('example/followed', 'example/builder', 'example/former') AND"
            (reads "IN ('example/followed', 'example/former')" "")
            (reads "= 'example/builder'" "member-")
          ]
        );
      convergenceActual =
        convergenceFindings convergenceDeployed (ruleNamed "ConvergenceBehind").expr
        ++ convergenceFindings convergenceAllEnrolled (convergenceExprOf convergenceAllEnrolled)
        ++ convergenceBuilderFindings { };
      convergenceMutants = {
        convergenceBuilderIgnored = convergenceBuilderFindings {
          built = {
            slug = "example/followed";
            attrPrefix = "";
          };
        };
        convergencePrefixDropped = convergenceBuilderFindings {
          built = {
            slug = "example/builder";
            attrPrefix = "";
          };
        };
        convergenceFormerForgotten = convergenceBuilderFindings { builtBefore = [ ]; };
        convergenceLongerHolding = convergenceFindings convergenceDeployed (
          mutateText "convergenceLongerHolding" "'checks.x86_64-linux.nixos-magnetite', 14400"
            "'checks.x86_64-linux.nixos-magnetite', 28800"
            (ruleNamed "ConvergenceBehind").expr
        );
        convergenceHostDropped =
          let
            dropped = convergenceDeployed // {
              hosts = lib.remove "rosegold" convergenceDeployed.hosts;
            };
          in
          convergenceFindings convergenceDeployed (convergenceExprOf dropped);
        convergenceEnrollmentIgnored = convergenceFindings (
          convergenceDeployed
          // {
            enrolled = [ "cinnabar" ];
            observeOnly = [ ];
          }
        ) (ruleNamed "ConvergenceBehind").expr;
      };
      convergenceRenderClause =
        assert lib.assertMsg (
          convergenceActual == [ ]
        ) "fleet-alert ConvergenceBehind rendering: ${builtins.toJSON convergenceActual}";
        assert lib.assertMsg (lib.all (f: f != [ ]) (lib.attrValues convergenceMutants))
          "fleet-alert accepted a ConvergenceBehind rendering mutant: ${
            builtins.toJSON (builtins.attrNames (lib.filterAttrs (_: f: f == [ ]) convergenceMutants))
          }";
        pkgs.runCommand "fleet-alert-convergence-render-clause" { } ''
          echo ${lib.escapeShellArg "ok: ConvergenceBehind renders the holding times of ${builtins.toJSON self.lib.fleetConvergence.hosts}, converging ${builtins.toJSON (lib.subtractLists convergenceDeployed.observeOnly convergenceDeployed.enrolled)}"}
          ${lib.concatMapStrings (n: ''
            echo ${lib.escapeShellArg "mutant ${n} rejected: ${builtins.head convergenceMutants.${n}}"}
          '') (builtins.attrNames convergenceMutants)}
          touch "$out"
        '';

      # ConvergenceHeldOrWaiting posts at priority low, opens every day, and reads only the converging hosts' rows,
      # none while nothing is enrolled.
      dailyListOf =
        convergence:
        lib.findFirst (r: r.alert == "ConvergenceHeldOrWaiting")
          (throw "fleet-alert check: no ConvergenceHeldOrWaiting")
          (self.lib.fleetAlertRules { inherit lib hosts convergence; }).rules;
      dailyListFindings =
        convergence: rule:
        let
          converging = lib.filter (
            n: lib.elem n convergence.enrolled && !lib.elem n convergence.observeOnly
          ) convergence.hosts;
          clause =
            if converging == [ ] then
              "FROM deploy_record WHERE false)"
            else
              "FROM deploy_record WHERE host IN (${lib.concatMapStringsSep ", " (n: "'${n}'") converging}))";
        in
        lib.optional ((rule.window.daily or false) != true || rule.window ? weekday)
          "its window ${builtins.toJSON (rule.window or null)} does not open every day"
        ++ lib.optional (
          rule.severity != "info"
        ) "its severity ${rule.severity} does not post at priority low"
        ++ lib.optional (!lib.hasInfix clause rule.expr) "no clause ${builtins.toJSON clause}";
      dailyListDeployed = ruleNamed "ConvergenceHeldOrWaiting";
      dailyListActual =
        dailyListFindings convergenceDeployed dailyListDeployed
        ++ dailyListFindings convergenceAllEnrolled (dailyListOf convergenceAllEnrolled);
      dailyListMutants = {
        dailyListWeekly = dailyListFindings convergenceDeployed (
          dailyListDeployed
          // {
            window = removeAttrs dailyListDeployed.window [ "daily" ] // {
              weekday = 1;
            };
          }
        );
        dailyListWarning = dailyListFindings convergenceDeployed (
          dailyListDeployed // { severity = "warning"; }
        );
        dailyListEnrollmentIgnored = dailyListFindings (
          convergenceDeployed
          // {
            enrolled = [ "cinnabar" ];
            observeOnly = [ ];
          }
        ) dailyListDeployed;
      };
      dailyListRenderClause =
        assert lib.assertMsg (
          dailyListActual == [ ]
        ) "fleet-alert ConvergenceHeldOrWaiting rendering: ${builtins.toJSON dailyListActual}";
        assert lib.assertMsg (lib.all (f: f != [ ]) (lib.attrValues dailyListMutants))
          "fleet-alert accepted a ConvergenceHeldOrWaiting rendering mutant: ${
            builtins.toJSON (builtins.attrNames (lib.filterAttrs (_: f: f == [ ]) dailyListMutants))
          }";
        pkgs.runCommand "fleet-alert-daily-list-render-clause" { } ''
          echo ${lib.escapeShellArg "ok: ConvergenceHeldOrWaiting posts daily at priority low over ${builtins.toJSON (lib.subtractLists convergenceDeployed.observeOnly convergenceDeployed.enrolled)}"}
          ${lib.concatMapStrings (n: ''
            echo ${lib.escapeShellArg "mutant ${n} rejected: ${builtins.head dailyListMutants.${n}}"}
          '') (builtins.attrNames dailyListMutants)}
          touch "$out"
        '';

      # The release rules' settings, beside the queries alert-rule-sql runs.
      releaseRuleNames = [
        "ReleaseAwaited"
        "ConvergenceWaitingForKey"
        "DeployHeadUnverified"
        "HandDeployUnfinished"
      ];
      releaseRulesOf =
        convergence:
        lib.genAttrs releaseRuleNames (
          ruleIn (self.lib.fleetAlertRules { inherit lib hosts convergence; }).rules
        );
      releaseFindings =
        convergence: r:
        let
          awaited = r.ReleaseAwaited;
          key = r.ConvergenceWaitingForKey;
          head = r.DeployHeadUnverified;
          converging = lib.filter (
            n: lib.elem n convergence.enrolled && !lib.elem n convergence.observeOnly
          ) convergence.hosts;
          keyClause =
            if converging == [ ] then
              "FROM deploy_record WHERE false)"
            else
              "FROM deploy_record WHERE host IN (${lib.concatMapStringsSep ", " (n: "'${n}'") converging}))";
        in
        lib.optional (
          awaited.severity != "info"
        ) "ReleaseAwaited's severity ${awaited.severity} does not post at priority low"
        ++
          lib.optional (!(awaited.window.daily or false))
            "ReleaseAwaited's window ${builtins.toJSON (awaited.window or null)} does not open every day"
        ++
          lib.concatMap
            (
              rule:
              lib.optional (
                rule.severity != "warning"
              ) "${rule.alert}'s severity is ${rule.severity}, not warning"
              ++ lib.optional (rule ? window) "${rule.alert} waits for a window"
            )
            [
              key
              head
              r.HandDeployUnfinished
            ]
        ++ lib.optional (
          r.HandDeployUnfinished.for != "0s"
        ) "HandDeployUnfinished waits longer than the 3 h its query asks for"
        ++ lib.optional (
          !(r.HandDeployUnfinished.storedEvents or false)
        ) "HandDeployUnfinished never posts a line that names no fleet host"
        ++ lib.optional (
          !lib.hasInfix keyClause key.expr
        ) "ConvergenceWaitingForKey has no clause ${builtins.toJSON keyClause}";
      releaseDeployed = releaseRulesOf convergenceDeployed;
      releaseActual =
        releaseFindings convergenceDeployed releaseDeployed
        ++ releaseFindings convergenceAllEnrolled (releaseRulesOf convergenceAllEnrolled);
      releaseMutants =
        lib.mapAttrs
          (
            _: change:
            releaseFindings convergenceDeployed (lib.mapAttrs (n: r: (change.${n} or lib.id) r) releaseDeployed)
          )
          {
            awaitedWarning.ReleaseAwaited = r: r // { severity = "warning"; };
            awaitedEveryRun.ReleaseAwaited = r: removeAttrs r [ "window" ];
            keyInfo.ConvergenceWaitingForKey = r: r // { severity = "info"; };
            headInfo.DeployHeadUnverified = r: r // { severity = "info"; };
            handInfo.HandDeployUnfinished = r: r // { severity = "info"; };
            handMorningOnly.HandDeployUnfinished = r: r // { inherit (releaseDeployed.ReleaseAwaited) window; };
            handFrozen.HandDeployUnfinished = r: removeAttrs r [ "storedEvents" ];
            handLater.HandDeployUnfinished = r: r // { for = "1h"; };
          }
        // {
          keyEnrollmentIgnored = releaseFindings (
            convergenceDeployed
            // {
              enrolled = [ "cinnabar" ];
              observeOnly = [ ];
            }
          ) releaseDeployed;
        };
      releaseRulesClause =
        assert lib.assertMsg (
          releaseActual == [ ]
        ) "fleet-alert release rules' rendering: ${builtins.toJSON releaseActual}";
        assert lib.assertMsg (lib.all (f: f != [ ]) (lib.attrValues releaseMutants))
          "fleet-alert accepted a release rule's rendering mutant: ${
            builtins.toJSON (builtins.attrNames (lib.filterAttrs (_: f: f == [ ]) releaseMutants))
          }";
        pkgs.runCommand "fleet-alert-release-rules-clause" { } ''
          echo "ok: ReleaseAwaited posts daily at priority low; ConvergenceWaitingForKey, DeployHeadUnverified and HandDeployUnfinished are warnings"
          ${lib.concatMapStrings (n: ''
            echo ${lib.escapeShellArg "mutant ${n} rejected: ${builtins.head releaseMutants.${n}}"}
          '') (builtins.attrNames releaseMutants)}
          touch "$out"
        '';

      # The series an expression reads: its names, less the strings, label
      # matchers, ranges and label lists, that no parenthesis follows.
      seriesOf =
        expr:
        let
          without =
            pattern: text:
            lib.concatMapStrings (p: if lib.isList p then " " else p) (builtins.split pattern text);
          bare = lib.pipe expr [
            (without ''"[^"]*"'')
            (without "[{][^}]*[}]")
            (without "[[][^]]*[]]")
            (without "(by|without|on|ignoring|group_left|group_right) *[(][^)]*[)]")
          ];
          words = lib.concatMap (p: lib.optional (lib.isList p) (lib.head p)) (
            builtins.split "([a-zA-Z0-9_:.]+ *[(]?)" bare
          );
          names = lib.filter (w: builtins.match "[a-zA-Z_:][a-zA-Z0-9_:]*" w != null) (map lib.trim words);
        in
        lib.unique (
          lib.subtractLists [
            "and"
            "bool"
            "offset"
            "or"
            "unless"
          ] names
        );
      signalFindings =
        {
          rules,
          mayBeAbsent,
          ...
        }:
        let
          read = lib.concatMap (
            r:
            map (series: {
              inherit (r) alert;
              inherit series;
              watched = lib.any (p: seriesOf p.selector == [ series ]) r.presence;
            }) (seriesOf (r.expr + lib.optionalString (r ? tellNow) " or ${r.tellNow}"))
          ) (lib.filter (r: r ? expr && r.language == "promql") rules);
        in
        map (s: "${s.alert} reads ${s.series}, which is neither in its presence nor in mayBeAbsent") (
          lib.filter (s: !s.watched && !mayBeAbsent ? ${s.series}) read
        )
        ++ lib.concatMap (
          series:
          lib.optional (lib.trim mayBeAbsent.${series} == "") "mayBeAbsent gives no reason for ${series}"
          ++ lib.optional (
            !lib.any (s: s.series == series) read
          ) "mayBeAbsent names ${series}, which no rule reads"
          ++ map (s: "mayBeAbsent names ${series}, which ${s.alert} watches") (
            lib.filter (s: s.series == series && s.watched) read
          )
        ) (builtins.attrNames mayBeAbsent);
      signalMutants =
        let
          planted =
            change:
            signalFindings (
              rules // { rules = map (r: if r.alert == "HostOOMKill" then r // change r else r) rules.rules; }
            );
          absent = change: signalFindings (rules // { mayBeAbsent = rules.mayBeAbsent // change; });
        in
        {
          signalUnnamed = planted (r: {
            expr = "${r.expr} unless on (host_name) planted_series";
          });
          signalUnwatched = planted (_: {
            presence = [ ];
          });
          signalWithoutReason = absent { vanixiets_omnigraph_graphs = " "; };
          signalStale = absent { planted_series = "no rule reads it"; };
          signalWatchedToo = absent { node_vmstat_oom_kill = "a rule watches it"; };
        };
      signalsClause =
        # The expression is no rule's. It has each form whose words are not series.
        assert lib.assertMsg (
          seriesOf ''sum by (a, host_name) (rate(one_total{b="x or y", c!~"z{2}"}[5m] offset 1h)) / on (a) group_left (d) two:ratio > bool 1e3 and (time() - max(three_seconds{e="f"}) > 0.5) unless four or five''
          == [
            "one_total"
            "two:ratio"
            "three_seconds"
            "four"
            "five"
          ]
        ) "fleet-alert: seriesOf misreads an expression";
        assert lib.assertMsg (
          signalFindings rules == [ ]
        ) "fleet-alert series: ${builtins.toJSON (signalFindings rules)}";
        assert lib.assertMsg (lib.all (f: lib.length f == 1) (lib.attrValues signalMutants))
          "fleet-alert: each mutant of the rules' series must give one finding: ${builtins.toJSON signalMutants}";
        pkgs.runCommand "fleet-alert-signals-clause" { } ''
          echo "ok: every series of a PromQL rule is watched or may be absent for a reason"
          ${lib.concatMapStrings (n: ''
            echo ${lib.escapeShellArg "mutant ${n} rejected: ${builtins.head signalMutants.${n}}"}
          '') (builtins.attrNames signalMutants)}
          touch "$out"
        '';

      # The labels an expression answers with, as far as its text names them.
      # Of SQL, the columns of its outermost selects; of PromQL, the labels it
      # groups by or sets.
      labelsNamed =
        r:
        let
          text = lib.concatStrings (
            lib.imap0 (i: part: if lib.mod i 2 == 0 then part else "") (lib.splitString "'" r.expr)
          );
          outermost =
            (lib.foldl'
              (
                acc: part:
                if part == [ "(" ] then
                  acc // { depth = acc.depth + 1; }
                else if part == [ ")" ] then
                  acc // { depth = acc.depth - 1; }
                else if acc.depth == 0 then
                  acc // { text = acc.text + part; }
                else
                  acc
              )
              {
                depth = 0;
                text = "";
              }
              (builtins.split "([()])" text)
            ).text;
          columnsOf = select: lib.splitString "," (builtins.head (lib.splitString " FROM " select));
          nameOf =
            column:
            lib.last (lib.splitString " " (builtins.replaceStrings [ "\"" "." ] [ "" " " ] (lib.trim column)));
          groups = lib.concatMap lib.flatten (
            lib.filter builtins.isList (builtins.split "by \\(([^)]*)\\)|label_replace\\(" r.expr)
          );
        in
        if r.language or "promql" == "sql" then
          map nameOf (lib.concatMap columnsOf (lib.tail (lib.splitString "SELECT " outermost)))
        else
          map lib.trim (lib.concatMap (lib.splitString ",") (lib.filter (g: g != null) groups))
          ++ builtins.attrNames (fixtures.series.${r.alert} or { });
      namesSomebody =
        label: builtins.match ".*(user|account|login|fingerprint|key|person|actor).*|by" label != null;
      privateUnsaid = lib.filter (
        r: r ? expr && !r.subjectPrivate && lib.any namesSomebody (labelsNamed r)
      );
      # Rules whose expression does not hold the span they state.
      spanAlone = lib.filter (
        r:
        r.endsByClock or null != null
        && !(r ? window)
        && !lib.any (form: lib.hasInfix form r.expr) (
          [ "[${r.endsByClock}]" ]
          ++ lib.optional (lib.hasSuffix "m" r.endsByClock) "INTERVAL '${lib.removeSuffix "m" r.endsByClock} minutes'"
          ++ lib.optionals (lib.hasSuffix "h" r.endsByClock) (
            let
              hours = lib.toInt (lib.removeSuffix "h" r.endsByClock);
            in
            [
              "INTERVAL '${toString hours} hours'"
              "< ${toString (hours * 3600)}"
            ]
          )
        )
      );
      factsClause =
        let
          planted = change: [ ((ruleNamed "HostOOMKill") // change) ];
          names = map (r: r.alert);
        in
        assert lib.assertMsg (lib.all (
          r: r ? subjectPrivate && r ? endsByClock
        ) wholeTable) "fleet-alert: the rules file leaves out subjectPrivate or endsByClock for a rule";
        assert lib.assertMsg (privateUnsaid rules.rules == [ ])
          "fleet-alert: these rules' labels name a user, a login or a key, and they do not say so with subjectPrivate: ${toString (names (privateUnsaid rules.rules))}";
        assert lib.assertMsg (spanAlone rules.rules == [ ])
          "fleet-alert: these rules' expressions do not hold their endsByClock: ${toString (names (spanAlone rules.rules))}";
        assert lib.assertMsg (
          lib.all (r: privateUnsaid [ (r // { subjectPrivate = false; }) ] != [ ]) (
            lib.filter (r: r.subjectPrivate) rules.rules
          )
          && lib.length (lib.filter (r: r.subjectPrivate) rules.rules) > 0
        ) "fleet-alert: a rule whose subjectPrivate is taken away is accepted";
        assert lib.assertMsg (
          privateUnsaid (planted {
            expr = "sum by (host_name, user) (planted)";
          }) != [ ]
          &&
            privateUnsaid (planted {
              language = "sql";
              expr = "SELECT host, concat(account) AS value FROM (SELECT account FROM t)";
            }) == [ ]
        ) "fleet-alert: the labels an expression names are misread";
        assert lib.assertMsg (
          spanAlone (planted {
            endsByClock = "11m";
          }) != [ ]
        ) "fleet-alert: an endsByClock changed alone is accepted";
        pkgs.runCommand "fleet-alert-facts-clause" { } ''
          echo "ok: every rule says whether its labels name somebody and whether it ends by the clock"
          touch "$out"
        '';

      # What a rule may not say of whom it is for.
      audienceClause =
        let
          accepted =
            change:
            (builtins.tryEval (
              rules.rule (
                {
                  alert = "Planted";
                  expr = "planted";
                  for = "5m";
                  severity = "warning";
                  subjectPrivate = false;
                  endsByClock = null;
                }
                // change
              )
            )).success;
          agents = {
            audience = "agents";
          };
          morning = {
            window = {
              daily = true;
              start = "09:00";
              end = "09:05";
            };
            endsByClock = "5m";
          };
          refused = {
            unknownAudience.audience = "nobody";
            criticalForAgents = agents // {
              severity = "critical";
            };
            neverTold = agents // {
              tellPersonAfter = null;
            };
            toldAfterNothing = agents // {
              tellPersonAfter = "0m";
            };
            windowForAgents = agents // {
              inherit (morning) window endsByClock;
            };
            privateUnsaid.subjectPrivate = null;
            endUnsaid.endsByClock = "a while";
            windowOfAnotherLength = morning // {
              endsByClock = "10m";
            };
            waitForPerson.tellPersonAfter = "24h";
            tellNowForPerson.tellNow = "planted > 1";
          };
          wrong = builtins.attrNames (lib.filterAttrs (_: accepted) refused);
        in
        assert lib.assertMsg (lib.all accepted [
          { }
          morning
          agents
          (
            agents
            // {
              tellPersonAfter = "2h";
              tellNow = "planted > 1";
            }
          )
        ]) "fleet-alert: a rule for a person or for agents is refused";
        assert lib.assertMsg (wrong == [ ]) "fleet-alert: rules accepted: ${toString wrong}";
        assert lib.assertMsg (
          (rules.rule (
            agents
            // {
              alert = "Planted";
              severity = "info";
              subjectPrivate = false;
              endsByClock = null;
            }
          )).tellPersonAfter == "24h"
        ) "fleet-alert: a rule for agents tells a person after 24 h where it names no time";
        pkgs.runCommand "fleet-alert-audience-clause" { } ''
          echo "ok: a rule for agents is not critical and has an end of its waiting"
          touch "$out"
        '';

      # Each rule about main or a scheduled step ends with a post of its own, for which one of
      # severity info needs its `resolved` text.
      mainRules =
        lib.genAttrs
          [
            "MainNotJudged"
            "MainRed"
            "MainStepFailed"
            "MainTextFindings"
            "ScheduledStepFailed"
            "ScheduledStepSilent"
          ]
          (
            ruleIn
              (self.lib.fleetAlertRules {
                inherit lib hosts;
                scheduledSteps = [
                  {
                    repository = "s/one";
                    schedule = "hourly";
                    step = "compare";
                    longestSilenceHours = 3;
                  }
                ];
                convergence = convergenceDeployed;
              }).rules
          );
      mainFindings =
        rules:
        lib.concatMap (
          rule:
          let
            severity = if rule.alert == "MainTextFindings" then "info" else "warning";
          in
          lib.optional (
            rule.severity != severity
          ) "${rule.alert}'s severity is ${rule.severity}, not ${severity}"
          ++ lib.optional (!(rule.annotations ? resolved)) "${rule.alert} has no text for its end"
        ) (lib.attrValues rules);
      louder = {
        info = "warning";
        warning = "critical";
      };
      quieter = {
        info = "none";
        warning = "info";
      };
      mainMutants = lib.concatMapAttrs (n: r: {
        "${n}Louder" = mainFindings (
          mainRules
          // {
            ${n} = r // {
              severity = louder.${r.severity};
            };
          }
        );
        "${n}Quieter" = mainFindings (
          mainRules
          // {
            ${n} = r // {
              severity = quieter.${r.severity};
            };
          }
        );
        "${n}NoEnd" = mainFindings (
          mainRules
          // {
            ${n} = r // {
              annotations = removeAttrs r.annotations [ "resolved" ];
            };
          }
        );
      }) mainRules;
      mainRulesClause =
        assert lib.assertMsg (
          mainFindings mainRules == [ ]
        ) "fleet-alert rules about main: ${builtins.toJSON (mainFindings mainRules)}";
        assert lib.assertMsg (lib.all (f: f != [ ]) (lib.attrValues mainMutants))
          "fleet-alert accepted a mutant of a rule about main: ${
            builtins.toJSON (builtins.attrNames (lib.filterAttrs (_: f: f == [ ]) mainMutants))
          }";
        pkgs.runCommand "fleet-alert-main-rules-clause" { } ''
          echo "ok: MainRed, MainNotJudged, MainStepFailed and the rules about scheduled steps are warnings and MainTextFindings is quieter, each with a text for its end"
          ${lib.concatMapStrings (n: ''
            echo ${lib.escapeShellArg "mutant ${n} rejected: ${builtins.head mainMutants.${n}}"}
          '') (builtins.attrNames mainMutants)}
          touch "$out"
        '';

      evaluatorWith =
        transition:
        self.lib.fleetAlertEvaluator pkgs {
          ntfySend = lib.getExe ntfySendStub;
          inherit transition;
        };
      realEvaluator = evaluatorWith transitionJq;

      # The evaluator's configuration for a rule list, and the database each
      # query of that list belongs to, which the fixture server enforces.
      checkConfig = rulesList: {
        file = pkgs.writeText "fleet-alert-check-config.json" (
          builtins.toJSON {
            storeUrl = "http://127.0.0.1:1";
            user = "regulator";
            # The evaluator's deadlines count wall-clock seconds, which a
            # loaded builder stretches; no leg tests them, and R9.5 holds the
            # deployed ones, so here they are out of reach of any run.
            queryTimeoutSec = 300;
            queryDeadlineSec = 3600;
            postDeadlineSec = 3600;
            topic = "fleet-alerts";
            heartbeatTopic = "fleet-heartbeat";
            stateFile = "/nonexistent/state.json";
            heartbeatFile = "/nonexistent/heartbeat";
            heartbeatGraceSec = 180;
            transitionFile = "/nonexistent/transitions.jsonl";
            evaluatedFile = "/nonexistent/evaluated";
            failedLog = "/nonexistent/failed.log";
            inherit (rules) recordedQuery;
            rules = rulesList;
          }
        );
        databases = queryDatabases rulesList;
      };
      realConfig = checkConfig evaluatorRules;

      # The database of every query the evaluator may send, read from each
      # rule's declared `database` (stand-up-devloop-collection design D2,
      # D17): its expression, presence selectors and attribution queries in
      # its own, and the reporting selector system_memory_usage_bytes in
      # RuleSignalMissing's. The fixture server answers 400 to a query sent
      # to any other database, so the evaluator's routing is judged against
      # the rule table.
      queryDatabases =
        rulesList:
        let
          missing = lib.findFirst (
            r: r.alert == "RuleSignalMissing"
          ) (throw "fleet-alert check: no RuleSignalMissing rule") rulesList;
          pairs = [
            {
              query = "count by (host_name) (system_memory_usage_bytes)";
              inherit (missing) database;
            }
            {
              query = rules.recordedQuery;
              database = "devloop";
            }
          ]
          ++ lib.concatMap (
            r:
            lib.optional (r ? expr) {
              query = r.expr;
              inherit (r) database;
            }
            ++
              map
                (query: {
                  inherit query;
                  inherit (r) database;
                })
                (
                  lib.optional (r ? tellNow) r.tellNow
                  ++ lib.optionals (r ? goesOn) (
                    [
                      r.goesOn
                      r.fireNow
                    ]
                    ++ lib.attrValues r.facts
                  )
                )
            ++ map (p: {
              query = "count by (host_name) (${p.selector})";
              inherit (r) database;
            }) r.presence
            ++ lib.concatMap (
              a:
              map (host: {
                query = builtins.replaceStrings [ "<host>" ] [ host ] a.query;
                inherit (r) database;
              }) attributedHosts
            ) r.attribution
          ) rulesList;
          byQuery = lib.mapAttrs (_: ps: lib.unique (map (p: p.database) ps)) (
            lib.groupBy (p: p.query) pairs
          );
          conflicting = lib.filterAttrs (_: ds: builtins.length ds > 1) byQuery;
        in
        assert lib.assertMsg (
          conflicting == { }
        ) "fleet-alert check: queries declared in two databases: ${builtins.toJSON conflicting}";
        pkgs.writeText "fleet-alert-databases.json" (
          builtins.toJSON (lib.mapAttrs (_: builtins.head) byQuery)
        );

      # Tuesday 2026-10-27 12:00 UTC: outside WeeklyPipelineTest's window.
      t0 = 1793102400;
      minute = n: t0 + 60 * n;

      selectors = lib.unique (
        [ "system_memory_usage_bytes" ] ++ lib.concatMap (r: map (p: p.selector) r.presence) evaluatorRules
      );

      seriesOn =
        host: alert:
        fixtures.series.${alert}
        // lib.optionalAttrs (fixtures.series.${alert} ? host_name) { host_name = host; };

      vector = at: series: {
        status = "success";
        data = {
          resultType = "vector";
          result = map (s: {
            inherit (s) metric;
            value = [
              at
              s.value
            ];
          }) series;
        };
      };

      # An SQL answer in GreptimeDB 1.2.1's records shape
      # (GreptimeTeam/greptimedb@v1.2.1 src/servers/src/http.rs:291-338): the
      # column `value`, then one column per other key of the rows, which the
      # evaluator reads as labels, and one array per row; no row keeps the
      # schema, as HttpRecordsOutput::try_new does for an empty result
      # (:365-375).
      sqlAnswer =
        rows:
        let
          labels = lib.unique (lib.concatMap (row: builtins.attrNames (removeAttrs row [ "value" ])) rows);
        in
        {
          records = {
            schema.column_schemas = [
              {
                name = "value";
                data_type = "Float64";
              }
            ]
            ++ map (name: {
              inherit name;
              data_type = "String";
            }) labels;
            rows = map (row: [ row.value ] ++ map (name: row.${name} or null) labels) rows;
          };
        };

      attributionAnswers =
        at: host:
        lib.listToAttrs (
          lib.zipListsWith (
            entry: series:
            lib.nameValuePair (builtins.replaceStrings [ "<host>" ] [ host ] entry.query) (
              vector at (
                map (
                  s: s // { metric = s.metric // lib.optionalAttrs (s.metric != { }) { host_name = host; }; }
                ) series
              )
            )
          ) (ruleNamed "HostMemoryPressure").attribution fixtures.attribution
        );

      # Every query the evaluator may issue in one run, with this step's
      # answers: presence selectors return the reporting hosts unless
      # listed in `missing`; the expressions of the leg's rules (its `rules`,
      # the real table by default) return the step's `series`;
      # `error` replaces every answer with that HTTP status. The reporting
      # hosts are the fleet's always-on hosts, stated here independently of
      # the rules' `alwaysOn`, and the step's `reporting`, less its `silent`.
      alwaysOnHosts = [
        "magnetite"
        "cinnabar"
      ];
      stepAnswers =
        rulesList: step:
        let
          reporting = lib.subtractLists (step.silent or [ ]) (
            lib.unique (alwaysOnHosts ++ step.reporting or [ ])
          );
          missing = step.missing or [ ];
          series = step.series or { };
          presence = lib.listToAttrs (
            map (
              selector:
              lib.nameValuePair "count by (host_name) (${selector})" (
                vector step.at (
                  map (host: {
                    metric.host_name = host;
                    value = "1";
                  }) (if builtins.elem selector missing then [ ] else reporting)
                )
              )
            ) selectors
          );
          # A PromQL rule's series are label sets, each answered with value
          # "1"; an SQL rule's are rows, each { value = <number>; }. A
          # step's `sqlError` replaces the answer of every SQL rule on devloop with
          # that HTTP status, and `unknownTables` that of every SQL rule on the
          # databases it names with the store's for a table it does not know.
          ruleAnswers = lib.listToAttrs (
            map (
              r:
              lib.nameValuePair r.expr (
                if r.language == "sql" then
                  if step ? sqlError && r.database == "devloop" then
                    { status = step.sqlError; }
                  else if builtins.elem r.database (step.unknownTables or [ ]) then
                    {
                      status = 400;
                      error = "Failed to plan SQL: Table not found: greptime.${r.database}.fixture";
                    }
                  else
                    sqlAnswer (series.${r.alert} or [ ])
                else
                  vector step.at (
                    map (labels: {
                      metric = labels;
                      value = "1";
                    }) (series.${r.alert} or [ ])
                  )
              )
            ) (builtins.filter (r: r ? expr) rulesList)
          );
          answers =
            presence
            // ruleAnswers
            // lib.listToAttrs (
              map (
                r:
                lib.nameValuePair r.tellNow (
                  vector step.at (
                    map (metric: {
                      inherit metric;
                      value = "1";
                    }) (step.tellNow or [ ])
                  )
                )
              ) (builtins.filter (r: r ? tellNow) rulesList)
            )
            // {
              ${rules.recordedQuery} = sqlAnswer (step.recorded or [ ]);
            }
            // lib.listToAttrs (
              map (r: lib.nameValuePair r.goesOn (vector step.at [ ])) (builtins.filter (r: r ? goesOn) rulesList)
            )
            // lib.optionalAttrs (step ? disk) (diskAnswers step)
            // lib.foldl' (acc: host: acc // attributionAnswers step.at host) { } attributedHosts;
        in
        if step ? error then lib.mapAttrs (_: _: { status = step.error; }) answers else answers;

      responsesFile =
        leg:
        pkgs.writeText "fleet-alert-responses.json" (
          builtins.toJSON (
            lib.listToAttrs (
              lib.imap0 (
                i: step: lib.nameValuePair (toString i) (stepAnswers (leg.rules or evaluatorRules) step)
              ) leg.steps
            )
          )
        );

      both = [
        "magnetite"
        "stibnite"
      ];
      # The hosts a fixture leg may report a memory rule firing on, each of
      # whose attribution queries the fixture answers.
      attributedHosts = both ++ [ "pyrite" ];

      # A rule's condition holds from minute 0 to its `for` plus one, then
      # clears: one FIRING at its `for`, none on the next run, one RESOLVED
      # 5 min after it was last seen.
      fireAndResolve =
        alert:
        let
          f = (ruleNamed alert).for / 60;
          priority = priorityOf (ruleNamed alert).severity;
        in
        {
          name = "${alert} fires once after its for of ${toString f} min and resolves once 5 min after it clears";
          steps = map (n: {
            at = minute n;
            series = lib.optionalAttrs (n <= f + 1) { ${alert} = [ (seriesOn "magnetite" alert) ]; };
          }) (lib.range 0 (f + 7));
          expect = [
            "${toString f} [FIRING] ${alert} magnetite ${priority}"
            "${toString (f + 6)} [RESOLVED] ${alert} magnetite ${priority}"
          ];
          transitions = [
            "${toString f} fired ${alert} magnetite"
            "${toString (f + 6)} resolved ${alert} magnetite"
          ];
          messages = lib.optionals ((ruleNamed alert).attribution != [ ]) [
            "nix-instantiate 471 MB, nix-eval-jobs 400 MB, niks3 314 MB"
            "4120 MB"
            "960 MB"
            "omits swapped-out pages"
          ];
        };

      # F61: the probe's series for a drifted nixbot on magnetite, as the
      # rule's expression answers it, posts one warning whose title names
      # magnetite and whose message names the database and the reindex;
      # a matching database's 0 is not answered, as promtoolRehearsal's
      # collation test shows of PromQL itself.
      collationDriftLeg = fireAndResolve "PostgresqlCollationDrift" // {
        messages = [
          "datname=nixbot"
          "collversion_recorded=2.42"
          "REFRESH COLLATION VERSION"
        ];
      };

      # The stale last success of magnetite's Rauthy, as the rule's expression answers it, posts one
      # warning whose title names magnetite and whose message names the part,
      # its check and the runbook; promtoolRehearsal's backup stale test shows
      # when PromQL answers it.
      backupStaleLeg = fireAndResolve "PostgresqlBackupStale" // {
        messages = [
          "development/operations/postgresql-backup.md"
          "part=rauthy-main"
          "-backup-check"
        ];
      };

      # A NixOS host's stuck worker, as the rule's expression answers it on
      # minutes 0 and 1, posts one warning at once whose message starts the
      # triage with the stalled client, nothing while the store answers
      # nothing, and one RESOLVED 5 min after it was last seen; run only at
      # the minutes that decide it, within the fixture budget.
      # promtoolRehearsal's worker stuck test shows when PromQL answers it.
      workerStuckNixos = {
        name = "workerStuckNixos: a worker over 4 h on minutes 0 and 1 fires one NixDaemonWorkerStuck magnetite at 0, posts nothing at 2, and resolves once at 6";
        steps =
          map
            (n: {
              at = minute n;
              series = lib.optionalAttrs (n <= 1) {
                NixDaemonWorkerStuck = [ (seriesOn "magnetite" "NixDaemonWorkerStuck") ];
              };
            })
            [
              0
              1
              2
              6
              7
            ];
        expect = [
          "0 [FIRING] NixDaemonWorkerStuck magnetite default"
          "3 [RESOLVED] NixDaemonWorkerStuck magnetite default"
        ];
        messages = [ "kill the stalled client first" ];
      };

      # A rule's condition holds from minute 0 to its `for` plus one, as in
      # fireAndResolve, run only at the minutes that decide it, within the
      # fixture budget: at the start, a minute before its `for` (pending),
      # at its `for` (one FIRING), the next two (no repeat, then cleared),
      # 5 min after it was last seen (one RESOLVED), and after.
      fireAndResolveAt =
        alert:
        let
          f = (ruleNamed alert).for / 60;
          priority = priorityOf (ruleNamed alert).severity;
        in
        {
          name = "${alert} fires once after its for of ${toString f} min and resolves once 5 min after it clears, run at the deciding minutes";
          steps =
            map
              (n: {
                at = minute n;
                series = lib.optionalAttrs (n <= f + 1) { ${alert} = [ (seriesOn "magnetite" alert) ]; };
              })
              [
                0
                (f - 1)
                f
                (f + 1)
                (f + 2)
                (f + 6)
                (f + 7)
              ];
          expect = [
            "2 [FIRING] ${alert} magnetite ${priority}"
            "5 [RESOLVED] ${alert} magnetite ${priority}"
          ];
        };

      # magnetite's zroot/root/podman above 85 % of its quota, as the
      # rule's expression answers it, posts one warning whose message names
      # the dataset and where to look; promtoolRehearsal's dataset quota
      # test shows when PromQL answers it.
      datasetQuotaLeg = fireAndResolveAt "ZfsDatasetQuotaFilling" // {
        messages = [
          "dataset=zroot/root/podman"
          "zfs list -o space -r"
        ];
      };

      # magnetite's omnigraph-server not ready, as the rule's expression
      # answers it, posts one warning whose title names magnetite and whose
      # message names the runbook; promtoolRehearsal's not-serving test shows
      # when PromQL answers it.
      notServingLeg = fireAndResolveAt "OmnigraphNotServing" // {
        messages = [ "development/operations/omnigraph.md" ];
      };

      # magnetite's stale omnigraph backup stamp, as the rule's expression
      # answers it, posts one warning whose title names magnetite and whose
      # message names the runbook; promtoolRehearsal's omnigraph backup
      # stale test shows when PromQL answers it.
      omnigraphBackupStaleLeg = fireAndResolveAt "OmnigraphBackupStale" // {
        messages = [ "development/operations/omnigraph.md" ];
      };

      # The omnigraph rules expect their series on the hosts whose row
      # notifies omnigraph-server and restic-backups-omnigraph. The table is
      # rendered with magnetite's row notifying both, and neither, so the
      # legs hold whatever magnetite's row says.
      omnigraphTableNotifying =
        units:
        builtins.fromJSON
          (tableOf {
            hosts = hosts // {
              magnetite = hosts.magnetite // {
                notifiedUnits =
                  lib.subtractLists [
                    "omnigraph-server"
                    "restic-backups-omnigraph"
                  ] hosts.magnetite.notifiedUnits
                  ++ units;
              };
            };
          }).json;
      omnigraphSelectors = [
        "vanixiets_omnigraph_ready"
        "vanixiets_omnigraph_backup_last_success_timestamp_seconds"
      ];
      # Run at the start, before the 30 min of RuleSignalMissing, at them
      # and after.
      omnigraphSignalMissingLeg = {
        name = "no omnigraph readiness or backup stamp for 30 min while magnetite reports and notifies omnigraph-server and restic-backups-omnigraph raises one RuleSignalMissing for each omnigraph rule";
        rules = omnigraphTableNotifying [
          "omnigraph-server"
          "restic-backups-omnigraph"
        ];
        steps =
          map
            (n: {
              at = gap n;
              missing = omnigraphSelectors;
            })
            [
              0
              5
              6
              7
            ];
        expect = [
          "2 [FIRING] RuleSignalMissing default"
          "2 [FIRING] RuleSignalMissing default"
        ];
        messages = [
          "rule=OmnigraphNotServing"
          "rule=OmnigraphBackupStale"
        ];
      };
      omnigraphNotExpectedLeg = {
        name = "no omnigraph readiness or backup stamp for 30 min posts nothing while no host notifies omnigraph-server or restic-backups-omnigraph";
        rules = omnigraphTableNotifying [ ];
        steps =
          map
            (n: {
              at = gap n;
              missing = omnigraphSelectors;
            })
            [
              0
              6
            ];
        expect = [ ];
      };

      # darwin-agent-session-telemetry design D9: pyrite's Langfuse failures
      # above its sends post one FIRING and one RESOLVED at priority low;
      # a day without that condition posts nothing.
      langfuseBlocked =
        let
          rule = ruleNamed "LangfuseSendFailing";
          f = rule.for / 60;
          priority = priorityOf rule.severity;
        in
        # Runs at the minutes that decide the rule, within the fixture
        # budget: pending, still pending, its `for` reached, still firing,
        # cleared, 5 min after it was last seen, and after. On magnetite,
        # a host the fixture reports (an unreported host's instances are
        # frozen); an info instance whose rule has no text for its end posts
        # no RESOLVED.
        {
          name = "LangfuseSendFailing fires once after its for of ${toString f} min and posts nothing when it clears";
          steps =
            map
              (n: {
                at = minute n;
                series = lib.optionalAttrs (n <= f + 1) {
                  LangfuseSendFailing = [ (seriesOn "magnetite" "LangfuseSendFailing") ];
                };
              })
              [
                0
                (f / 2)
                f
                (f + 1)
                (f + 2)
                (f + 6)
                (f + 7)
              ];
          expect = [ "2 [FIRING] LangfuseSendFailing magnetite ${priority}" ];
        };
      langfuseHealthy =
        let
          f = (ruleNamed "LangfuseSendFailing").for / 60;
        in
        {
          name = "LangfuseSendFailing stays silent while Langfuse takes the spans";
          steps =
            map
              (n: {
                at = minute n;
                series = { };
              })
              [
                0
                f
                (f + 7)
              ];
          expect = [ ];
        };

      # Every answer of runs 1 to 8 is an error, so the first query of each
      # database fails and its other queries are skipped: three requests per
      # run, and one StoreQueryFailing for each of app, devloop and fleet.
      storeErrorLeg = {
        name = "a store error on every database freezes a firing HostOOMKill, raises one StoreQueryFailing per database after 3 min, heartbeats, and resumes";
        steps = [
          {
            at = minute 0;
            series.HostOOMKill = [ (seriesOn "magnetite" "HostOOMKill") ];
          }
        ]
        ++ map (n: {
          at = minute n;
          error = 503;
          requests = 3;
        }) (lib.range 1 8)
        ++ map (n: { at = minute n; }) (lib.range 9 14);
        expect = [
          "0 [FIRING] HostOOMKill magnetite high"
          "4 [FIRING] StoreQueryFailing app high"
          "4 [FIRING] StoreQueryFailing devloop high"
          "4 [FIRING] StoreQueryFailing fleet high"
          "13 [RESOLVED] StoreQueryFailing app high"
          "13 [RESOLVED] StoreQueryFailing devloop high"
          "13 [RESOLVED] StoreQueryFailing fleet high"
          "14 [RESOLVED] HostOOMKill magnetite high"
        ];
        messages = [
          "the store did not answer queries on fleet"
          "the store did not answer queries on devloop"
        ];
      };

      silentHostLeg = {
        name = "stibnite falls silent with HostOOMKill firing, posts nothing until it reports, then resolves once";
        steps = [
          {
            at = minute 0;
            reporting = both;
            series.HostOOMKill = [ (seriesOn "stibnite" "HostOOMKill") ];
          }
        ]
        ++ map (n: { at = minute n; }) (lib.range 1 10)
        ++ [
          {
            at = minute 11;
            reporting = both;
            series.HostOOMKill = [ (seriesOn "stibnite" "HostOOMKill") ];
          }
        ]
        ++ map (n: {
          at = minute n;
          reporting = both;
        }) (lib.range 12 16);
        expect = [
          "0 [FIRING] HostOOMKill stibnite high"
          "16 [RESOLVED] HostOOMKill stibnite high"
        ];
      };

      # Frozen time is not absence (design D11, D15): S3's live timeline of
      # 2026-10-18 (logs/s3-evidence/7.6-oom-store-resolved-20261018T095420Z.log),
      # where HostOOMKill, last seen before a 7 min store stop, resolved on
      # the first run after the store returned. The absence clock restarts at
      # the first unfrozen run, so the instance resolves 5 min after it.
      storeThawLeg = {
        name = "HostOOMKill last seen before 7 runs of store error resolves 5 min after the store answers again, not on its first answer";
        steps =
          map oomRuns (lib.range 0 2)
          ++ map (n: {
            at = minute n;
            error = 503;
            requests = 3;
          }) (lib.range 3 9)
          ++ map (n: { at = minute n; }) (lib.range 10 16);
        expect = [
          "0 [FIRING] HostOOMKill magnetite high"
          "6 [FIRING] StoreQueryFailing app high"
          "6 [FIRING] StoreQueryFailing devloop high"
          "6 [FIRING] StoreQueryFailing fleet high"
          "14 [RESOLVED] StoreQueryFailing app high"
          "14 [RESOLVED] StoreQueryFailing devloop high"
          "14 [RESOLVED] StoreQueryFailing fleet high"
          "15 [RESOLVED] HostOOMKill magnetite high"
        ];
      };

      # Review F7 (FA scenario `The dev-loop database stops answering`): the
      # burn rule's SQL answers 500 on runs 1 to 6 while fleet answers.
      # HostOOMKill, seen on run 0 only, resolves 5 min later on run 5,
      # inside the devloop failure; StoreQueryFailing for devloop, first
      # raised on run 1, fires on run 4 after its 3 min, names devloop, and
      # resolves 5 min after run 6, its last failing run.
      devloopFailureLeg = {
        name = "a devloop failure raises StoreQueryFailing for devloop after 3 min while HostOOMKill on fleet fires and resolves as usual";
        steps = [
          (oomRuns 0)
        ]
        ++ map (n: {
          at = minute n;
          sqlError = 500;
        }) (lib.range 1 6)
        ++ map (n: { at = minute n; }) (lib.range 7 11);
        expect = [
          "0 [FIRING] HostOOMKill magnetite high"
          "4 [FIRING] StoreQueryFailing devloop high"
          "5 [RESOLVED] HostOOMKill magnetite high"
          "11 [RESOLVED] StoreQueryFailing devloop high"
        ];
        messages = [ "the store did not answer queries on devloop" ];
      };

      # Before ironstar has reported anything the store does not know its
      # table, and that is no fault; the same answer for a table of devloop is
      # one. Once ironstar has reported, its rules judge: the one about its
      # staging copy is for agents and posts nothing.
      unknownTableLeg = {
        name = "an unknown table is a fault on devloop and none on app, where ironstar's silence is told once it has reported";
        steps = [
          {
            at = minute 0;
            unknownTables = [
              "app"
              "devloop"
            ];
            logged = [ (noAnswerOn "devloop") ];
            unlogged = [ (noAnswerOn "app") ];
          }
          {
            at = minute 3;
            unknownTables = [ "devloop" ];
            series =
              lib.genAttrs
                [
                  "IronstarSilent"
                  "IronstarStagingSilent"
                ]
                (_: [
                  {
                    host_name = "magnetite";
                    value = "no report since Oct 27, 7:50 AM ET";
                  }
                ]);
          }
        ];
        expect = [
          "1 [FIRING] IronstarSilent magnetite high"
          "1 [FIRING] StoreQueryFailing devloop high"
        ];
        transitions = [
          "1 fired IronstarSilent magnetite"
          "1 fired IronstarStagingSilent magnetite"
          "1 fired StoreQueryFailing -"
        ];
        messages = [ "no report since Oct 27, 7:50 AM ET" ];
      };
      noAnswerOn = database: "the store did not answer queries on ${database}";

      hostThawLeg = {
        name = "HostOOMKill on stibnite last seen before 7 silent runs resolves 5 min after stibnite reports again, not on its first report";
        steps =
          map (n: {
            at = minute n;
            reporting = both;
            series.HostOOMKill = [ (seriesOn "stibnite" "HostOOMKill") ];
          }) (lib.range 0 1)
          ++ map (n: { at = minute n; }) (lib.range 2 8)
          ++ map (n: {
            at = minute n;
            reporting = both;
          }) (lib.range 9 15);
        expect = [
          "0 [FIRING] HostOOMKill stibnite high"
          "14 [RESOLVED] HostOOMKill stibnite high"
        ];
      };

      gap = n: t0 + 300 * n;
      signalGapLeg = {
        name = "node_vmstat_oom_kill empty for 30 min while magnetite reports raises one RuleSignalMissing";
        steps = map (n: {
          at = gap n;
          missing = [ "node_vmstat_oom_kill" ];
        }) (lib.range 0 7);
        expect = [ "6 [FIRING] RuleSignalMissing default" ];
        messages = [ "rule=HostOOMKill" ];
      };
      # The always-on hosts' collectors stop exporting while the store answers
      # (S3 review F1): node_vmstat_oom_kill's gap raises nothing, because no
      # expected host reports, but magnetite and cinnabar are always-on, so
      # each one's own silence raises RuleSignalMissing 10 min after it last
      # reported.
      alwaysOnSilentLeg = {
        name = "magnetite and cinnabar silent for 40 min while the store answers raise RuleSignalMissing for each 10 min after they last reported, none for node_vmstat_oom_kill, and resolve when they report again";
        steps =
          map (n: { at = gap n; }) (lib.range 0 1)
          ++ map (n: {
            at = gap n;
            silent = alwaysOnHosts;
            missing = [ "node_vmstat_oom_kill" ];
          }) (lib.range 2 9)
          ++ map (n: { at = gap n; }) (lib.range 10 11);
        expect = [
          "3 [FIRING] RuleSignalMissing cinnabar default"
          "3 [FIRING] RuleSignalMissing magnetite default"
          "10 [RESOLVED] RuleSignalMissing cinnabar default"
          "10 [RESOLVED] RuleSignalMissing magnetite default"
        ];
        messages = [ "selector=system_memory_usage_bytes" ];
      };

      # design D9: the rules read their expected and always-on hosts from
      # flake.lib.observabilityHosts. The legs about pyrite render the real
      # table with its `collect` set each way, so they hold whatever pyrite's
      # row says.
      tableWith =
        pyrite:
        builtins.fromJSON
          (tableOf {
            hosts = hosts // {
              pyrite = hosts.pyrite // pyrite;
            };
          }).json;
      pyriteRules = tableWith { collect = true; };
      pyriteConfig = checkConfig pyriteRules;
      # pyrite also always-on, so the leg judges both halves of the filter.
      notCollectingRules = tableWith {
        collect = false;
        alwaysOn = true;
      };
      notCollectingConfig = checkConfig notCollectingRules;
      # The stored names of the NVMe series, which the rules' presence
      # selectors must equal for the legs below to see them missing.
      smartSelectors = map (alert: fixtures.series.${alert}.__name__) [
        "NvmeCriticalWarning"
        "NvmeWearHigh"
      ];

      # cinnabar is always-on (FAI `An always-on host's silence is
      # reported`): silent from 10 min to 50 min while magnetite reports.
      cinnabarSilentLeg = {
        name = "cinnabar silent for 40 min while magnetite reports raises RuleSignalMissing cinnabar 10 min after it last reported, and resolves when it reports again";
        steps =
          map (n: { at = gap n; }) (lib.range 0 1)
          ++ map (n: {
            at = gap n;
            silent = [ "cinnabar" ];
          }) (lib.range 2 9)
          ++ map (n: { at = gap n; }) (lib.range 10 11);
        expect = [
          "3 [FIRING] RuleSignalMissing cinnabar default"
          "10 [RESOLVED] RuleSignalMissing cinnabar default"
        ];
        messages = [ "selector=system_memory_usage_bytes" ];
      };

      # Laptops are not always-on: pyrite, with HostOOMKill firing, and
      # electrum fall silent for 40 min while magnetite and cinnabar report.
      laptopSilentLeg = {
        name = "pyrite, with HostOOMKill firing, and electrum silent for 40 min post nothing after the FIRING: no silence, no resolution, no repeat";
        rules = pyriteRules;
        steps = [
          {
            at = gap 0;
            reporting = [
              "pyrite"
              "electrum"
            ];
            series.HostOOMKill = [ (seriesOn "pyrite" "HostOOMKill") ];
          }
        ]
        ++ map (n: { at = gap n; }) (lib.range 1 8);
        expect = [ "0 [FIRING] HostOOMKill pyrite high" ];
      };

      # The NVMe rules expect only the hosts with SMART devices: no SMART
      # series is missing while pyrite is silent, and both are once it
      # reports host memory for their 30 min.
      nvmeExpectsPyriteLeg = {
        name = "no SMART series for 30 min posts nothing while pyrite is silent, then one RuleSignalMissing for each NVMe rule 30 min after pyrite reports";
        rules = pyriteRules;
        steps =
          map (n: {
            at = gap n;
            missing = smartSelectors;
          }) (lib.range 0 6)
          ++ map (n: {
            at = gap n;
            reporting = [ "pyrite" ];
            missing = smartSelectors;
          }) (lib.range 7 13);
        expect = [
          "13 [FIRING] RuleSignalMissing default"
          "13 [FIRING] RuleSignalMissing default"
        ];
        messages = [
          "rule=NvmeCriticalWarning"
          "rule=NvmeWearHigh"
        ];
      };

      # A host whose collect is false is neither expected nor always-on:
      # pyrite, collect false and alwaysOn true, reports host memory with
      # no SMART series for 35 min, then is silent for 40 min.
      notCollectingLeg = {
        name = "pyrite, not collecting, reporting without SMART series for 35 min and then silent for 40 min posts nothing";
        rules = notCollectingRules;
        steps =
          map (n: {
            at = gap n;
            reporting = [ "pyrite" ];
            missing = smartSelectors;
          }) (lib.range 0 7)
          ++ map (n: {
            at = gap n;
            missing = smartSelectors;
          }) (lib.range 8 15);
        expect = [ ];
      };

      # A warning rule's condition holds from minute 0 and its critical
      # rule's from the warning's `for`, run only at the minutes that decide
      # them, within the fixture budget: the start, a minute before the
      # warning's `for` (pending), at it (one FIRING), the next minute (no
      # repeat), a minute before the critical rule's `for` from there
      # (pending), and at it (one FIRING at its own priority).
      escalationLeg =
        name: host: warn: critical:
        let
          w = (ruleNamed warn).for / 60;
          c = (ruleNamed critical).for / 60;
        in
        {
          inherit name;
          steps =
            map
              (n: {
                at = minute n;
                series = {
                  ${warn} = [ (seriesOn host warn) ];
                }
                // lib.optionalAttrs (n >= w) { ${critical} = [ (seriesOn host critical) ]; };
              })
              [
                0
                (w - 1)
                w
                (w + 1)
                (w + c - 1)
                (w + c)
              ];
          expect = [
            "2 [FIRING] ${warn} ${host} ${priorityOf (ruleNamed warn).severity}"
            "5 [FIRING] ${critical} ${host} ${priorityOf (ruleNamed critical).severity}"
          ];
        };

      # cinnabar's / is above 85 % from minute 0 and above 95 % from minute
      # 15: each rule fires after its own `for`, at its own priority.
      filesystemLeg =
        escalationLeg
          "cinnabar's / above 85 % for 15 min fires FilesystemFillingWarn at default, then above 95 % for 5 min fires FilesystemFull at high"
          "cinnabar"
          "FilesystemFillingWarn"
          "FilesystemFull";

      # magnetite's zroot is above 75 % allocated from minute 0 and above
      # 85 % from minute 30, and lists a data error from minute 30, whose
      # rule shares the critical rule's `for` and so its deciding minutes
      # (pending at 39, one FIRING at 40) within the fixture budget; the
      # messages name the pool and where to look.
      zpoolLeg =
        let
          w = (ruleNamed "ZfsPoolCapacityWarn").for / 60;
          errorsFor = (ruleNamed "ZfsPoolErrors").for;
          capacity =
            escalationLeg
              "magnetite's zroot above 75 % for 30 min fires ZfsPoolCapacityWarn at default, then above 85 % and a data error for 10 min fire ZfsPoolCapacityCritical at high and ZfsPoolErrors at default"
              "magnetite"
              "ZfsPoolCapacityWarn"
              "ZfsPoolCapacityCritical";
        in
        assert lib.assertMsg (errorsFor == (ruleNamed "ZfsPoolCapacityCritical").for)
          "fleet-alert check: the pool leg runs ZfsPoolErrors at ZfsPoolCapacityCritical's deciding minutes, so their `for` must match; give ZfsPoolErrors minutes of its own";
        capacity
        // {
          steps = map (
            step:
            step
            // lib.optionalAttrs (step.at >= minute w) {
              series = step.series // {
                ZfsPoolErrors = [ (seriesOn "magnetite" "ZfsPoolErrors") ];
              };
            }
          ) capacity.steps;
          expect = capacity.expect ++ [ "5 [FIRING] ZfsPoolErrors magnetite default" ];
          messages = [
            "zpool=zroot"
            "zfs list -o space"
            "zpool status -v"
          ];
        };

      nvmeLeg = {
        name = "pyrite's NVMe critical warning on one run fires NvmeCriticalWarning pyrite at once at high";
        rules = pyriteRules;
        steps = [
          {
            at = minute 0;
            reporting = [ "pyrite" ];
            series.NvmeCriticalWarning = [ (seriesOn "pyrite" "NvmeCriticalWarning") ];
          }
        ]
        ++ map (n: {
          at = minute n;
          reporting = [ "pyrite" ];
        }) (lib.range 1 2);
        expect = [ "0 [FIRING] NvmeCriticalWarning pyrite high" ];
      };

      # Mondays: 2026-10-26 is EDT (UTC-4), 2026-11-02 is EST (UTC-5).
      weekly = at: {
        inherit at;
        series.WeeklyPipelineTest = [ fixtures.series.WeeklyPipelineTest ];
      };
      windowLeg = {
        name = "WeeklyPipelineTest posts once at 09:02 New York time on both sides of the daylight-saving change, never at 08:59, 09:06 or 09:02 EDT clock time in EST";
        steps = map weekly [
          1793019720 # 2026-10-26 09:02 EDT
          1793019960 # 2026-10-26 09:06 EDT
          1793624520 # 2026-11-02 08:02 EST (13:02 UTC, 09:02 under a fixed EDT offset)
          1793627940 # 2026-11-02 08:59 EST
          1793628120 # 2026-11-02 09:02 EST
          1793628360 # 2026-11-02 09:06 EST
        ];
        expect = [
          "0 [FIRING] WeeklyPipelineTest low"
          "4 [FIRING] WeeklyPipelineTest low"
        ];
      };

      # ConvergenceHeldOrWaiting's answer on a run: the list, or no row.
      dailyList = at: list: {
        inherit at;
        series = lib.optionalAttrs (list != null) { ConvergenceHeldOrWaiting = [ { value = list; } ]; };
      };
      heldList = "pyrite is held by cameron at 0123456789ab until Oct 28, 9:00 AM ET";
      waitingList = "cinnabar waits for a push deploy of main fedcba987654";
      # The query of an SQL rule on devloop as the server records it at a
      # step, in the fixture legs' table.
      devloopQuery =
        alert: step: "${toString step} /v1/sql devloop ${(ruleIn evaluatorRules alert).expr}";
      # On t0's day and the next, in EDT (UTC-4). The 09:10 run, 6 min after the
      # list was last seen, ends the instance, as each minute's run does. Each
      # windowed rule's query is sent only inside its window: the list's at
      # 09:02 and 09:04, and CheckOutgrewItsClass's, at 08:30, on no run.
      dailyListLeg = {
        name = "ConvergenceHeldOrWaiting posts its list once at 09:02 New York time, not again when the list changes inside the window, and again on the next day";
        steps = [
          (dailyList 1793106120 heldList) # 09:02
          (dailyList 1793106240 "${heldList}\n${waitingList}") # 09:04
          (dailyList 1793106600 heldList) # 09:10
          (dailyList 1793192520 waitingList) # the next day, 09:02
        ];
        expect = [
          "0 [FIRING] ConvergenceHeldOrWaiting low"
          "3 [FIRING] ConvergenceHeldOrWaiting low"
        ];
        messages = [
          "value ${heldList}"
          "value ${waitingList}"
        ];
        recorded = map (devloopQuery "ConvergenceHeldOrWaiting") [
          0
          1
          3
        ];
        unqueried = [
          (devloopQuery "ConvergenceHeldOrWaiting" 2)
        ]
        ++ map (devloopQuery "CheckOutgrewItsClass") [
          0
          1
          2
          3
        ];
      };
      # ReleaseAwaited's line on two runs of one morning's window: one post.
      awaitedLine = "3 merges are not released, the oldest from Oct 26, 5:14 AM ET";
      releaseAwaitedLeg = {
        name = "ReleaseAwaited posts its line once at 09:02 New York time, and nothing on a later run in the window";
        steps =
          map
            (at: {
              inherit at;
              series.ReleaseAwaited = [ { value = awaitedLine; } ];
            })
            [
              1793106120 # 09:02
              1793106240 # 09:04
            ];
        expect = [ "0 [FIRING] ReleaseAwaited low" ];
        messages = [ "value ${awaitedLine}" ];
      };
      # Answered at minutes 0, 10 and 11: the wait for a key posts at once
      # and the head after its 10 min, each once.
      releaseWarningsLeg = {
        name = "ConvergenceWaitingForKey posts once at once, and DeployHeadUnverified once after 10 min, both at priority default";
        steps =
          map
            (n: {
              at = minute n;
              reporting = [ "cinnabar" ];
              series = {
                ConvergenceWaitingForKey = [
                  {
                    host_name = "cinnabar";
                    value = "the release of main 0123456789ab names the key, refused since Oct 26, 5:14 AM ET";
                  }
                ];
                DeployHeadUnverified = [
                  {
                    head = "fedcba9876543210fedcba9876543210fedcba98";
                    value = "there since Oct 26, 5:14 AM ET";
                  }
                ];
              };
            })
            [
              0
              10
              11
            ];
        expect = [
          "0 [FIRING] ConvergenceWaitingForKey cinnabar default"
          "1 [FIRING] DeployHeadUnverified default"
        ];
        messages = [
          "value the release of main 0123456789ab names the key, refused since Oct 26, 5:14 AM ET"
          "head=fedcba9876543210fedcba9876543210fedcba98"
        ];
      };
      # The leg's first run, for the mutants.
      dailyListFirst = dailyListLeg // {
        name = "ConvergenceHeldOrWaiting posts its list at 09:02 New York time, and CheckOutgrewItsClass is not queried";
        steps = lib.take 1 dailyListLeg.steps;
        expect = lib.take 1 dailyListLeg.expect;
        messages = lib.take 1 dailyListLeg.messages;
        recorded = [ (devloopQuery "ConvergenceHeldOrWaiting" 0) ];
        unqueried = [ (devloopQuery "CheckOutgrewItsClass" 0) ];
      };

      # One outgrown check on every run of CheckOutgrewItsClass's window,
      # 08:30 to 08:34 EDT on t0's day: one post. The one leg whose table
      # has the repository's own checks, so the evaluator sends the query that
      # lists every declared check, as in production.
      sizeWindowLeg = {
        name = "CheckOutgrewItsClass posts an outgrown check once over the five evaluations of its window";
        rules = wholeTable;
        steps = map (n: {
          at = minute n;
          series.CheckOutgrewItsClass = [ { value = "median 420.0 s"; } ];
        }) (lib.range 30 34);
        expect = [ "0 [FIRING] CheckOutgrewItsClass low" ];
        recorded = map (
          step: "${toString step} /v1/sql devloop ${(ruleNamed "CheckOutgrewItsClass").expr}"
        ) (lib.range 0 4);
        listed = declaredChecks;
      };

      # ChecksReadyToClassify's answer on a run: the list, or no row.
      readyList = at: list: {
        inherit at;
        series = lib.optionalAttrs (list != null) { ChecksReadyToClassify = [ { value = list; } ]; };
      };
      readyOne = "checks.x86_64-linux.fixture-unmeasured (medium): median 4.0 s of 3 runs, gives small";
      readyTwo = "${readyOne}\nchecks.aarch64-darwin.fixture-later (medium): median 6.0 s of 3 runs, gives small";
      # Mondays at 08:30 New York time: one post with the list, none when it
      # changes inside the window, the instance ended outside it, the list
      # answered and never queried on the other six days at 08:30, posted
      # again the next Monday, and no row and no post the Monday after.
      readyWeeklyLeg = {
        name = "ChecksReadyToClassify posts its list once on Monday at 08:30 New York time, on no other weekday, and again the next Monday";
        steps = [
          (readyList 1793017800 readyOne) # Mon 08:30 EDT, the Monday before windowLeg's first
          (readyList 1793017920 readyTwo) # 08:32
          (readyList 1793018700 readyOne) # 08:45
          (readyList 1793104200 readyOne) # Tue 08:30
          (readyList 1793190600 readyOne) # Wed
          (readyList 1793277000 readyOne) # Thu
          (readyList 1793363400 readyOne) # Fri
          (readyList 1793449800 readyOne) # Sat
          (readyList 1793539800 readyOne) # Sun 08:30 EST, the day standard time begins
          (readyList 1793626200 readyOne) # Mon 08:30 EST, windowLeg's second Monday
          (readyList 1794231000 null) # Mon 08:30 EST, a week later
        ];
        expect = [
          "0 [FIRING] ChecksReadyToClassify low"
          "9 [FIRING] ChecksReadyToClassify low"
        ];
        transitions = [
          "0 fired ChecksReadyToClassify -"
          "2 resolved ChecksReadyToClassify -"
          "9 fired ChecksReadyToClassify -"
          "10 resolved ChecksReadyToClassify -"
        ];
        messages = [ "value ${readyOne}" ];
        recorded = map (devloopQuery "ChecksReadyToClassify") [
          0
          1
          9
          10
        ];
        unqueried = map (devloopQuery "ChecksReadyToClassify") (lib.range 2 8);
      };

      restartLoopOn =
        host: unit: (seriesOn host "SystemdUnitRestartLoop") // { systemd_unit_name = unit; };
      budgetUnits = n: map (i: "budget-${toString i}.service") (lib.range 1 n);
      budgetFleetLeg = {
        name = "11 posts within 24 h, 3 a minute, are followed by exactly one AlertBudgetExceeded";
        steps = map (n: {
          at = minute n;
          series.SystemdUnitRestartLoop = map (restartLoopOn "magnetite") (
            budgetUnits (lib.min 11 (3 * n + 3))
          );
        }) (lib.range 0 5);
        expect =
          lib.concatMap (n: lib.replicate 3 "${toString n} [FIRING] SystemdUnitRestartLoop magnetite default")
            [
              0
              1
              2
            ]
          ++ lib.replicate 2 "3 [FIRING] SystemdUnitRestartLoop magnetite default"
          ++ [ "4 [FIRING] AlertBudgetExceeded default" ];
      };
      budgetLaptopLeg = {
        name = "4 posts about stibnite within 24 h are followed by exactly one AlertBudgetExceeded";
        steps = map (n: {
          at = minute n;
          reporting = both;
          series.SystemdUnitRestartLoop = map (restartLoopOn "stibnite") (budgetUnits (lib.min 4 (n + 3)));
        }) (lib.range 0 3);
        expect = lib.replicate 3 "0 [FIRING] SystemdUnitRestartLoop stibnite default" ++ [
          "1 [FIRING] SystemdUnitRestartLoop stibnite default"
          "2 [FIRING] AlertBudgetExceeded default"
        ];
      };

      # A hundred instances of one rule beside other rules' alerts, in the
      # window of the rule that has one instance per check.
      burstLeg = {
        name = "100 instances of one rule at once are one post, behind the more urgent ones, and post nothing on the next run";
        steps = map (n: {
          at = minute n;
          series = {
            HostOOMKill = [ (seriesOn "magnetite" "HostOOMKill") ];
            SystemdUnitRestartLoop = [ (restartLoopOn "magnetite" "one.service") ];
            CheckOutgrewItsClass = map (i: {
              attr = "checks.x86_64-linux.burst-${lib.fixedWidthNumber 3 i}";
              value = "median 420.0 s";
            }) (lib.range 1 100);
          };
        }) (lib.range 30 31);
        expect = [
          "0 [FIRING] HostOOMKill magnetite high"
          "0 [FIRING] SystemdUnitRestartLoop magnetite default"
          "0 [FIRING] CheckOutgrewItsClass (100) low"
        ];
        messages = [
          "100 at once:"
          "checks.x86_64-linux.burst-005: median 420.0 s"
          "and 95 more, on the dashboard \"Alerts\""
        ];
      };

      # 84 alerts of as many rules, which no post can join, against ntfy's
      # allowance: 60 posts at once, the heartbeat among them, then 12 a
      # minute. The one critical rule is the last by name.
      separateRules =
        map (
          n:
          (ruleNamed "HostOOMKill")
          // {
            alert = "Separate${lib.fixedWidthNumber 2 n}";
            expr = "separate_${toString n}";
            severity = if n == 84 then "critical" else "warning";
            presence = [ ];
            attribution = [ ];
          }
        ) (lib.range 1 84)
        ++ lib.filter (r: r.alert == "RuleSignalMissing") evaluatorRules;
      separateLeg = {
        name = "84 separate alerts past ntfy's rate all arrive once, the critical one first, and no run fails";
        rules = separateRules;
        steps =
          let
            run = n: after: times: {
              at = minute n;
              series = lib.listToAttrs (
                map (i: lib.nameValuePair "Separate${lib.fixedWidthNumber 2 i}" [ { value = "1"; } ]) (
                  lib.range 1 84
                )
              );
              refuse = {
                code = "429";
                inherit after times;
              };
            };
          in
          [
            (run 0 60 1)
            (run 1 12 1)
            (run 2 12 1)
            (run 3 12 0)
          ];
        expect =
          let
            sent =
              run:
              lib.concatMap (n: [
                "${toString run} [FIRING] Separate${lib.fixedWidthNumber 2 n} default"
              ]);
          in
          [ "0 [FIRING] Separate84 high" ]
          ++ sent 0 (lib.range 1 58)
          ++ sent 1 (lib.range 59 69)
          ++ sent 2 (lib.range 70 80)
          ++ sent 3 (lib.range 81 83)
          ++ [ "3 [FIRING] AlertBudgetExceeded default" ];
      };

      # Two alerts, of which the first is not accepted.
      twoAlerts = n: exit: {
        at = minute n;
        inherit exit;
        series = {
          HostOOMKill = [ (seriesOn "magnetite" "HostOOMKill") ];
          SystemdUnitRestartLoop = [ (restartLoopOn "magnetite" "one.service") ];
        };
      };
      refusedPostLeg =
        let
          refusing =
            n:
            twoAlerts n 1
            // {
              refuse = {
                code = "400";
                title = "HostOOMKill magnetite";
                times = 1;
              };
              logged = [ "fleet-alert: the post of HostOOMKill failed (HTTP 400)" ];
              unlogged = [ "[FIRING]" ];
            };
        in
        {
          name = "a post that ntfy refuses for itself fails 3 runs, the others being sent, then a post of the rule's name takes its place";
          steps =
            map refusing [
              0
              1
              2
            ]
            ++ [
              # ntfy still refuses the full text, which is not tried again.
              (
                refusing 3
                // {
                  exit = 0;
                  logged = [ ];
                  refuse = (refusing 3).refuse // {
                    times = 0;
                  };
                }
              )
              (twoAlerts 4 0)
            ];
          expect = [
            "0 [FIRING] SystemdUnitRestartLoop magnetite default"
            "3 [FIRING] HostOOMKill high"
          ];
          messages = [ "The full text of this alert could not be sent." ];
        };
      # One alert stays without an answer. While others go out beside it, no
      # time counts as waiting; once nothing does, it counts from then.
      oneUnansweredLeg = {
        name = "an alert without an answer fails the run only after 3 min in which nothing at all went out";
        steps =
          let
            beside =
              n: units: exit:
              let
                step = twoAlerts n exit;
              in
              step
              // {
                series = step.series // {
                  SystemdUnitRestartLoop = map (restartLoopOn "magnetite") (budgetUnits units);
                };
                refuse = {
                  code = "000";
                  title = "HostOOMKill";
                  times = 1;
                };
              };
          in
          [
            (beside 0 1 0)
            (beside 2 2 0)
            (beside 4 3 0)
            (beside 5 3 0)
            (beside 8 3 1)
          ];
        expect = map (n: "${toString n} [FIRING] SystemdUnitRestartLoop magnetite default") [
          0
          1
          2
        ];
      };
      wayLostLeg =
        let
          lost =
            n: exit: times:
            twoAlerts n exit
            // {
              refuse = {
                code = "000";
                after = 1;
                inherit times;
              };
            };
          second =
            step:
            step
            // {
              series = step.series // {
                SystemdUnitRestartLoop = step.series.SystemdUnitRestartLoop ++ [
                  (restartLoopOn "magnetite" "two.service")
                ];
              };
            };
        in
        {
          name = "posts whose way is lost for one run fail nothing, for 3 min fail the run, and each is sent once when it is back";
          steps = [
            (lost 0 0 2)
            (twoAlerts 1 0)
            (second (lost 2 0 1))
            (second (lost 4 0 1))
            (second (lost 5 1 1))
            (second (twoAlerts 6 0))
          ];
          expect = [
            "1 [FIRING] HostOOMKill magnetite high"
            "1 [FIRING] SystemdUnitRestartLoop magnetite default"
            "5 [FIRING] SystemdUnitRestartLoop magnetite default"
          ];
        };
      failedLine = at: "${toString at} greptimedb.service magnetite";
      oomRuns = n: {
        at = minute n;
        series.HostOOMKill = [ (seriesOn "magnetite" "HostOOMKill") ];
      };
      budgetFailedLogLeg = {
        name = "10 FAILED lines of the last 24 h and one FIRING exceed the budget";
        failedLog = map (i: failedLine (t0 - 600 * i)) (lib.range 1 10);
        steps = map oomRuns (lib.range 0 2);
        expect = [
          "0 [FIRING] HostOOMKill magnetite high"
          "1 [FIRING] AlertBudgetExceeded default"
        ];
      };
      budgetOldLogLeg = {
        name = "FAILED lines older than 24 h are not counted";
        failedLog =
          map (i: failedLine (t0 - 600 * i)) (lib.range 1 9)
          ++ map (i: failedLine (t0 - 90000 - i)) (lib.range 1 5);
        steps = map oomRuns (lib.range 0 2);
        expect = [ "0 [FIRING] HostOOMKill magnetite high" ];
      };
      unreadableLogLeg = {
        name = "an existing failed.log that cannot be read fails the run before any post";
        failedLogMode = "000";
        steps = [
          (
            oomRuns 0
            // {
              exit = 1;
              heartbeats = 0;
            }
          )
        ];
        expect = [ ];
      };
      retryLeg = {
        name = "failed heartbeats fail the run once none was accepted for 180 s, and the FIRING they left pending is posted once with the next accepted one";
        steps =
          let
            refused =
              n: exit:
              oomRuns n
              // {
                inherit exit;
                postStatus = 1;
              };
          in
          [
            # None was ever accepted, so the time counts from the first failure.
            (refused 0 0)
            (refused 3 1)
            (oomRuns 4)
            # From here it counts from the accepted one.
            (refused 6 0)
            (refused 7 1)
          ];
        expect = [ "2 [FIRING] HostOOMKill magnetite high" ];
      };

      # NixStoreStillFull's answers for a disk with the share `disk` in use and
      # a clean-up that says `relief`, {result, ended}, or nothing at all.
      storeRule = ruleNamed "NixStoreStillFull";
      diskAnswers =
        step:
        let
          disk = {
            host_name = "magnetite";
            mountpoint = "/nix";
          };
          answer =
            metric: value:
            vector step.at [
              {
                inherit metric;
                value = toString value;
              }
            ];
          none = vector step.at [ ];
          said = metric: value: if step ? relief then answer metric value else none;
          host = {
            host_name = "magnetite";
          };
          share = "0.${toString step.disk}";
        in
        {
          ${storeRule.expr} = if step.disk > 85 then answer disk share else none;
          ${storeRule.goesOn} = if step.disk > 80 then answer disk share else none;
          ${storeRule.fireNow} = answer host (
            if
              step ? relief
              && lib.elem step.relief.result [
                "failed"
                "not-enough"
              ]
            then
              step.relief.ended
            else
              0
          );
          ${storeRule.facts.free} = said (host // { limit = "quota"; }) 41000000000;
          ${storeRule.facts.result} = said (host // { inherit (step.relief) result; }) 1;
          ${storeRule.facts.ended} = said host step.relief.ended;
          ${storeRule.facts.held_until} = said host 0;
          ${storeRule.facts.full_in} = said host 2592000;
          ${storeRule.facts.written} = said host step.at;
          ${storeRule.facts.disk_free} = answer host 41000000000;
        };
      storeRules = [ storeRule ] ++ lib.filter (r: r.alert == "RuleSignalMissing") evaluatorRules;
      storeLeg =
        let
          run = n: disk: result: ended: {
            at = minute n;
            inherit disk;
            relief = {
              inherit result;
              ended = minute ended;
            };
          };
        in
        {
          name = "a clean-up that failed is told at once, in one message until the disk is at 80 %, whatever the next ones do";
          rules = storeRules;
          steps = [
            (run 0 86 "none" 0)
            (run 3 83 "failed" 2)
            (run 13 83 "running" 0)
            (run 16 84 "failed" 15)
            (run 1500 82 "failed" 1495)
            (run 1501 79 "helped" 1501)
            (run 1507 79 "helped" 1501)
          ];
          expect = [
            "1 [FIRING] NixStoreStillFull magnetite high"
            "6 [RESOLVED] NixStoreStillFull magnetite high"
          ];
          messages = [
            "/nix is 83 % full. The limiting factor is its own quota."
            "41 GB are left."
            "The clean-up failed."
            "The Nix store's disk is back at 80 % or less"
          ];
        };
      storeSilentLeg = {
        name = "a full disk whose clean-up says nothing is told after 20 min";
        rules = storeRules;
        steps =
          map
            (n: {
              at = minute n;
              disk = 87;
            })
            [
              0
              20
            ];
        expect = [ "1 [FIRING] NixStoreStillFull magnetite high" ];
        messages = [ "The clean-up's state is not known." ];
      };

      # The text alone, over what the rule's facts can answer.
      storeTextCases =
        let
          at = 1798380000; # 14:00 UTC
          one = labels: value: [
            {
              inherit labels;
              value = toString value;
            }
          ];
          case = share: facts: {
            value = "0.${toString share}";
            now = at;
            since = at - 1200;
            facts = {
              free = one { limit = "quota"; } 41900000000 ++ one { limit = "pool"; } 60000000000;
              ended = one { } (at - 600);
              held_until = one { } 0;
              full_in = one { } 2592000;
              written = one { } (at - 60);
              disk_free = one { } 40000000000;
              result = one { result = "not-enough"; } 1;
            }
            // facts;
          };
          result = r: one { result = r; } 1;
          quota =
            share: "/nix is ${toString share} % full. The limiting factor is its own quota.\n41 GB are left.\n";
        in
        {
          cleaned = {
            given = case 83 { };
            says = quota 83 + "It was cleaned, and 83 % is still in use.";
          };
          failed = {
            given = case 86 { result = result "failed"; };
            says = quota 86 + "The clean-up failed.";
          };
          held = {
            given = case 86 {
              result = result "held";
              held_until = one { } (at + 5400);
            };
            says = quota 86 + "The clean-up is held back until 10:30 AM ET.";
          };
          notStarted = {
            given = case 86 {
              result = result "failed";
              ended = one { } (at - 86400);
            };
            says = quota 86 + "No clean-up has started.";
          };
          never = {
            given = case 86 { result = result "none"; };
            says = quota 86 + "No clean-up has started.";
          };
          waiting = {
            given = case 86 { result = result "waiting"; };
            says = quota 86 + "The clean-up waits for another collection to end.";
          };
          running = {
            given = case 86 {
              result = result "running";
              ended = one { } 0;
            };
            says = quota 86 + "The clean-up is running.";
          };
          pool = {
            given = case 86 {
              free = one { limit = "quota"; } 60000000000 ++ one { limit = "pool"; } 9000000000;
            };
            says = "/nix is 86 % full. The limiting factor is the ZFS pool that it shares with everything else on this server.\n9 GB are left.\nIt was cleaned, and 86 % is still in use.";
          };
          soon = {
            given = case 86 { full_in = one { } 21599; };
            says = "/nix is 86 % full. The limiting factor is its own quota.\n41 GB are left, enough for about 5 hours at this rate.\nIt was cleaned, and 86 % is still in use.";
          };
          sooner = {
            given = case 86 { full_in = one { } 1500; };
            says = "/nix is 86 % full. The limiting factor is its own quota.\n41 GB are left, enough for about 25 minutes at this rate.\nIt was cleaned, and 86 % is still in use.";
          };
          later = {
            given = case 86 { full_in = one { } 21600; };
            says = quota 86 + "It was cleaned, and 86 % is still in use.";
          };
          old = {
            given = case 86 {
              written = one { } (at - 301);
              full_in = one { } 1500;
            };
            says = "/nix is 86 % full.\n40 GB are left.\nThe clean-up's state is not known.";
          };
          missing = {
            given = case 86 (
              lib.genAttrs [ "free" "ended" "held_until" "full_in" "written" "result" ] (_: [ ])
            );
            says = "/nix is 86 % full.\n40 GB are left.\nThe clean-up's state is not known.";
          };
        };
      # Each with a case that must refuse it.
      storeTextMutants = {
        oldBelieved = {
          from = ".now - $at > 300";
          to = "false";
          fails = "old";
        };
        largerLimit = {
          from = "min_by";
          to = "max_by";
          fails = "cleaned";
        };
        alwaysHowLong = {
          from = "$s >= 21600";
          to = "false";
          fails = "later";
        };
        neverHowLong = {
          from = "$s >= 21600";
          to = "true";
          fails = "soon";
        };
        oldResult = {
          from = " or $ended < .since - 300";
          to = "";
          fails = "notStarted";
        };
        failureUnnamed = {
          from = "$result == \"failed\"";
          to = "false";
          fails = "failed";
        };
        holdUnnamed = {
          from = "$result == \"held\"";
          to = "false";
          fails = "held";
        };
      };
      storeTextClause =
        let
          say = builtins.readFile (self + "/modules/nixos/fleet-alert/nix-store-full.jq");
          run = text: name: ''
            TZDIR=${pkgs.tzdata}/share/zoneinfo TZ=America/New_York jq -r -f ${pkgs.writeText "nix-store-full.jq" text} ${
              pkgs.writeText "given.json" (builtins.toJSON storeTextCases.${name}.given)
            } > got
            if ! diff -u ${pkgs.writeText "says" (storeTextCases.${name}.says + "\n")} got; then exit 1; fi
          '';
        in
        pkgs.runCommand "fleet-alert-store-text" { nativeBuildInputs = [ pkgs.jq ]; } ''
          ${lib.concatMapStrings (name: ''
            (${run say name})
            echo "ok: ${name}"
          '') (builtins.attrNames storeTextCases)}
          ${lib.concatMapAttrsStringSep "" (name: m: ''
            if (${run (mutateText name m.from m.to say) m.fails}) > mutant.log 2>&1; then
              echo "FAIL: the case ${m.fails} accepted the mutant ${name}" >&2
              exit 1
            fi
            echo "mutant ${name} rejected: ${m.fails}"
          '') storeTextMutants}
          touch "$out"
        '';

      # The thresholds and the end of NixStoreStillFull, and that the two rules
      # that warn at 85 % leave its disk to it, by promtool.
      storeDiskTest =
        change:
        let
          asAlert = alert: expr: { inherit alert expr; };
          ruleFile = pkgs.writeText "fleet-alert-store-rules.yaml" (
            change (
              builtins.toJSON {
                groups = [
                  {
                    name = "store";
                    rules = [
                      (asAlert "Begins" storeRule.expr)
                      (asAlert "GoesOn" storeRule.goesOn)
                      (asAlert "FireNow" "${storeRule.fireNow} > 0")
                      (asAlert "Filling" (ruleNamed "FilesystemFillingWarn").expr)
                      (asAlert "Quota" (ruleNamed "ZfsDatasetQuotaFilling").expr)
                    ];
                  }
                ];
              }
            )
          );
          series = name: labels: values: {
            series = "${name}{${lib.concatStringsSep "," (lib.mapAttrsToList (k: v: "${k}=\"${v}\"") labels)}}";
            inherit values;
          };
          disk =
            host_name: mountpoint: used: free:
            map
              (
                s:
                series "system_filesystem_usage_bytes" {
                  inherit host_name mountpoint;
                  inherit (s) state;
                } s.values
              )
              [
                {
                  state = "used";
                  values = used;
                }
                {
                  state = "free";
                  values = free;
                }
              ];
          dataset = host_name: dataset: [
            (series "vanixiets_zfs_dataset_used_bytes" { inherit host_name dataset; } "90x5")
            (series "vanixiets_zfs_dataset_quota_bytes" { inherit host_name dataset; } "100x5")
          ];
          relief =
            name: labels: series "vanixiets_nix_store_relief_${name}" ({ host_name = "magnetite"; } // labels);
          at = minutes: alertname: labels: {
            eval_time = "${toString minutes}m";
            inherit alertname;
            exp_alerts = map (l: { exp_labels = l; }) labels;
          };
          store = [
            {
              host_name = "magnetite";
              mountpoint = "/nix";
            }
          ];
          host = [ { host_name = "magnetite"; } ];
        in
        pkgs.writeText "fleet-alert-store-test.yaml" (
          builtins.toJSON {
            rule_files = [ "${ruleFile}" ];
            evaluation_interval = "1m";
            tests = [
              {
                interval = "1m";
                input_series =
                  disk "magnetite" "/nix" "85 86 81 80 86" "15 14 19 20 14"
                  ++ disk "magnetite" "/home" "90x5" "10x5"
                  ++ disk "pyrite" "/nix" "90x5" "10x5"
                  ++ dataset "magnetite" "zroot/root/nix"
                  ++ dataset "magnetite" "zroot/root/docker"
                  ++ dataset "pyrite" "zroot/root/nix"
                  ++ [
                    (relief "last_end_timestamp_seconds" { } "_ 60 60 60 60")
                    (relief "result" { result = "failed"; } "_ 0 1 0 0")
                    (relief "result" { result = "not-enough"; } "_ 0 0 1 0")
                    (relief "result" { result = "helped"; } "_ 1 0 0 1")
                  ];
                alert_rule_test = [
                  (at 0 "Begins" [ ])
                  (at 1 "Begins" store)
                  (at 2 "Begins" [ ])
                  (at 2 "GoesOn" store)
                  (at 3 "GoesOn" [ ])
                  (at 0 "FireNow" [ ])
                  (at 1 "FireNow" [ ])
                  (at 2 "FireNow" host)
                  (at 3 "FireNow" host)
                  (at 4 "FireNow" [ ])
                  (at 4 "Filling" [
                    {
                      host_name = "magnetite";
                      mountpoint = "/home";
                    }
                    {
                      host_name = "pyrite";
                      mountpoint = "/nix";
                    }
                  ])
                  (at 4 "Quota" [
                    {
                      host_name = "magnetite";
                      dataset = "zroot/root/docker";
                    }
                    {
                      host_name = "pyrite";
                      dataset = "zroot/root/nix";
                    }
                  ])
                ];
              }
            ];
          }
        );
      storeDiskMutants = {
        beginsLower = [
          "> 0.85\""
          "> 0.8\""
        ];
        endsHigher = [
          "> 0.80\""
          "> 0.85\""
        ];
        endsLower = [
          "> 0.80\""
          "> 0.79\""
        ];
        failureUnheard = [
          "not-enough|failed"
          "not-enough"
        ];
        shortfallUnheard = [
          "not-enough|failed"
          "failed"
        ];
        helpHeard = [
          "not-enough|failed"
          "not-enough|failed|helped"
        ];
        fillingTwice = [
          " unless on (host_name, mountpoint) "
          " or on (host_name, mountpoint) 0 * "
        ];
        quotaTwice = [
          " unless on (host_name, dataset) "
          " or on (host_name, dataset) 0 * "
        ];
      };
      storeDiskClause =
        pkgs.runCommand "fleet-alert-store-disk" { nativeBuildInputs = [ pkgs.prometheus.cli ]; }
          ''
            promtool test rules ${storeDiskTest lib.id}
            ${lib.concatMapAttrsStringSep "" (name: pair: ''
              if promtool test rules ${
                storeDiskTest (mutateText name (builtins.elemAt pair 0) (builtins.elemAt pair 1))
              } > mutant.log 2>&1; then
                echo "FAIL: the disk's test accepted the mutant ${name}" >&2
                exit 1
              fi
              grep -q "exp:" mutant.log || { cat mutant.log >&2; exit 1; }
              echo "mutant ${name} rejected"
            '') storeDiskMutants}
            touch "$out"
          '';

      # One rule for agents, whose alert is posted to a person after an hour.
      agentsRules = [
        (
          (ruleNamed "HostOOMKill")
          // {
            alert = "ForAgents";
            audience = "agents";
            severity = "warning";
            tellPersonAfter = 3600;
            tellNow = "node_vmstat_oom_kill > 95";
            attribution = [ ];
          }
        )
      ]
      ++ lib.filter (r: r.alert == "RuleSignalMissing") evaluatorRules;
      agentsRun =
        n: more:
        {
          at = minute n;
          series.ForAgents = [ { host_name = "magnetite"; } ];
        }
        // more;
      agentsLeg = {
        name = "an alert for agents, once the store shows it, is posted to a person once, after an hour";
        rules = agentsRules;
        steps = [
          (agentsRun 0 { })
          (agentsRun 1 {
            recorded = [
              {
                rule = "ForAgents";
                instance = "host_name=magnetite";
                value = minute 0;
              }
            ];
          })
          (agentsRun 20 { })
          (agentsRun 60 { })
          (agentsRun 61 { })
        ];
        recorded = [ "1 /v1/sql devloop ${rules.recordedQuery}" ];
        expect = [ "3 [FIRING] ForAgents magnetite default" ];
        transitions = [ "0 fired ForAgents magnetite" ];
        told = [ "3 told ForAgents magnetite" ];
        messages = [ "It has stood open for 60 min." ];
      };
      agentsNowLeg = {
        name = "an alert for agents whose second query holds is posted at once";
        rules = agentsRules;
        steps = [ (agentsRun 0 { tellNow = [ { host_name = "magnetite"; } ]; }) ];
        expect = [ "0 [FIRING] ForAgents magnetite default" ];
        told = [ "0 told ForAgents magnetite" ];
      };
      # The last line of a failed run goes to phones, so no message holds a
      # query.
      queryUnprintedLeg = {
        name = "a query that fails is named by its rule and never printed";
        steps = [
          {
            at = minute 0;
            sqlError = 500;
            logged = [ "fleet-alert: HTTP 500 for the query of PullRequestQueueWaitBurn" ];
            unlogged = [ "SELECT" ];
          }
        ];
        expect = [ ];
      };
      unwritableLeg = {
        name = "a transition file that cannot be written fails the run, after its posts";
        steps = [
          (
            oomRuns 0
            // {
              exit = 1;
              transitionsMode = "0400";
              evaluated = null;
            }
          )
          (oomRuns 1 // { transitionsMode = "0600"; })
        ];
        expect = [ "0 [FIRING] HostOOMKill magnetite high" ];
        transitions = [ ];
        told = [ ];
      };

      evaluatedSpan = since: until: before: {
        since = minute since;
        until = minute until;
        before = if before == null then null else minute before;
      };
      # `evaluated` is what the file holds after the run, null for no file.
      evaluatedLeg = {
        name = "the evaluated span grows with each run, stands still at a store error, outlasts 180 s and begins anew after 240 s or an unreadable file";
        steps = [
          {
            at = minute 0;
            evaluated = evaluatedSpan 0 0 null;
          }
          {
            at = minute 1;
            evaluated = evaluatedSpan 0 1 null;
          }
          {
            at = minute 2;
            error = 503;
            evaluated = evaluatedSpan 0 1 null;
          }
          {
            at = minute 4;
            evaluated = evaluatedSpan 0 4 null;
          }
          {
            at = minute 8;
            evaluated = evaluatedSpan 8 8 4;
          }
          {
            at = minute 9;
            evaluated = evaluatedSpan 8 9 4;
          }
          {
            at = minute 10;
            evaluatedBefore = "{}";
            evaluated = evaluatedSpan 10 10 null;
          }
        ];
        expect = [ ];
      };
      # A configuration at whose last rule but one the reading stops, as jq
      # does at an expression that is no text. No query fails.
      brokenRuleConfig = realConfig // {
        file =
          pkgs.runCommand "fleet-alert-check-config-broken-rule.json" { nativeBuildInputs = [ pkgs.jq ]; }
            ''
              jq '([.rules | to_entries[] | select(.value | has("expr")) | .key] | .[-2]) as $at
                | .rules[$at].expr = 1' ${realConfig.file} > "$out"
            '';
      };
      brokenRuleLeg = {
        name = "a run that stops at a rule it cannot read claims no evaluated span and names the rules left out";
        steps = [
          {
            at = minute 0;
            logged = [ "fleet-alert: no query failed, but these rules were not evaluated: " ];
            evaluated = null;
          }
        ];
        expect = [ ];
      };

      # The fleet-alerting-interface scenario `The timeline is replayed`
      # (stand-up-devloop-collection design D17; tasks.md 5.1): the burn
      # rule's SQL answers one row, value 0.15, on 65 consecutive runs (runs
      # 1-65, indices 0-64), then no row. The expected posts are the spec's:
      # one FIRING at priority default on the 61st run (index 60), nothing on
      # runs 62-65 while the row persists, so a re-posting evaluator fails,
      # and one RESOLVED 5 min after the row disappears, on run 70 (index
      # 69), both titled without a host.
      burnRuleLeg = {
        name = "PullRequestQueueWaitBurn answered 0.15 on 65 runs fires once on the 61st, posts nothing on the 62nd to 65th, and resolves once 5 min after its row disappears";
        steps = map (n: {
          at = minute n;
          series = lib.optionalAttrs (n <= 64) { PullRequestQueueWaitBurn = [ { value = 0.15; } ]; };
        }) (lib.range 0 69);
        expect = [
          "60 [FIRING] PullRequestQueueWaitBurn default"
          "69 [RESOLVED] PullRequestQueueWaitBurn default"
        ];
        messages = [ "value 0.15" ];
      };

      # SshLoginWithUndeclaredKey's row for one login on pyrite, answered on
      # two runs while pyrite reports: one FIRING at priority high on the
      # first, titled with the host and carrying the labels and the value,
      # and nothing on the second.
      loginUndeclaredLeg = {
        name = "SshLoginWithUndeclaredKey answered one login on pyrite posts once at high priority with its labels and nothing on the next run";
        steps = map (n: {
          at = minute n;
          reporting = [ "pyrite" ];
          series.SshLoginWithUndeclaredKey = [
            {
              host_name = "pyrite";
              account = "cameron";
              key_type = "ED25519";
              fingerprint = "SHA256:fx-undeclared";
              method = "publickey";
              value = "1 login, first 2026-12-21 10:00:00, last 2026-12-21 10:00:00, from 10.0.0.1";
            }
          ];
        }) (lib.range 0 1);
        expect = [ "0 [FIRING] SshLoginWithUndeclaredKey pyrite high" ];
        transitions = [ "0 fired SshLoginWithUndeclaredKey pyrite" ];
        messages = [
          "account=cameron"
          "key_type=ED25519"
          "fingerprint=SHA256:fx-undeclared"
          "method=publickey"
          "value 1 login, first 2026-12-21 10:00:00, last 2026-12-21 10:00:00, from 10.0.0.1"
        ];
      };

      # TernAttachWithUndeclaredKey's row for one attach on pyrite while pyrite
      # reports no host memory: it posts once, at once, at priority high.
      attachUndeclaredLeg = {
        name = "TernAttachWithUndeclaredKey answered one attach on pyrite posts once at high priority with its labels and nothing on the next run";
        steps = map (n: {
          at = minute n;
          series.TernAttachWithUndeclaredKey = [
            {
              host_name = "pyrite";
              account = "cameron";
              fingerprint = "SHA256:fx-undeclared-attach";
              method = "tern";
              value = "1 attach, first 2026-12-22 10:00:00, last 2026-12-22 10:00:00, from 10.0.0.1";
            }
          ];
        }) (lib.range 0 1);
        expect = [ "0 [FIRING] TernAttachWithUndeclaredKey pyrite high" ];
        transitions = [ "0 fired TernAttachWithUndeclaredKey pyrite" ];
        messages = [
          "account=cameron"
          "fingerprint=SHA256:fx-undeclared-attach"
          "method=tern"
        ];
      };

      # SshLoginRecordSilent's row for pyrite, answered at minutes 0, 59, 60
      # and 61 while pyrite reports: pending until its `for` of 1 h, one
      # FIRING at priority default at minute 60 (run 2), and nothing at 61.
      loginSilentLeg = {
        name = "SshLoginRecordSilent answered for pyrite fires once at default priority after 1 h and posts nothing on the next run";
        steps =
          map
            (n: {
              at = minute n;
              reporting = [ "pyrite" ];
              series.SshLoginRecordSilent = [
                {
                  host_name = "pyrite";
                  value = "host memory last reported 2026-12-21 10:00:00, and no login row received in 24 h";
                }
              ];
            })
            [
              0
              59
              60
              61
            ];
        expect = [ "2 [FIRING] SshLoginRecordSilent pyrite default" ];
        messages = [ "no login row received in 24 h" ];
      };

      # SshLoginWithUndeclaredKey's row for a login on pyrite while pyrite
      # reports no host memory: the rule sets storedEvents, so its instance
      # is not frozen and posts at once. The mutant storedEventsFrozen,
      # transition.jq without that exemption, posts nothing.
      loginSilentHostLeg = {
        name = "SshLoginWithUndeclaredKey answered for pyrite while pyrite reports no host memory posts at once at high priority";
        steps = [
          {
            at = minute 0;
            series.SshLoginWithUndeclaredKey = [
              {
                host_name = "pyrite";
                account = "root";
                key_type = "ED25519";
                fingerprint = "SHA256:fx-silent-host";
                method = "publickey";
                value = "1 login, first 2026-12-21 10:00:00, last 2026-12-21 10:00:00, from 10.0.0.1";
              }
            ];
          }
        ];
        expect = [ "0 [FIRING] SshLoginWithUndeclaredKey pyrite high" ];
        transitions = [ "0 fired SshLoginWithUndeclaredKey pyrite" ];
        messages = [ "fingerprint=SHA256:fx-silent-host" ];
      };

      # Design D17's two-database leg (tasks.md 5.5): one PromQL rule on fleet
      # and the burn rule on devloop in one run. The server records each
      # request's path and database; the leg requires exactly one PromQL
      # request for HostOOMKill's expression on fleet and one /v1/sql request
      # for the burn rule's on devloop, the spec scenario's databases.
      twoDatabaseRules = builtins.filter (
        r:
        builtins.elem r.alert [
          "HostOOMKill"
          "PullRequestQueueWaitBurn"
          "StoreQueryFailing"
          "RuleSignalMissing"
        ]
      ) evaluatorRules;
      twoDatabaseConfig = checkConfig twoDatabaseRules;
      twoDatabaseLeg = {
        name = "one run queries HostOOMKill on fleet through PromQL and PullRequestQueueWaitBurn on devloop through SQL";
        steps = [
          {
            at = minute 0;
            series = {
              HostOOMKill = [ (seriesOn "magnetite" "HostOOMKill") ];
              PullRequestQueueWaitBurn = [ { value = 0.15; } ];
            };
          }
        ];
        expect = [ "0 [FIRING] HostOOMKill magnetite high" ];
        recorded = [
          "0 /v1/prometheus/api/v1/query fleet ${(ruleNamed "HostOOMKill").expr}"
          "0 /v1/sql devloop ${(ruleNamed "PullRequestQueueWaitBurn").expr}"
        ];
      };

      # Store errors and silent hosts freeze instance state: a time-relative
      # rule's pending instance across a freeze, over the rendered
      # HostProbeStale. Value sources: the step-indexed posts typed in each
      # leg from the requirement's scenarios, against the evaluator's posts
      # over the fixture server.
      stale = [ fixtures.series.HostProbeStale ];
      # stibnite reports from minute 0 to 5, its probe stale from its last
      # sample at 5; silent from 10 to 125 (24 runs 5 min apart), the store
      # answering its last sample at 10 only; then reports from 126 with the
      # condition as `wake` gives it.
      freezeTimeline =
        wake:
        map (n: {
          at = minute n;
          reporting = [ "stibnite" ];
          series = lib.optionalAttrs (n == 5) { HostProbeStale = stale; };
        }) (lib.range 0 5)
        ++ map (n: {
          at = minute (10 + 5 * n);
          series = lib.optionalAttrs (n == 0) { HostProbeStale = stale; };
        }) (lib.range 0 23)
        ++ map (n: {
          at = minute n;
          reporting = [ "stibnite" ];
          series = lib.optionalAttrs (wake n) { HostProbeStale = stale; };
        }) (lib.range 126 140);
      pendingAcrossFreeze = {
        name = "pendingAcrossFreeze: HostProbeStale true at stibnite's last sample, 2 h silent, then true for 2 runs after wake and false after posts nothing";
        steps = freezeTimeline (n: n <= 127);
        expect = [ ];
      };
      pendingAfterWake = {
        name = "pendingAfterWake: HostProbeStale true for 11 min after stibnite wakes fires once, 10 min after wake";
        steps = freezeTimeline (n: n <= 137);
        # Step 40 is minute 136: 6 runs before the silence, 24 silent, then 126 + 10.
        expect = [ "40 [FIRING] HostProbeStale stibnite default" ];
      };

      # Expected hosts by platform. Value sources: the Linux-only selectors
      # typed here from the design's applicability table, against the
      # presence selectors and expected hosts the rules render from a host
      # table in which stibnite collects. magnetite and cinnabar are not
      # marked always-on, so their silence, which leaves stibnite the only
      # reporting host, raises nothing of its own.
      linuxSelectors = [
        "system_linux_memory_available_bytes"
        "system_paging_usage_bytes"
        "node_zfs_arc_size"
        "node_zfs_arc_c_min"
        "node_zfs_zpool_state"
        "vanixiets_zpool_capacity_ratio"
        "vanixiets_zpool_data_errors"
        "vanixiets_zpool_device_errors"
        "node_vmstat_oom_kill"
        "systemd_unit_state"
        "systemd_service_restarts_total"
      ];
      onlyStibniteTable =
        stibnite:
        hosts
        // {
          stibnite = hosts.stibnite // stibnite;
          magnetite = hosts.magnetite // {
            alwaysOn = false;
          };
          cinnabar = hosts.cinnabar // {
            alwaysOn = false;
          };
        };
      onlyStibniteRules =
        stibnite:
        builtins.fromJSON
          (tableOf {
            hosts = onlyStibniteTable stibnite;
          }).json;
      stibniteOnlySteps =
        missing:
        map (n: {
          at = gap n;
          reporting = [ "stibnite" ];
          silent = alwaysOnHosts;
          inherit missing;
        }) (lib.range 0 7);
      linuxSelectorDarwinOnly = {
        name = "linuxSelectorDarwinOnly: stibnite, the only host reporting, with every Linux-only selector absent for 35 min, raises nothing";
        rules = onlyStibniteRules { collect = true; };
        steps = stibniteOnlySteps linuxSelectors;
        expect = [ ];
      };
      stibniteNotCollecting = {
        name = "stibniteNotCollecting: stibnite, not collecting and the only host reporting, with every selector but host memory absent for 35 min, raises nothing";
        # Explicit, so the leg holds whatever stibnite's row says.
        rules = onlyStibniteRules { collect = false; };
        steps = stibniteOnlySteps (lib.remove "system_memory_usage_bytes" selectors);
        expect = [ ];
      };

      # The darwin rules (design D9). Value sources: the rendered rule table,
      # in which stibnite collects on darwin, against the fixture's replayed
      # store answers, whose label sets and selector names are stibnite's as
      # stored (fixtures `series` and `selectors`). Each leg states its
      # condition as the steps on which the store answers the rule's
      # expression with a label set; stibnite reports host memory on each
      # step unless the leg says otherwise, so its instances are not frozen.
      darwinSeries = alert: extra: fixtures.series.${alert} // extra;
      onStibnite = step: { reporting = [ "stibnite" ]; } // step;
      # LaunchdJobFailed's arms for stibnite as a rule list renders them:
      # `excluded`, the exclusion of the arm that judges a job by its last
      # exit alone, and `relaunched`, null when the expression has no such
      # arms, else the kept-alive regex, the notified exclusion and the
      # window in minutes of the arm that judges a kept-alive job only while
      # its launch count rose within that window. A rendered expression of
      # another shape, or with no arm of its own for stibnite, fails the
      # evaluation.
      failedArms =
        rulesList:
        let
          inherit (ruleIn rulesList "LaunchdJobFailed") expr;
          unmodelled = throw "fleet-alert check: LaunchdJobFailed's expression has an unmodelled shape: ${expr}";
          joined = arm: "${arm}( or ${arm})*";
          exits = matchers: ''launchd_job_last_exit_code[{]host_name[=!]~"[^"]*", ${matchers}[}] != 0'';
          byExit = joined (exits ''launchd_label!~"[^"]*"'');
          keptAlive = joined (exits ''launchd_label=~"[^"]*"(, launchd_label!~"[^"]*")?'');
          m = builtins.match "${byExit}( or [(][(]${keptAlive}[)] and on [(]host_name, launchd_label[)] increase[(]launchd_job_runs_total[[]([0-9]+)m[]][)] > 0( unless .*)?[)])?" expr;
          onStibnite =
            matchers:
            let
              arms = lib.filter (a: lib.isList a && lib.elem "stibnite" (lib.splitString "|" (lib.head a))) (
                builtins.split ''host_name=~"([^"]*)", ${matchers}[}]'' expr
              );
            in
            if lib.length arms == 1 then lib.tail (lib.head arms) else unmodelled;
          kept = onStibnite ''launchd_label=~"([^"]*)", launchd_label!~"([^"]*)"'';
        in
        if m == null then
          unmodelled
        else
          {
            excluded = lib.head (onStibnite ''launchd_label!~"([^"]*)"'');
            relaunched =
              if builtins.elemAt m 1 == null then
                null
              else
                {
                  kept = builtins.elemAt kept 0;
                  notified = builtins.elemAt kept 1;
                  window = lib.toInt (lib.elemAt m (lib.length m - 2));
                };
          };
      # The store's answer to that expression at minute n over the probe's
      # series of some jobs, each { label; exit; launchedAt ? null; }, the
      # minute its launch count last rose: each arm selects with the
      # full-match semantics PromQL uses for `=~` and `!~`, the launch count
      # rose within the window when the launch is less than the window before
      # n, and the answer is the arms' union.
      failedAnswer =
        rulesList: n: jobs:
        let
          arms = failedArms rulesList;
          matches = re: label: builtins.match re label != null;
          launchedWithin =
            window: job: (job.launchedAt or null) != null && n >= job.launchedAt && n - job.launchedAt < window;
          judged =
            job:
            job.exit != 0
            && (
              !matches arms.excluded job.label
              || (
                arms.relaunched != null
                && matches arms.relaunched.kept job.label
                && !matches arms.relaunched.notified job.label
                && launchedWithin arms.relaunched.window job
              )
            );
        in
        map (job: darwinSeries "LaunchdJobFailed" { launchd_label = job.label; }) (
          builtins.filter judged jobs
        );
      failedOn =
        label:
        failedAnswer evaluatorRules 0 [
          {
            inherit label;
            exit = 1;
          }
        ];

      darwinSignalMissing = {
        name = "darwinSignalMissing: stibnite reporting host memory with no launchd_job_state and no nix_daemon_busy_worker_age_seconds for 30 min, the other launchd selectors present, raises RuleSignalMissing for the four rules that read them, in one post";
        steps = map (
          n:
          onStibnite {
            at = gap n;
            missing = [
              fixtures.selectors.LaunchdJobNotRunning
              "nix_daemon_busy_worker_age_seconds"
            ];
          }
        ) (lib.range 0 7);
        expect = [ "6 [FIRING] RuleSignalMissing (4) default" ];
        messages = [
          "LaunchdJobNotRunning ${fixtures.selectors.LaunchdJobNotRunning}: 0"
          "LaunchdJobFailed ${fixtures.selectors.LaunchdJobNotRunning}: 0"
          "GarbageCollectionOverrun ${fixtures.selectors.LaunchdJobNotRunning}: 0"
          "NixDaemonWorkerStuck nix_daemon_busy_worker_age_seconds: 0"
        ];
      };
      # The probe's four launchd_job_state series for one label in one state
      # (modules/lib/otel-host-probe.nix), each label set with its value.
      probeStates =
        label: state:
        map
          (s: {
            labels = darwinSeries "LaunchdJobNotRunning" {
              launchd_label = label;
              launchd_state = s;
            };
            value = if s == state then 1 else 0;
          })
          [
            "running"
            "not_running"
            "unloaded"
            "other"
          ];
      # LaunchdJobNotRunning's two arms as a rule list renders them: the
      # kept-alive regex of the running arm and the exclusion of the unloaded
      # arm, null if it has none. A rendered expression of another shape
      # fails the evaluation.
      notRunningArms =
        rulesList:
        let
          rule = lib.findFirst (
            r: r.alert == "LaunchdJobNotRunning"
          ) (throw "fleet-alert check: no LaunchdJobNotRunning rule") rulesList;
          m = builtins.match ''launchd_job_state[{]launchd_state="running", launchd_label=~"([^"]*)"[}] == 0 or launchd_job_state[{]launchd_state="unloaded"(, launchd_label!~"([^"]*)")?[}] == 1'' rule.expr;
        in
        if m == null then
          throw "fleet-alert check: LaunchdJobNotRunning's expression has an unmodelled shape: ${rule.expr}"
        else
          {
            kept = builtins.elemAt m 0;
            excluded = builtins.elemAt m 2;
          };
      # The store's answer to that expression over the probe's series: each
      # arm selects with the full-match semantics PromQL uses for `=~` and
      # `!~`, and the answer is their union, the arms' label sets differing
      # in launchd_state.
      notRunningAnswer =
        rulesList: series:
        let
          arms = notRunningArms rulesList;
          runningArm =
            s:
            s.labels.launchd_state == "running"
            && builtins.match arms.kept s.labels.launchd_label != null
            && s.value == 0;
          unloadedArm =
            s:
            s.labels.launchd_state == "unloaded"
            && (arms.excluded == null || builtins.match arms.excluded s.labels.launchd_label == null)
            && s.value == 1;
        in
        map (s: s.labels) (builtins.filter (s: runningArm s || unloadedArm s) series);
      # The answer on minutes 0 to 14 and none after: one FIRING at 10, one
      # RESOLVED 5 min after it was last seen at 14.
      notRunningFor15 = rulesList: label: state: {
        rules = rulesList;
        steps = map (
          n:
          onStibnite {
            at = minute n;
            series = lib.optionalAttrs (n <= 14) {
              LaunchdJobNotRunning = notRunningAnswer rulesList (probeStates label state);
            };
          }
        ) (lib.range 0 20);
        expect = [
          "10 [FIRING] LaunchdJobNotRunning stibnite default"
          "19 [RESOLVED] LaunchdJobNotRunning stibnite default"
        ];
      };
      keptAliveStopped = notRunningFor15 evaluatorRules "org.nixos.nix-grpc-daemon" "not_running" // {
        name = "keptAliveStopped: nix-grpc-daemon not running for 15 min fires one LaunchdJobNotRunning stibnite after 10 min and resolves once";
      };
      # 8.3's bootout: a kept-alive label unloaded has running 0 and unloaded
      # 1, which must make one instance, not one per arm.
      keptAliveUnloaded =
        rulesList:
        notRunningFor15 rulesList "org.nixos.nix-grpc-daemon" "unloaded"
        // {
          name = "keptAliveUnloaded: nix-grpc-daemon unloaded for 15 min, its running 0 and unloaded 1 both written, fires one LaunchdJobNotRunning stibnite after 10 min and resolves once";
        };
      envelopeUnloaded = notRunningFor15 evaluatorRules "org.nixos.otel-envelope" "unloaded" // {
        name = "envelopeUnloaded: otel-envelope, not kept alive, unloaded for 15 min fires one LaunchdJobNotRunning stibnite after 10 min and resolves once";
      };
      envelopeFailedNotReported = {
        name = "envelopeFailedNotReported: otel-envelope's non-zero exit for 15 min, which the rendered exclusion removes, posts no LaunchdJobFailed";
        steps = map (
          n:
          onStibnite {
            at = minute n;
            series.LaunchdJobFailed = failedOn "org.nixos.otel-envelope";
          }
        ) (lib.range 0 15);
        expect = [ ];
      };
      # darwin-agent-session-telemetry design D6: the agent-session daemon is
      # in stibnite's kept-alive list, so the rule's union expects it running.
      # No leg for rosegold or argentum: their probes select labels from the
      # host's own launchd daemons (otelHostProbeLabels over
      # config.launchd.daemons), which hold no org.nixos.otel-agent-session
      # there, so they write no series for it and the union's running arm
      # has nothing to fire on.
      agentSessionKeptAlive =
        notRunningFor15 evaluatorRules "org.nixos.otel-agent-session" "not_running"
        // {
          name = "agentSessionKeptAlive: otel-agent-session not running for 15 min fires one LaunchdJobNotRunning stibnite after 10 min and resolves once";
        };
      # design D3: its envelope posts its own notice, so stibnite's row lists
      # it in notifiedUnits and LaunchdJobFailed leaves it out.
      agentSessionEnvelopeFailedNotReported = envelopeFailedNotReported // {
        name = "agentSessionEnvelopeFailedNotReported: otel-agent-session-envelope's non-zero exit for 15 min, which the rendered exclusion removes, posts no LaunchdJobFailed";
        steps = map (
          n:
          onStibnite {
            at = minute n;
            series.LaunchdJobFailed = failedOn "org.nixos.otel-agent-session-envelope";
          }
        ) (lib.range 0 15);
      };
      harmoniaFailedReported = {
        name = "harmoniaFailedReported: harmonia-gc's non-zero exit for 15 min fires one LaunchdJobFailed stibnite after 5 min and nothing more";
        steps = map (
          n:
          onStibnite {
            at = minute n;
            series.LaunchdJobFailed = failedOn "org.nixos.harmonia-gc";
          }
        ) (lib.range 0 15);
        expect = [ "5 [FIRING] LaunchdJobFailed stibnite default" ];
      };
      # One job whose last exit is `exit` from minute 0, its launch count
      # last rising at minute 0, answered on minutes 0 to `last`.
      failedSinceLaunch = rulesList: label: exit: last: {
        rules = rulesList;
        steps = map (
          n:
          onStibnite {
            at = minute n;
            series.LaunchdJobFailed = failedAnswer rulesList n [
              {
                inherit label exit;
                launchedAt = 0;
              }
            ];
          }
        ) (lib.range 0 last);
      };
      # The nix-daemon abort of 2026-11-08: launchd relaunched the job, which
      # runs, and kept its abnormal exit as the last one.
      keptAliveRestarted =
        rulesList:
        failedSinceLaunch rulesList "org.nixos.nix-daemon" (-1) 40
        // {
          name = "keptAliveRestarted: nix-daemon relaunched at minute 0 after an abnormal exit, running since with its last exit still -1, fires one LaunchdJobFailed stibnite at 5 and resolves once at 34, 30 min after its launch and 5 min after it was last seen";
          expect = [
            "5 [FIRING] LaunchdJobFailed stibnite default"
            "34 [RESOLVED] LaunchdJobFailed stibnite default"
          ];
        };
      keptAliveCrashed = failedSinceLaunch evaluatorRules "org.nixos.otelcol-process" (-1) 10 // {
        name = "keptAliveCrashed: otelcol-process relaunched at minute 0 after a SIGKILL, its last exit -1 for 10 min, fires one LaunchdJobFailed stibnite at 5";
        expect = [ "5 [FIRING] LaunchdJobFailed stibnite default" ];
      };
      notKeptAliveHeld = failedSinceLaunch evaluatorRules "org.nixos.harmonia-gc" 1 40 // {
        name = "notKeptAliveHeld: harmonia-gc, not kept alive, launched at minute 0 and exiting 1, fires one LaunchdJobFailed stibnite at 5 and stays firing through minute 40";
        expect = [ "5 [FIRING] LaunchdJobFailed stibnite default" ];
      };
      # bound-fleet-garbage-collection D7: a harmonia-gc run still going after
      # 60 min, on darwin running in the probe's launchd state and on NixOS
      # activating, its oneshot unit's state while it runs. The fixture
      # replays the expression's answer every 5 min, so step 12 is minute 60.
      overrunSeries = {
        darwin = {
          host_name = "stibnite";
          launchd_label = "org.nixos.harmonia-gc";
          launchd_state = "running";
        };
        nixos = {
          host_name = "magnetite";
          systemd_unit_name = "harmonia-gc.service";
          systemd_unit_active_state = "activating";
        };
      };
      overrunHeld = platform: last: {
        steps = map (
          n:
          onStibnite {
            at = minute (5 * n);
            series.GarbageCollectionOverrun = [ overrunSeries.${platform} ];
          }
        ) (lib.range 0 (last / 5));
      };
      overrunDarwinHeld = overrunHeld "darwin" 70 // {
        name = "overrunDarwinHeld: harmonia-gc running on stibnite for 70 min fires one GarbageCollectionOverrun stibnite at 60";
        expect = [ "12 [FIRING] GarbageCollectionOverrun stibnite default" ];
      };
      overrunNixosHeld = overrunHeld "nixos" 70 // {
        name = "overrunNixosHeld: harmonia-gc.service activating on magnetite for 70 min fires one GarbageCollectionOverrun magnetite at 60";
        expect = [ "12 [FIRING] GarbageCollectionOverrun magnetite default" ];
      };
      overrunShort = {
        name = "overrunShort: harmonia-gc running on stibnite until minute 50 and gone at 55 fires no GarbageCollectionOverrun";
        steps = (overrunHeld "darwin" 50).steps ++ [
          (onStibnite { at = minute 55; })
        ];
        expect = [ ];
      };
      # nix-grpc-daemon relaunched once a minute from minute -3, so its
      # 15 min increase exceeds 5 on minutes 3 to 7, after which it stays up.
      restartLoop = {
        name = "restartLoop: nix-grpc-daemon's 15 min launch increase above 5 on minutes 3 to 7 fires one LaunchdJobRestartLoop stibnite at 3 and resolves once at 12";
        steps = map (
          n:
          onStibnite {
            at = minute n;
            series = lib.optionalAttrs (n >= 3 && n <= 7) {
              LaunchdJobRestartLoop = [ (darwinSeries "LaunchdJobRestartLoop" { }) ];
            };
          }
        ) (lib.range 0 14);
        expect = [
          "3 [FIRING] LaunchdJobRestartLoop stibnite default"
          "12 [RESOLVED] LaunchdJobRestartLoop stibnite default"
        ];
      };
      probeStaleLeg = {
        name = "probeStale: launchd.prom stale for 20 min while stibnite reports fires one HostProbeStale stibnite 10 min after the first stale run";
        steps = map (
          n:
          onStibnite {
            at = minute n;
            series.HostProbeStale = [ (darwinSeries "HostProbeStale" { }) ];
          }
        ) (lib.range 0 19);
        expect = [ "10 [FIRING] HostProbeStale stibnite default" ];
      };
      nvmeExpectsStibnite = {
        name = "nvmeExpectsStibnite: stibnite reporting host memory with no SMART series for 30 min while pyrite is silent raises one RuleSignalMissing for each NVMe rule";
        steps = map (
          n:
          onStibnite {
            at = gap n;
            silent = [ "pyrite" ];
            missing = smartSelectors;
          }
        ) (lib.range 0 6);
        expect = [
          "6 [FIRING] RuleSignalMissing default"
          "6 [FIRING] RuleSignalMissing default"
        ];
        messages = [
          "rule=NvmeCriticalWarning"
          "rule=NvmeWearHigh"
        ];
      };
      # The darwin counterpart of laptopSilentLeg: harmonia-gc's failure
      # fires at 5, then stibnite is silent from 10 to 45 while the store
      # still answers the label set.
      stibniteSilent = {
        name = "stibniteSilent: stibnite silent for 40 min with LaunchdJobFailed firing posts nothing after the FIRING: no silence, no resolution, no repeat";
        steps =
          map (
            n:
            onStibnite {
              at = minute n;
              series.LaunchdJobFailed = failedOn "org.nixos.harmonia-gc";
            }
          ) (lib.range 0 5)
          ++ map (n: {
            at = minute (10 + 5 * n);
            silent = [ "stibnite" ];
            series.LaunchdJobFailed = failedOn "org.nixos.harmonia-gc";
          }) (lib.range 0 7);
        expect = [ "5 [FIRING] LaunchdJobFailed stibnite default" ];
      };
      darwinLegs = [
        darwinSignalMissing
        keptAliveStopped
        (keptAliveUnloaded evaluatorRules)
        envelopeUnloaded
        envelopeFailedNotReported
        agentSessionKeptAlive
        agentSessionEnvelopeFailedNotReported
        harmoniaFailedReported
        (keptAliveRestarted evaluatorRules)
        keptAliveCrashed
        notKeptAliveHeld
        overrunDarwinHeld
        overrunNixosHeld
        overrunShort
        restartLoop
        probeStaleLeg
        nvmeExpectsStibnite
        stibniteSilent
      ];

      legs =
        map fireAndResolve [
          "HostMemoryPressure"
          "HostOOMKill"
        ]
        ++ [
          collationDriftLeg
          backupStaleLeg
          workerStuckNixos
          notServingLeg
          omnigraphBackupStaleLeg
          (fireAndResolveAt "SystemdUnitFailed")
          langfuseBlocked
          langfuseHealthy
          storeErrorLeg
          silentHostLeg
          storeThawLeg
          hostThawLeg
          signalGapLeg
          alwaysOnSilentLeg
          cinnabarSilentLeg
          filesystemLeg
          zpoolLeg
          datasetQuotaLeg
          windowLeg
          dailyListLeg
          releaseAwaitedLeg
          releaseWarningsLeg
          readyWeeklyLeg
          budgetFleetLeg
          budgetLaptopLeg
          budgetFailedLogLeg
          budgetOldLogLeg
          unreadableLogLeg
          retryLeg
          unwritableLeg
          evaluatedLeg
          queryUnprintedLeg
          burstLeg
          refusedPostLeg
          wayLostLeg
          oneUnansweredLeg
          burnRuleLeg
          loginUndeclaredLeg
          attachUndeclaredLeg
          loginSilentLeg
          loginSilentHostLeg
          devloopFailureLeg
          unknownTableLeg
          pendingAcrossFreeze
          pendingAfterWake
        ]
        ++ darwinLegs;

      joinedText = lines: if lines == [ ] then "nothing" else lib.concatStringsSep "; " lines;
      # The misses runStep and runLeg record for a leg, by kind; a runtime
      # mutant states its own with them.
      missOf = leg: rec {
        exited =
          i: code: expected:
          "${leg.name}: run ${toString i} exited ${toString code}, expected ${toString expected}";
        postedEarly = i: "${leg.name}: run ${toString i} posted before it appended its alert transitions";
        unrecorded = line: "${leg.name}: the server did not record exactly one: REQUEST ${line}";
        outsideWindow =
          step: "${leg.name}: the server recorded a query outside its window, at step ${toString step}";
        postsDiffer = "${leg.name}: the alert posts differ from the expected list, posting ";
        posts = lines: postsDiffer + joinedText lines;
        transitionsDiffer = "${leg.name}: the alert transitions differ from the expected list, recording ";
        transitions = lines: transitionsDiffer + joinedText lines;
        evaluated =
          i: content: "${leg.name}: run ${toString i} left the evaluated span ${builtins.toJSON content}";
        unlogged = i: text: "${leg.name}: run ${toString i} did not print: ${text}";
        printed = i: text: "${leg.name}: run ${toString i} printed: ${text}";
        toldDiffer = "${leg.name}: the records of what a person was told differ from the expected list, recording ";
        message = text: "${leg.name}: no posted message carries: ${text}";
      };

      # The query CheckOutgrewItsClass sends, read from the evaluator's
      # configuration: each finding where its IN list or VALUES list does
      # not name each declared check exactly once.
      listedFindingsJq = pkgs.writeText "fleet-alert-listed-findings.jq" ''
        $declared[0] as $d
        | [.rules[] | select(.alert == "CheckOutgrewItsClass") | .expr]
        | if length == 1 then .[0] else error("no single CheckOutgrewItsClass") end
        | ([capture("WHERE attr IN \\((?<l>[^)]*)\\)")]
            | if length == 1 then .[0].l else error("no single IN list") end
            | split(", ") | map(ltrimstr("'") | rtrimstr("'"))) as $in
        | ([scan("\\('([^']+)', '[a-z]+', [0-9]+, (?:true|false)\\)") | .[0]]) as $values
        | (if ($in | length) != ($d | length) then "the IN list has \($in | length) entries for \($d | length) declared checks" else empty end),
          (if ($values | length) != ($d | length) then "the VALUES list has \($values | length) tuples for \($d | length) declared checks" else empty end),
          (($d - $in)[] | "\(.) is declared and not in the IN list"),
          (($in - $d)[] | "\(.) is in the IN list and not declared"),
          (($d - $values)[] | "\(.) is declared and has no VALUES tuple"),
          (($values - $d)[] | "\(.) has a VALUES tuple and is not declared")
      '';

      # How often the server's log has this request. A query that lists every
      # check can be longer than Linux lets one argument be, so grep reads it
      # from its standard input.
      timesRequested =
        line:
        ''printf '%s\n' ${lib.escapeShellArg "REQUEST ${line}"} | grep -cxF -f - "$leg_dir/server.log"'';

      runStep =
        leg: step:
        let
          i = toString step.i;
          posts = "$leg_dir/posts-${i}.jsonl";
          exit = toString (step.exit or 0);
        in
        ''
          echo ${i} > "$leg_dir/step"
          : > "${posts}"
          before=$(wc -l < "$leg_dir/transitions.jsonl")
          told_before=$(grep -c '"state":"told"' "$leg_dir/transitions.jsonl" || true)
          ${lib.optionalString (
            step ? transitionsMode
          ) ''chmod ${step.transitionsMode} "$leg_dir/transitions.jsonl"''}
          ${lib.optionalString (
            step ? evaluatedBefore
          ) ''echo ${lib.escapeShellArg step.evaluatedBefore} > "$leg_dir/evaluated"''}
          code=0
          FLEET_ALERT_CONFIG="$leg_dir/config.json" FLEET_ALERT_NOW=${toString step.at} \
            FLEET_ALERT_POSTS="${posts}" FLEET_ALERT_POST_STATUS=${toString (step.postStatus or 0)} \
            FLEET_ALERT_TRANSITIONS="$leg_dir/transitions.jsonl" \
            ${
              lib.optionalString (step ? refuse) (
                lib.concatStringsSep " " (
                  [ "FLEET_ALERT_REFUSE=${step.refuse.code}" ]
                  ++ lib.optional (step.refuse ? after) "FLEET_ALERT_REFUSE_AFTER=${toString step.refuse.after}"
                  ++ lib.optional (
                    step.refuse ? title
                  ) "FLEET_ALERT_REFUSE_TITLE=${lib.escapeShellArg step.refuse.title}"
                )
              )
            } \
            CREDENTIALS_DIRECTORY=${fixtureCredentials} NTFY_TOKEN_FILE=${fixtureCredentials}/alerter-token \
            "$evaluator" > "$leg_dir/run-${i}.log" 2>&1 || code=$?
          # The records of what a person was told follow the posts.
          after=$(($(wc -l < "$leg_dir/transitions.jsonl") - $(grep -c '"state":"told"' "$leg_dir/transitions.jsonl" || true) + told_before))
          [ "$(jq -s --argjson n "$after" 'all(.[]; .transitionLines == $n)' "${posts}")" = true ] \
            || miss ${lib.escapeShellArg ((missOf leg).postedEarly i)}
          tail -n +$((before + 1)) "$leg_dir/transitions.jsonl" \
            | jq -r '"${i} \(.state) \(.rule) \(.host // "-")"' > "$leg_dir/records"
          grep -v '^[0-9]* told ' "$leg_dir/records" >> "$leg_dir/transitions-actual" || true
          grep '^[0-9]* told ' "$leg_dir/records" >> "$leg_dir/told-actual" || true
          if [ "$code" != ${exit} ]; then
            miss ${lib.escapeShellArg "${leg.name}: run ${i} exited "}"$code"${lib.escapeShellArg ", expected ${exit}"}
            tail -n 3 "$leg_dir/run-${i}.log" >&2
          fi
          [ "$(jq -s 'map(select(.topic == "fleet-heartbeat" and any(.headers[]; . == "Priority: min"))) | length' "${posts}")" = ${
            toString (step.heartbeats or 1)
          } ] \
            || miss "${leg.name}: run ${i} did not record exactly ${
              toString (step.heartbeats or 1)
            } heartbeat(s) at priority min"
          [ "$(jq -s --arg token ${fixtureCredentials}/alerter-token 'all(.[]; .tokenFile == $token)' "${posts}")" = true ] \
            || miss "${leg.name}: run ${i} posted without NTFY_TOKEN_FILE naming the alerter credential"
          ${lib.optionalString ((step.postStatus or 0) == 0) ''
            # A post to another topic is listed with that topic first.
            jq -r 'select(.topic != "fleet-heartbeat") | "${i} " + (if .topic == "fleet-alerts" then "" else .topic + " " end) + ([.headers[] | select(startswith("Title: ")) | ltrimstr("Title: ")] | first) + " " + ([.headers[] | select(startswith("Priority: ")) | ltrimstr("Priority: ")] | first)' "${posts}" >> "$leg_dir/actual"
            jq -r 'select(.topic != "fleet-heartbeat") | .message' "${posts}" >> "$leg_dir/messages"
          ''}
          ${lib.optionalString (step ? evaluated) ''
            span=$(jq -cS . "$leg_dir/evaluated" 2> /dev/null || echo null)
            [ "$span" = ${lib.escapeShellArg (builtins.toJSON step.evaluated)} ] \
              || miss ${lib.escapeShellArg "${leg.name}: run ${i} left the evaluated span "}"$span"
          ''}
          ${lib.optionalString (step ? refuse) ''
            touch "${posts}.refused"
            tried=$(wc -l < "${posts}.refused")
            [ "$((tried))" = ${toString step.refuse.times} ] \
              || miss ${lib.escapeShellArg "${leg.name}: run ${i} had "}"$((tried))"${lib.escapeShellArg " posts refused, expected ${toString step.refuse.times}"}
          ''}
          ${lib.concatMapStrings (text: ''
            grep -qF -- ${lib.escapeShellArg text} "$leg_dir/run-${i}.log" \
              || miss ${lib.escapeShellArg ((missOf leg).unlogged i text)}
          '') (step.logged or [ ])}
          ${lib.concatMapStrings (text: ''
            if grep -qF -- ${lib.escapeShellArg text} "$leg_dir/run-${i}.log"; then
              miss ${lib.escapeShellArg ((missOf leg).printed i text)}
            fi
          '') (step.unlogged or [ ])}
          ${lib.optionalString (step ? requests) ''
            [ "$(grep -c '^REQUEST ${i} ' "$leg_dir/server.log")" = ${toString step.requests} ] \
              || miss "${leg.name}: run ${i} did not send exactly ${toString step.requests} queries, the first of each database, which then failed"
          ''}
        '';

      runLeg =
        { evaluator, config }:
        leg:
        let
          expected = pkgs.writeText "fleet-alert-expected" (
            lib.concatMapStrings (line: line + "\n") leg.expect
          );
          expectedTold = pkgs.writeText "fleet-alert-expected-told" (
            lib.concatMapStrings (line: line + "\n") (leg.told or [ ])
          );
          expectedTransitions = pkgs.writeText "fleet-alert-expected-transitions" (
            lib.concatMapStrings (line: line + "\n") (leg.transitions or [ ])
          );
        in
        ''
          echo "--- ${leg.name}"
          evaluator=${evaluator}
          leg_dir=$(mktemp -d)
          : > "$leg_dir/actual"
          : > "$leg_dir/messages"
          : > "$leg_dir/transitions.jsonl"
          : > "$leg_dir/transitions-actual"
          : > "$leg_dir/told-actual"
          printf '%s' ${
            lib.escapeShellArg (lib.concatMapStrings (line: line + "\n") (leg.failedLog or [ ]))
          } > "$leg_dir/failed.log"
          ${lib.optionalString (leg ? failedLogMode) ''chmod ${leg.failedLogMode} "$leg_dir/failed.log"''}
          python3 ${fixtureServer} --responses ${responsesFile leg} --databases ${config.databases} \
            --step-file "$leg_dir/step" --port-file "$leg_dir/port" > "$leg_dir/server.log" 2>&1 &
          server_pid=$!
          for _ in $(seq 100); do [ -s "$leg_dir/port" ] && break; sleep 0.1; done
          if [ -s "$leg_dir/port" ]; then
            jq --arg url "http://127.0.0.1:$(cat "$leg_dir/port")" --arg state "$leg_dir/state.json" --arg beat "$leg_dir/heartbeat" \
              --arg failed "$leg_dir/failed.log" --arg transitions "$leg_dir/transitions.jsonl" --arg evaluated "$leg_dir/evaluated" \
              '.storeUrl = $url | .stateFile = $state | .heartbeatFile = $beat | .failedLog = $failed | .transitionFile = $transitions | .evaluatedFile = $evaluated' ${config.file} > "$leg_dir/config.json"
            ${lib.concatMapStrings (runStep leg) (lib.imap0 (i: step: step // { inherit i; }) leg.steps)}
          else
            miss ${lib.escapeShellArg "${leg.name}: the fixture server did not start"}
          fi
          kill "$server_pid" 2>/dev/null || true
          wait "$server_pid" 2>/dev/null || true
          server_pid=
          if grep -E '^(VIOLATION|UNEXPECTED) ' "$leg_dir/server.log" >&2; then
            miss ${lib.escapeShellArg "${leg.name}: the fixture server recorded a violation or an unexpected query"}
          fi
          ${lib.concatMapStrings (line: ''
            [ "$(${timesRequested line})" = 1 ] \
              || miss ${lib.escapeShellArg ((missOf leg).unrecorded line)}
          '') (leg.recorded or [ ])}
          ${lib.concatMapStrings (line: ''
            [ "$(${timesRequested line})" = 0 ] \
              || miss ${lib.escapeShellArg ((missOf leg).outsideWindow (builtins.head (lib.splitString " " line)))}
          '') (leg.unqueried or [ ])}
          ${lib.optionalString (leg ? listed) ''
            if jq -r --slurpfile declared ${pkgs.writeText "fleet-alert-declared-checks.json" (builtins.toJSON leg.listed)} \
                -f ${listedFindingsJq} "$leg_dir/config.json" > "$leg_dir/listed"; then
              while IFS= read -r finding; do
                miss ${lib.escapeShellArg "${leg.name}: "}"$finding"
              done < "$leg_dir/listed"
            else
              miss ${lib.escapeShellArg "${leg.name}: the evaluator's configuration holds no readable CheckOutgrewItsClass query"}
            fi
          ''}
          if ! diff -u ${expected} "$leg_dir/actual" >&2; then
            miss ${lib.escapeShellArg (missOf leg).postsDiffer}"$(joined "$leg_dir/actual")"
          fi
          ${lib.optionalString (leg ? told) ''
            if ! diff -u ${expectedTold} "$leg_dir/told-actual" >&2; then
              miss ${lib.escapeShellArg (missOf leg).toldDiffer}"$(joined "$leg_dir/told-actual")"
            fi
          ''}
          ${lib.optionalString (leg ? transitions) ''
            if ! diff -u ${expectedTransitions} "$leg_dir/transitions-actual" >&2; then
              miss ${lib.escapeShellArg (missOf leg).transitionsDiffer}"$(joined "$leg_dir/transitions-actual")"
            fi
          ''}
          ${lib.concatMapStrings (text: ''
            grep -qF -- ${lib.escapeShellArg text} "$leg_dir/messages" \
              || miss ${lib.escapeShellArg ((missOf leg).message text)}
          '') (leg.messages or [ ])}
        '';

      mutantTransition =
        name: from: to:
        pkgs.writeText "transition-${name}.jq" (mutateText name from to (builtins.readFile transitionJq));

      # HostOOMKill, whose `for` is 0, fires on the first run and stays
      # firing on the second: enough for a lost state to post again and for
      # a late append to follow the post.
      oomFiresLeg =
        let
          leg = fireAndResolve "HostOOMKill";
        in
        leg
        // {
          name = "HostOOMKill fires on its first run and posts nothing on its second";
          steps = lib.take 2 leg.steps;
          expect = lib.take 1 leg.expect;
          transitions = lib.take 1 leg.transitions;
        };

      # ADR-009 R9.2's runtime mutants; the fifth, a malformed expression, is
      # promtoolRehearsal's. Each runs one leg, and `fails`, given that leg's
      # misses by kind, states every miss its mutation causes there, with
      # the posts and transitions it makes instead.
      runtimeMutants = {
        queryPrinted = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text =
              mutateText "queryPrinted" "for the query of %s\\n' \"$status\" \"$name\""
                "for the query of %s\\n' \"$status\" \"$name: $expr\""
                old.text;
          });
          config = realConfig;
          legs = [ queryUnprintedLeg ];
          fails = m: [ (m.printed 0 "SELECT") ];
        };
        # Neither the clean-up's end nor its state is asked for.
        storeUndescribed = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text = mutateText "storeUndescribed" "  describe \"$rule\"" "  :" old.text;
          });
          config = checkConfig storeRules;
          legs = [
            (
              storeLeg
              // {
                steps = lib.take 2 storeLeg.steps;
                expect = lib.take 1 storeLeg.expect;
                messages = [ ];
              }
            )
          ];
          fails = m: [ (m.posts [ ]) ];
        };
        tellNowUnasked = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text = mutateText "tellNowUnasked" ''[ -n "$tell_now" ]'' "false" old.text;
          });
          config = checkConfig agentsRules;
          legs = [ agentsNowLeg ];
          fails = m: [
            "${m.toldDiffer}nothing"
            (m.posts [ ])
          ];
        };
        # The store is never asked for the alert's row, so the row counts as
        # missing.
        recordedUnasked = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text =
              mutateText "recordedUnasked" ''any(.instances[]; .audience == "agents"''
                ''any(.instances[]; .audience == "nobody"''
                old.text;
          });
          config = checkConfig agentsRules;
          legs = [ agentsLeg ];
          fails = m: [
            (m.unrecorded (builtins.head agentsLeg.recorded))
            (m.posts [ "2 [FIRING] Alerts for agents (1) default" ])
            "${m.toldDiffer}2 told ForAgents magnetite"
            (m.message "It has stood open for 60 min.")
          ];
        };
        unwrittenForgiven = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text = mutateText "unwrittenForgiven" ''"$refused$unwritten"'' ''"$refused"'' old.text;
          });
          config = realConfig;
          legs = [ unwritableLeg ];
          fails = m: [ (m.exited 0 0 1) ];
        };
        evaluatedUnwritten = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text = mutateText "evaluatedUnwritten" ''if [ -z "$unwritten" ] && ['' "if [" old.text;
          });
          config = realConfig;
          legs = [ unwritableLeg ];
          fails = m: [ (m.evaluated 0 (evaluatedSpan 0 0 null)) ];
        };
        # A failed query also leaves its rules without a result.
        evaluatedDespiteError = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text =
              mutateText "evaluatedDespiteError" ''&& [ "$store_errors" = '[]' ] && [ -z "$unjudged" ]'' ""
                old.text;
          });
          config = realConfig;
          legs = [ evaluatedLeg ];
          fails = m: [ (m.evaluated 2 (evaluatedSpan 0 2 null)) ];
        };
        evaluatedUncounted = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text = mutateText "evaluatedUncounted" ''&& [ -z "$unjudged" ]'' "" old.text;
          });
          config = brokenRuleConfig;
          legs = [ brokenRuleLeg ];
          fails = m: [ (m.evaluated 0 (evaluatedSpan 0 0 null)) ];
        };
        evaluatedGapBridged = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text = mutateText "evaluatedGapBridged" "<= 180 then" "<= 240 then" old.text;
          });
          config = realConfig;
          legs = [ evaluatedLeg ];
          fails = m: [
            (m.evaluated 4 (evaluatedSpan 0 8 null))
            (m.evaluated 5 (evaluatedSpan 0 9 null))
          ];
        };
        # The first run claims an earlier one, which look would show as a gap.
        evaluatedFirstRunHasBefore = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text = mutateText "evaluatedFirstRunHasBefore" "before: null}" "before: 0}" old.text;
          });
          config = realConfig;
          legs = [ evaluatedLeg ];
          fails =
            m:
            lib.imap0 (i: until: m.evaluated i (evaluatedSpan 0 until null // { before = 0; })) [
              0
              1
              1
              4
            ]
            ++ [ (m.evaluated 6 (evaluatedSpan 10 10 null // { before = 0; })) ];
        };
        # A heartbeat file that a failure renews: the run never fails.
        heartbeatForgiven = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text = mutateText "heartbeatForgiven" ''[ -s "$heartbeat_file" ] || echo'' "echo" old.text;
          });
          config = realConfig;
          legs = [ retryLeg ];
          fails = m: [
            (m.exited 1 0 1)
            (m.exited 4 0 1)
          ];
        };
        # One missed heartbeat fails the run.
        heartbeatAtOnce = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text =
              mutateText "heartbeatAtOnce" ''-ge "$heartbeat_grace"'' ''-ge "$((heartbeat_grace * 0))"''
                old.text;
          });
          config = realConfig;
          legs = [ retryLeg ];
          fails = m: [
            (m.exited 0 1 0)
            (m.exited 3 1 0)
          ];
        };
        # HTTP 429 (rate limit) handled as another refusal: the run tries every post
        # and fails.
        rateRefusalFails = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text = mutateText "rateRefusalFails" "429)" "428)" old.text;
          });
          config = checkConfig separateRules;
          legs = [
            (
              separateLeg
              // {
                steps = lib.take 1 separateLeg.steps;
                expect = lib.take 59 separateLeg.expect;
              }
            )
          ];
          fails = m: [
            "${separateLeg.name}: run 0 had 25 posts refused, expected 1"
            (m.exited 0 1 0)
          ];
        };
        # An ntfy that cannot be reached fails the run at once.
        lostWayFails = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text = mutateText "lostWayFails" "*) left=1 ;;" "*) refused=1 ;;" old.text;
          });
          config = realConfig;
          legs = [ wayLostLeg ];
          fails = m: [
            (m.exited 0 1 0)
            (m.exited 2 1 0)
            (m.exited 3 1 0)
          ];
        };
        # An ntfy that cannot be reached never fails a run.
        lostWayForgiven = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text = mutateText "lostWayForgiven" "*) left=1 ;;" "*) ;;" old.text;
          });
          config = realConfig;
          legs = [ wayLostLeg ];
          fails = m: [ (m.exited 4 0 1) ];
        };
        # A refused post named by its title, which holds labels.
        titlePrinted = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text =
              mutateText "titlePrinted"
                "[.key.ids[] | . as $id | try fromjson[0] catch $id] | unique | join(\", \")"
                ".title"
                old.text;
          });
          config = realConfig;
          legs = [
            (
              refusedPostLeg
              // {
                steps = lib.take 1 refusedPostLeg.steps;
                expect = lib.take 1 refusedPostLeg.expect;
                messages = [ ];
              }
            )
          ];
          fails = m: [
            (m.unlogged 0 "fleet-alert: the post of HostOOMKill failed (HTTP 400)")
            (m.printed 0 "[FIRING]")
          ];
        };
        # A refused post that ends the posting.
        refusedPostEnds = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text = mutateText "refusedPostEnds" "refused=1\n" "refused=1; break\n" old.text;
          });
          config = realConfig;
          legs = [
            (
              refusedPostLeg
              // {
                steps = lib.take 1 refusedPostLeg.steps;
                expect = lib.take 1 refusedPostLeg.expect;
                messages = [ ];
              }
            )
          ];
          fails = m: [ (m.posts [ ]) ];
        };
        # A refused post that is tried in full for ever.
        refusedForEver = {
          evaluator = evaluatorWith (
            mutantTransition "refusedForEver" "def refused_enough: 3;" "def refused_enough: 1000;"
          );
          config = realConfig;
          legs = [ (refusedPostLeg // { steps = lib.take 4 refusedPostLeg.steps; }) ];
          fails = m: [
            (m.exited 3 1 0)
            "${refusedPostLeg.name}: run 3 had 1 posts refused, expected 0"
            (m.posts [ "0 [FIRING] SystemdUnitRestartLoop magnetite default" ])
            (m.message "The full text of this alert could not be sent.")
          ];
        };
        # A post without an answer counted as waiting beside others that went
        # out.
        sentStillWaits = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text =
              mutateText "sentStillWaits" "[ -n \"$left\" ] && [ -z \"$sent\" ]"
                "[ -n \"$left\" ] && [ -n \"$left$sent\" ]"
                old.text;
          });
          config = realConfig;
          legs = [ (oneUnansweredLeg // { steps = lib.take 3 oneUnansweredLeg.steps; }) ];
          fails = m: [ (m.exited 2 1 0) ];
        };
        # Every instance posted alone.
        burstUngrouped = {
          evaluator = evaluatorWith (
            mutantTransition "burstUngrouped" "def group_above: 3;" "def group_above: 1000;"
          );
          config = realConfig;
          legs = [ (burstLeg // { steps = lib.take 1 burstLeg.steps; }) ];
          fails = m: [
            (m.posts (lib.take 2 burstLeg.expect ++ lib.replicate 100 "0 [FIRING] CheckOutgrewItsClass low"))
            (m.message "100 at once:")
            (m.message "checks.x86_64-linux.burst-005: median 420.0 s")
            (m.message "and 95 more, on the dashboard \"Alerts\"")
          ];
        };
        # The posts in the rules' order.
        urgentLast = {
          evaluator = evaluatorWith (
            mutantTransition "urgentLast" "  | sort_by({ high: 0, default: 1, low: 2 }[.priority]);" ";"
          );
          config = realConfig;
          legs = [ (burstLeg // { steps = lib.take 1 burstLeg.steps; }) ];
          fails = m: [
            (m.posts [
              "0 [FIRING] CheckOutgrewItsClass (100) low"
              "0 [FIRING] HostOOMKill magnetite high"
              "0 [FIRING] SystemdUnitRestartLoop magnetite default"
            ])
          ];
        };
        noStateWrite = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text =
              mutateText "noStateWrite" ''mv -f "$state_file.tmp" "$state_file"'' ''rm -f "$state_file.tmp"''
                old.text;
          });
          config = realConfig;
          legs = [ oomFiresLeg ];
          # mark_posted reads the state file that was never written.
          fails = m: [
            (m.exited 0 2 0)
            (m.exited 1 2 0)
            (m.posts [
              "0 [FIRING] HostOOMKill magnetite high"
              "1 [FIRING] HostOOMKill magnetite high"
            ])
            (m.transitions [
              "0 fired HostOOMKill magnetite"
              "1 fired HostOOMKill magnetite"
            ])
          ];
        };
        # The append moved after the posting loop: every post then precedes
        # its run's transitions.
        transitionsAfterPosts = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text =
              let
                append = ''jq -c '.events[]' "$work/result.json" >> "$(setting transitionFile)"'';
                loopEnd = ''done < <(jq -c '.posts[]' "$work/result.json")'';
              in
              mutateText "transitionsAfterPosts" loopEnd "${loopEnd}\n${append}" (
                mutateText "transitionsAfterPosts" append ":" old.text
              );
          });
          config = realConfig;
          legs = [ oomFiresLeg ];
          fails = m: [ (m.postedEarly 0) ];
        };
        # The host freeze applied to a storedEvents rule: the login on a host
        # that reports no host memory posts nothing.
        storedEventsFrozen = {
          evaluator = evaluatorWith (
            mutantTransition "storedEventsFrozen"
              "elif (rule_named($rules; $inst.alert) // {}).storedEvents == true then false\n  "
              ""
          );
          config = realConfig;
          legs = [ loginSilentHostLeg ];
          fails = m: [
            (m.posts [ ])
            (m.transitions [ ])
            (m.message "fingerprint=SHA256:fx-silent-host")
          ];
        };
        # A daily window read as a weekday never opens.
        dailyIgnored = {
          evaluator = evaluatorWith (mutantTransition "dailyIgnored" "$window.daily == true or " "");
          config = realConfig;
          legs = [ dailyListFirst ];
          fails = m: [
            (m.unrecorded (devloopQuery "ConvergenceHeldOrWaiting" 0))
            (m.posts [ ])
            (m.message "value ${heldList}")
          ];
        };
        # ChecksReadyToClassify opening every day: it is queried and posts
        # on Tuesday, and its instance, seen each day, never ends, so the
        # next Monday posts nothing.
        readyDailyWindow = {
          evaluator = realEvaluator;
          config = checkConfig (
            map (
              r:
              if r.alert == "ChecksReadyToClassify" then
                r
                // {
                  window = removeAttrs r.window [ "weekday" ] // {
                    daily = true;
                  };
                }
              else
                r
            ) evaluatorRules
          );
          legs = [ readyWeeklyLeg ];
          fails =
            m:
            map m.outsideWindow (lib.range 3 8)
            ++ [
              (m.posts [
                "0 [FIRING] ChecksReadyToClassify low"
                "3 [FIRING] ChecksReadyToClassify low"
              ])
              (m.transitions [
                "0 fired ChecksReadyToClassify -"
                "2 resolved ChecksReadyToClassify -"
                "3 fired ChecksReadyToClassify -"
                "10 resolved ChecksReadyToClassify -"
              ])
            ];
        };
        # A windowed rule queried on every run.
        windowQueried = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text = mutateText "windowQueried" ''if [ "$inside" != true ]; then'' "if false; then" old.text;
          });
          config = realConfig;
          legs = [ dailyListFirst ];
          fails = m: [ (m.outsideWindow 0) ];
        };
        forZero = {
          evaluator = realEvaluator;
          config = checkConfig (
            map (r: if r.alert == "HostMemoryPressure" then r // { for = 0; } else r) evaluatorRules
          );
          legs = [ (fireAndResolve "HostMemoryPressure") ];
          fails = m: [
            (m.posts [
              "0 [FIRING] HostMemoryPressure magnetite default"
              "11 [RESOLVED] HostMemoryPressure magnetite default"
            ])
            (m.transitions [
              "0 fired HostMemoryPressure magnetite"
              "11 resolved HostMemoryPressure magnetite"
            ])
          ];
        };
        # LangfuseSendFailing at warning would page at priority default.
        langfuseWarning = {
          evaluator = realEvaluator;
          config = checkConfig (
            map (
              r: if r.alert == "LangfuseSendFailing" then r // { severity = "warning"; } else r
            ) evaluatorRules
          );
          legs = [ langfuseBlocked ];
          fails = m: [
            (m.posts [
              "2 [FIRING] LangfuseSendFailing magnetite default"
              "5 [RESOLVED] LangfuseSendFailing magnetite default"
            ])
          ];
        };
        noStoreFreeze = {
          evaluator = evaluatorWith (
            mutantTransition "noStoreFreeze"
              "  elif store_failed($observations; database_of($inst)) then true\n"
              "  elif store_failed($observations; database_of($inst)) then false\n"
          );
          config = realConfig;
          legs = [ storeErrorLeg ];
          fails = m: [
            (m.posts [
              "0 [FIRING] HostOOMKill magnetite high"
              "4 [FIRING] StoreQueryFailing app high"
              "4 [FIRING] StoreQueryFailing devloop high"
              "4 [FIRING] StoreQueryFailing fleet high"
              "5 [RESOLVED] HostOOMKill magnetite high"
              "13 [RESOLVED] StoreQueryFailing app high"
              "13 [RESOLVED] StoreQueryFailing devloop high"
              "13 [RESOLVED] StoreQueryFailing fleet high"
            ])
          ];
        };
        noAbsenceFreeze = {
          evaluator = evaluatorWith (
            mutantTransition "noAbsenceFreeze"
              "  else (($inst.labels.host_name) as $h | any(($observations.reporting // [])[]; . == $h) | not)\n"
              "  else false\n"
          );
          config = realConfig;
          legs = [ silentHostLeg ];
          fails = m: [
            (m.posts [
              "0 [FIRING] HostOOMKill stibnite high"
              "5 [RESOLVED] HostOOMKill stibnite high"
              "11 [FIRING] HostOOMKill stibnite high"
              "16 [RESOLVED] HostOOMKill stibnite high"
            ])
          ];
        };
        noHostsUpdate = {
          evaluator = evaluatorWith (
            mutantTransition "noHostsUpdate"
              "else .hosts += (reduce ($observations.reporting // [])[] as $h ({}; .[$h] = $now)) end"
              "else . end"
          );
          config = realConfig;
          legs = [ alwaysOnSilentLeg ];
          fails = m: [
            (m.posts [
              "2 [FIRING] RuleSignalMissing cinnabar default"
              "2 [FIRING] RuleSignalMissing magnetite default"
              "10 [RESOLVED] RuleSignalMissing cinnabar default"
              "10 [RESOLVED] RuleSignalMissing magnetite default"
            ])
          ];
        };
        everyQueryToFleet = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text =
              mutateText "everyQueryToFleet" "local language=$1 database=$2 expr=$3"
                "local language=$1 database=fleet expr=$3"
                old.text;
          });
          config = twoDatabaseConfig;
          legs = [ twoDatabaseLeg ];
          fails = m: [
            (m.unrecorded "0 /v1/sql devloop ${(ruleIn evaluatorRules "PullRequestQueueWaitBurn").expr}")
          ];
        };
        # The store's answer for an unknown table taken for a fault, and taken
        # for no row of any rule.
        absentTableFails = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text =
              mutateText "absentTableFails" ''[ "$may_be_absent" = true ]'' ''[ "$may_be_absent" = never ]''
                old.text;
          });
          config = realConfig;
          legs = [ unknownTableLeg ];
          fails = m: [ (m.printed 0 (noAnswerOn "app")) ];
        };
        everyTableMayBeAbsent = {
          evaluator = realEvaluator.overrideAttrs (old: {
            text =
              mutateText "everyTableMayBeAbsent" ''[ "$may_be_absent" = true ]'' ''[ "$may_be_absent" != never ]''
                old.text;
          });
          config = realConfig;
          legs = [ unknownTableLeg ];
          fails = m: [
            (m.unlogged 0 (noAnswerOn "devloop"))
            (m.posts [ "1 [FIRING] IronstarSilent magnetite high" ])
            (m.transitions [
              "1 fired IronstarSilent magnetite"
              "1 fired IronstarStagingSilent magnetite"
            ])
          ];
        };
        allDatabasesFreeze = {
          evaluator = evaluatorWith allDatabasesFreezeTransition;
          config = realConfig;
          legs = [ devloopFailureLeg ];
          fails = m: [
            (m.posts [
              "0 [FIRING] HostOOMKill magnetite high"
              "4 [FIRING] StoreQueryFailing devloop high"
              "11 [RESOLVED] StoreQueryFailing devloop high"
            ])
          ];
        };
        alwaysOnMagnetiteOnly = {
          evaluator = realEvaluator;
          config = checkConfig (
            map (
              r: if r.alert == "RuleSignalMissing" then r // { alwaysOn = [ "magnetite" ]; } else r
            ) evaluatorRules
          );
          legs = [ cinnabarSilentLeg ];
          fails = m: [
            (m.posts [ ])
            (m.message "selector=system_memory_usage_bytes")
          ];
        };
        # 8.3's defect restored: the unloaded arm without its kept-alive
        # exclusion answers a booted-out kept-alive label twice.
        notRunningBothArms =
          let
            rulesList = map (
              r:
              if r.alert == "LaunchdJobNotRunning" then
                r
                // {
                  expr =
                    mutateText "notRunningBothArms" '', launchd_label!~"${(notRunningArms evaluatorRules).excluded}"''
                      ""
                      r.expr;
                }
              else
                r
            ) evaluatorRules;
          in
          {
            evaluator = realEvaluator;
            config = checkConfig rulesList;
            legs = [ (keptAliveUnloaded rulesList) ];
            fails = m: [
              (m.posts [
                "10 [FIRING] LaunchdJobNotRunning stibnite default"
                "10 [FIRING] LaunchdJobNotRunning stibnite default"
                "19 [RESOLVED] LaunchdJobNotRunning stibnite default"
                "19 [RESOLVED] LaunchdJobNotRunning stibnite default"
              ])
            ];
          };
        # darwin-agent-session-telemetry design D6 undone: the rule's union
        # without stibnite's agent-session daemon never sees it stopped.
        keptAliveWithoutAgentSession =
          let
            rulesList = map (
              r:
              if r.alert == "LaunchdJobNotRunning" then
                r
                // {
                  expr =
                    mutateText "keptAliveWithoutAgentSession" ''|org[.]nixos[.]otel-agent-session"'' ''"''
                      r.expr;
                }
              else
                r
            ) evaluatorRules;
          in
          {
            evaluator = realEvaluator;
            config = checkConfig rulesList;
            legs = [
              (
                notRunningFor15 rulesList "org.nixos.otel-agent-session" "not_running"
                // {
                  inherit (agentSessionKeptAlive) name;
                }
              )
            ];
            fails = m: [ (m.posts [ ]) ];
          };
        # darwin-agent-session-telemetry design D3 undone: LaunchdJobFailed
        # without the agent-session envelope in its exclusion reports the
        # envelope's own failure a second time.
        failedReportsAgentSessionEnvelope =
          let
            rulesList = map (
              r:
              if r.alert == "LaunchdJobFailed" then
                r
                // {
                  expr =
                    mutateText "failedReportsAgentSessionEnvelope" "org[.]nixos[.]otel-agent-session-envelope|" ""
                      r.expr;
                }
              else
                r
            ) evaluatorRules;
          in
          {
            evaluator = realEvaluator;
            config = checkConfig rulesList;
            legs = [
              (
                agentSessionEnvelopeFailedNotReported
                // {
                  rules = rulesList;
                  steps = map (
                    n:
                    onStibnite {
                      at = minute n;
                      series.LaunchdJobFailed = failedAnswer rulesList 0 [
                        {
                          label = "org.nixos.otel-agent-session-envelope";
                          exit = 1;
                        }
                      ];
                    }
                  ) (lib.range 0 15);
                }
              )
            ];
            fails = m: [ (m.posts [ "5 [FIRING] LaunchdJobFailed stibnite default" ]) ];
          };
        # CAM-92's defect restored: a kept-alive job's abnormal last exit
        # counted for as long as the relaunched job runs.
        failedIgnoresLaunch =
          let
            rulesList = map (
              r:
              if r.alert == "LaunchdJobFailed" then
                r
                // {
                  expr = ''launchd_job_last_exit_code{host_name=~"stibnite", launchd_label!~"${(failedArms evaluatorRules).relaunched.notified}"} != 0'';
                }
              else
                r
            ) evaluatorRules;
          in
          {
            evaluator = realEvaluator;
            config = checkConfig rulesList;
            legs = [ (keptAliveRestarted rulesList) ];
            fails = m: [ (m.posts [ "5 [FIRING] LaunchdJobFailed stibnite default" ]) ];
          };
      };

      # A mutant passes only when its leg records exactly the misses it
      # states, so one that fails its leg for another reason fails here.
      mutantCheck =
        name: mutant:
        let
          leg = lib.head mutant.legs;
          stated = pkgs.writeText "fleet-alert-mutant-${name}-misses" (
            lib.concatLines (lib.sort builtins.lessThan (lib.unique (mutant.fails (missOf leg))))
          );
        in
        assert lib.assertMsg (
          builtins.length mutant.legs == 1 && mutant.fails (missOf leg) != [ ]
        ) "fleet-alert check: the runtime mutant ${name} must run one leg and state its misses";
        fixtureCheck "mutant-${name}" (runsOf mutant.legs)
          "R9.2: the runtime mutant ${name} fails its leg as stated"
          ''
            echo "=== mutant ${name}"
            ${runLeg {
              evaluator = lib.getExe mutant.evaluator;
              inherit (mutant) config;
            } leg}
            LC_ALL=C sort -u "$misses" > "$TMPDIR/recorded"
            if cmp -s ${stated} "$TMPDIR/recorded"; then
              echo "mutant ${name} rejected as stated: $(head -n 1 "$TMPDIR/recorded")"
            else
              echo "FAIL: mutant ${name} did not fail its leg as stated (- stated, + recorded):" >&2
              diff -u ${stated} "$TMPDIR/recorded" >&2 || true
              exit 1
            fi
          '';

      controlQuery = "SELECT 1 AS value";
      controlResponses = pkgs.writeText "fleet-alert-control-responses.json" (
        builtins.toJSON {
          "0" = {
            up = vector t0 [ ];
            "${controlQuery}" = sqlAnswer [ ];
          };
        }
      );
      controlDatabases = pkgs.writeText "fleet-alert-control-databases.json" (
        builtins.toJSON {
          up = "fleet";
          "${controlQuery}" = "devloop";
        }
      );

      # The fixture server's own clauses, each with its negative control.
      serverControls = ''
        echo "--- the fixture server refuses other paths, databases and accounts, replays SQL as GreptimeDB does, and detects two open requests"
        control=$(mktemp -d)
        echo 0 > "$control/step"
        python3 ${fixtureServer} --responses ${controlResponses} --databases ${controlDatabases} \
          --step-file "$control/step" --port-file "$control/port" > "$control/server.log" 2>&1 &
        server_pid=$!
        for _ in $(seq 100); do [ -s "$control/port" ] && break; sleep 0.1; done
        [ -s "$control/port" ] || { cat "$control/server.log" >&2; echo "FAIL: the control fixture server did not start" >&2; exit 1; }
        port=$(cat "$control/port")
        query_url="http://127.0.0.1:$port/v1/prometheus/api/v1/query"
        sql_url="http://127.0.0.1:$port/v1/sql"
        sql_arg=${lib.escapeShellArg "sql=${controlQuery}"}
        ask() {
          printf 'user = "%s"\n' "$1" | curl --config - --silent --output /dev/null --write-out '%{http_code}' "''${@:2}" || true
        }
        expect_code() {
          [ "$2" = "$3" ] || { echo "FAIL: fixture server: $1 answered $2, expected $3" >&2; exit 1; }
        }
        good=regulator:${fixturePassword}
        expect_code "the PromQL path" "$(ask "$good" -H 'x-greptime-db-name: fleet' --get --data-urlencode 'query=up' "$query_url")" 200
        expect_code "the SQL path" "$(ask "$good" --url-query 'db=devloop' --data-urlencode "$sql_arg" "$sql_url")" 200
        expect_code "another path" "$(ask "$good" -H 'x-greptime-db-name: fleet' --get --data-urlencode 'query=up' "http://127.0.0.1:$port/v1/promql")" 404
        expect_code "a PromQL query without the database header" "$(ask "$good" --get --data-urlencode 'query=up' "$query_url")" 400
        expect_code "a PromQL query to another database" "$(ask "$good" -H 'x-greptime-db-name: devloop' --get --data-urlencode 'query=up' "$query_url")" 400
        expect_code "an SQL query without db" "$(ask "$good" --data-urlencode "$sql_arg" "$sql_url")" 400
        expect_code "an SQL query to another database" "$(ask "$good" --url-query 'db=fleet' --data-urlencode "$sql_arg" "$sql_url")" 400
        expect_code "another account on the PromQL path" "$(ask perses:${fixturePassword} -H 'x-greptime-db-name: fleet' --get --data-urlencode 'query=up' "$query_url")" 401
        expect_code "another account on the SQL path" "$(ask perses:${fixturePassword} --url-query 'db=devloop' --data-urlencode "$sql_arg" "$sql_url")" 401
        expect_code "a wrong password" "$(ask regulator:wrong -H 'x-greptime-db-name: fleet' --get --data-urlencode 'query=up' "$query_url")" 401
        printf 'user = "%s"\n' "$good" | curl --config - --silent --url-query 'db=devloop' --data-urlencode "$sql_arg" "$sql_url" > "$control/sql.json"
        jq -e '(.output | length) == 1 and (.output[0].records.schema.column_schemas | map(.name)) == ["value"] and .output[0].records.rows == []' "$control/sql.json" > /dev/null \
          || { cat "$control/sql.json" >&2; echo "FAIL: fixture server: the SQL answer is not GreptimeDB's output[0].records shape" >&2; exit 1; }
        python3 -c 'import socket, sys, time; s = socket.create_connection(("127.0.0.1", int(sys.argv[1]))); time.sleep(10)' "$port" &
        holder=$!
        sleep 1
        ask "$good" -H 'x-greptime-db-name: fleet' --get --data-urlencode 'query=up' "$query_url" > /dev/null
        for _ in $(seq 50); do kill -0 "$server_pid" 2>/dev/null || break; sleep 0.1; done
        if kill -0 "$server_pid" 2>/dev/null; then
          kill "$server_pid" "$holder" 2>/dev/null || true
          echo "FAIL: the fixture server kept serving with two requests open" >&2
          exit 1
        fi
        server_status=0
        wait "$server_pid" || server_status=$?
        server_pid=
        kill "$holder" 2>/dev/null || true
        if [ "$server_status" = 0 ] || ! grep -q '^VIOLATION two requests open at once' "$control/server.log"; then
          cat "$control/server.log" >&2
          echo "FAIL: the fixture server did not record two open requests" >&2
          exit 1
        fi
        echo "ok: fixture server refusals, the SQL answer shape and the concurrency guard"
      '';

      # Each leg, each mutant and the server's controls is its own
      # derivation, so they build in parallel and cache apart: a leg's runs
      # are sequential, and each run spawns some hundred jq and curl
      # processes, about a second, so one derivation holding all of them
      # took over 12 min. `runs`, in passthru, is the number of evaluator
      # runs the derivation performs, which the work budget below bounds.
      fixtureCheck =
        id: runs: description: body:
        pkgs.runCommand "fleet-alert-fixtures-${id}"
          {
            passthru = { inherit runs; };
            nativeBuildInputs = [
              pkgs.coreutils
              pkgs.curl
              pkgs.diffutils
              pkgs.gnugrep
              pkgs.jq
              pkgs.python3
            ];
            meta.description = description;
          }
          ''
            set -euo pipefail
            server_pid=
            trap '[ -z "$server_pid" ] || kill "$server_pid" 2>/dev/null || true' EXIT
            misses="$TMPDIR/misses"
            : > "$misses"
            miss() {
              printf 'MISS %s\n' "$*" >&2
              printf '%s\n' "$*" >> "$misses"
            }
            # A file's lines joined as missOf's joinedText joins them.
            joined() {
              jq -Rrs 'rtrimstr("\n") | if . == "" then "nothing" else split("\n") | join("; ") end' "$1"
            }
            ${body}
            touch "$out"
          '';
      # A leg's derivation name is its name's alphanumeric words.
      legId =
        leg:
        builtins.substring 0 100 (
          lib.concatStringsSep "-" (
            lib.filter (w: builtins.isString w && w != "") (builtins.split "[^A-Za-z0-9]+" leg.name)
          )
        );
      runsOf = lib.foldl' (n: leg: n + lib.length leg.steps) 0;
      legCheck =
        config: leg:
        lib.nameValuePair (legId leg) (
          fixtureCheck (legId leg) (runsOf [ leg ]) "R9.2: ${leg.name}" ''
            ${runLeg {
              evaluator = lib.getExe realEvaluator;
              inherit config;
            } leg}
            if [ -s "$misses" ]; then
              echo "FAIL: the evaluator failed this leg:" >&2
              cat "$misses" >&2
              exit 1
            fi
            echo "ok: the leg passed"
          ''
        );
      legChecks =
        map (legCheck realConfig) legs
        ++ [
          (legCheck twoDatabaseConfig twoDatabaseLeg)
          (legCheck (checkConfig wholeTable) sizeWindowLeg)
          (legCheck (checkConfig separateRules) separateLeg)
          (legCheck (checkConfig agentsRules) agentsLeg)
          (legCheck (checkConfig agentsRules) agentsNowLeg)
          (legCheck (checkConfig storeRules) storeLeg)
          (legCheck (checkConfig storeRules) storeSilentLeg)
          (legCheck brokenRuleConfig brokenRuleLeg)
        ]
        ++ map (legCheck pyriteConfig) [
          laptopSilentLeg
          nvmeExpectsPyriteLeg
          nvmeLeg
        ]
        ++ [
          (legCheck notCollectingConfig notCollectingLeg)
          (legCheck (checkConfig linuxSelectorDarwinOnly.rules) linuxSelectorDarwinOnly)
          (legCheck (checkConfig stibniteNotCollecting.rules) stibniteNotCollecting)
          (legCheck (checkConfig omnigraphSignalMissingLeg.rules) omnigraphSignalMissingLeg)
          (legCheck (checkConfig omnigraphNotExpectedLeg.rules) omnigraphNotExpectedLeg)
        ];
      # The work budget, in evaluator runs, checked at evaluation: no
      # derivation may run more than maxFixtureRuns, nor all of them more
      # than fixtureRunBudget. Measured on magnetite (16 vCPU) on
      # 2026-11-08, building these derivations 8 at a time, a run took
      # 1.35 s in the longest leg (70 runs, 95 s) and 1.44 s on average
      # (808 runs, 1164 s of work); with nixbot building beside them it
      # took up to 2.5 s. A leg's runs are sequential, so 75 runs keep a
      # derivation near 100 s; 1000 runs in all is about 24 min of work,
      # about 1.5 min on 16 cores, so the longest leg stays the bound.
      # The budget guards this check's cost; a window's boundary step, or a
      # window's five evaluations, or a weekly window's seven days, or a new
      # rule's first post and the run after it, is worth its runs, so runs
      # are added for them rather than freed elsewhere, as they are for the
      # heartbeat's grace and its two mutants.
      maxFixtureRuns = 75;
      fixtureRunBudget = 1168;
      fixtureParts =
        let
          byLeg = lib.listToAttrs legChecks;
          parts = {
            controls = fixtureCheck "controls" 0 "R9.2: the fixture server's own clauses" serverControls;
          }
          // byLeg
          // lib.mapAttrs' (
            name: mutant: lib.nameValuePair "mutant-${name}" (mutantCheck name mutant)
          ) runtimeMutants;
          over = lib.filterAttrs (_: part: part.runs > maxFixtureRuns) parts;
          total = lib.foldl' (n: part: n + part.runs) 0 (lib.attrValues parts);
        in
        assert lib.assertMsg (
          lib.length (lib.attrNames byLeg) == lib.length legChecks
        ) "fleet-alert check: two fixture legs share a derivation name";
        assert lib.assertMsg (over == { }) (
          "fleet-alert check: fixture derivations over the work budget of ${toString maxFixtureRuns} evaluator runs each: "
          + lib.concatStringsSep ", " (
            lib.mapAttrsToList (name: part: "${name} (${toString part.runs})") over
          )
        );
        assert lib.assertMsg (total <= fixtureRunBudget)
          "fleet-alert check: the fixture derivations run the evaluator ${toString total} times, over the budget of ${toString fixtureRunBudget}";
        parts;
      fixtureRehearsal =
        pkgs.runCommand "fleet-alert-fixtures"
          {
            passthru = fixtureParts;
            meta.description = "R9.2: the evaluator against a replaying fixture server; every leg passes and every runtime mutant fails a leg";
          }
          ''
            ${lib.concatMapStrings (part: ''
              test -e ${part}
            '') (lib.attrValues fixtureParts)}
            touch "$out"
          '';

      # --- property test ------------------------------------------------------

      jqLibOf =
        name: transition:
        pkgs.linkFarm "fleet-alert-jq-${name}" [
          {
            name = "transition.jq";
            path = transition;
          }
        ];
      noRepostTransition =
        mutantTransition "noRepost" ''>= repost_every then "repost"''
          ''>= repost_every and false then "repost"'';
      # A whole number is then posted as the store writes it.
      decimalKeptTransition = mutantTransition "decimalKept" "| tostring | whole)" "| tostring)";
      # An info rule's text for its end is then never posted.
      infoEndsSilentTransition =
        mutantTransition "infoEndsSilent" ''$inst.severity == "info" and $inst.resolvedSummary == null''
          ''$inst.severity == "info"'';
      # Review F7's negative control: any failed database freezes every
      # instance, as before per-database freezing.
      allDatabasesFreezeTransition =
        mutantTransition "allDatabasesFreeze"
          "  elif store_failed($observations; database_of($inst)) then true\n"
          "  elif (store_errors($observations) | length) > 0 then true\n";

      # Each with the first case of test_episodes that must refuse it.
      episodeMutants = {
        agentsToldAtOnce = {
          from = "$inst.audience != \"agents\" or $inst.tellNow";
          to = "true or $inst.tellNow";
          fails = "young";
        };
        untoldEndPosted = {
          from = " or $inst.firingPostedAt == null then null";
          to = " then null";
          fails = "young";
        };
        personNeverTold = {
          from = ">= $inst.tellPersonAfter or";
          to = "< 0 or";
          fails = "two hours";
        };
        endPostedAtOnce = {
          from = "$now - $inst.resolvedAt >= episode_gap) then";
          to = "true) then";
          fails = "two hours";
        };
        tellNowIgnored = {
          from = "$inst.tellNow == true\n";
          to = "false\n";
          fails = "second query";
        };
        toldInTheSameSecond = {
          from = "\"told\"; $t + 1";
          to = "\"told\"; $t";
          fails = "two hours";
        };
        returnStartsAnew = {
          from = "$now; $state.ended[$id])";
          to = "$now; null)";
          fails = "return in time";
        };
        returnNeverTooLate = {
          from = "select(.value.at >= $now - episode_gap)";
          to = "select(true)";
          fails = "return too late";
        };
        oftenIgnored = {
          from = " or $inst.often != null";
          to = "";
          fails = "seven times";
        };
        oftenTooSoon = {
          from = "def often_above: 6;";
          to = "def often_above: 5;";
          fails = "six times";
        };
        outageUnnamed = {
          from = "then (if . != null and .to == null then . else {from: $now, to: null} end)";
          to = "then .";
          fails = "store out";
        };
        outageEndless = {
          from = "elif . != null and .to == null then .to = $now";
          to = "elif false then .";
          fails = "store out and back";
        };
        endsWhereItBegins = {
          from = "| IN(\"pending\", \"firing\")";
          to = "| IN(\"none\")";
          fails = "disk filling";
        };
        beginsWhereItEnds = {
          from = "| IN(\"pending\", \"firing\")";
          to = "| true";
          fails = "disk never above";
        };
        toldAgainNextDay = {
          from = "$inst.once != true and ";
          to = "";
          fails = "disk filling";
        };
        failureWaits = {
          from = "or ($cond.fireNow != null and";
          to = "or (false and";
          fails = "disk clean-up failed";
        };
        oldFailureFires = {
          from = "$cond.fireNow >= .activeSince - fire_now_slack";
          to = "true";
          fails = "disk clean-up failed long ago";
        };
        storeNotAsked = {
          from = "$inst.recorded != true and";
          to = "false and";
          fails = "not in the store";
        };
      };

      propertyRehearsal =
        pkgs.runCommand "fleet-alert-property"
          {
            nativeBuildInputs = [
              (pkgs.python3.withPackages (p: [ p.hypothesis ]))
              pkgs.jq
              pkgs.gnugrep
            ];
            meta.description = "D11, review F7: transition.jq equals the reference model on derandomized Hypothesis timelines, a devloop failure leaves fleet's posts alone, and the no-re-post mutant is caught";
          }
          ''
            set -euo pipefail
            export HOME="$TMPDIR"
            cd "$TMPDIR"
            export TZDIR=${pkgs.tzdata}/share/zoneinfo TZ=America/New_York
            FLEET_ALERT_JQ_LIB=${jqLibOf "real" transitionJq} python3 ${./fleet-alert}/test_transition.py
            if FLEET_ALERT_JQ_LIB=${jqLibOf "noRepost" noRepostTransition} python3 ${./fleet-alert}/test_transition.py > no-repost.log 2>&1; then
              cat no-repost.log
              echo "FAIL: the property test accepted the no-re-post mutant" >&2
              exit 1
            fi
            cat no-repost.log
            # Hypothesis 6.159.0 renamed the banner "Falsifying example" to "Failing test case".
            grep -Eq 'Falsifying example|Failing test case' no-repost.log
            echo "mutant noRepost rejected"
            if FLEET_ALERT_JQ_LIB=${jqLibOf "infoEndsSilent" infoEndsSilentTransition} python3 ${./fleet-alert}/test_transition.py > info-ends-silent.log 2>&1; then
              echo "FAIL: the property test accepted an info rule whose end is never told" >&2
              exit 1
            fi
            grep -Eq 'Falsifying example|Failing test case' info-ends-silent.log
            echo "mutant infoEndsSilent rejected"
            if FLEET_ALERT_JQ_LIB=${jqLibOf "decimalKept" decimalKeptTransition} python3 ${./fleet-alert}/test_transition.py > decimal-kept.log 2>&1; then
              echo "FAIL: the property test accepted a whole number posted with its decimal" >&2
              exit 1
            fi
            grep -q "value 1.0" decimal-kept.log
            echo "mutant decimalKept rejected"
            ${lib.concatMapAttrsStringSep "\n" (name: change: ''
              if FLEET_ALERT_JQ_LIB=${
                jqLibOf name (mutantTransition name change.from change.to)
              } python3 ${./fleet-alert}/test_transition.py episodes > episode.log 2>&1; then
                echo "FAIL: the episode cases accepted the mutant ${name}" >&2
                exit 1
              fi
              grep -qF ${lib.escapeShellArg "AssertionError: ${change.fails}: "} episode.log || { cat episode.log >&2; exit 1; }
              echo "mutant ${name} rejected: ${change.fails}"
            '') episodeMutants}
            touch "$out"
          '';
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        fleet-alert = {
          class = "large";
          reason = "the evaluator's only end-to-end test: some 80 derivations, one per leg and runtime mutant, each a sequence of evaluator runs of about 2.3 s against the fixture server, about 2,400 builder-seconds in all, which the gate's concurrency does not bring under 300 s; legs that repeat a mechanism another leg already tests are not yet removed";
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        fleet-alert =
          pkgs.runCommand "fleet-alert"
            {
              passthru = {
                inherit
                  rules
                  promtoolRehearsal
                  r2PromtoolRehearsal
                  fixtureRehearsal
                  propertyRehearsal
                  deadmanRehearsal
                  deadmanPingRehearsal
                  boundedRehearsal
                  pingTransport
                  deadmanClause
                  sizeRuleClause
                  readyRuleClause
                  withdrawnClause
                  staleRenderClause
                  ietsSettlementClause
                  declaredLoginsClause
                  convergenceRenderClause
                  dailyListRenderClause
                  releaseRulesClause
                  mainRulesClause
                  signalsClause
                  audienceClause
                  storeTextClause
                  storeDiskClause
                  factsClause
                  ;
              };
            }
            ''
              # R9.2: rules parse; the evaluator against fixtures; the model.
              test -e ${promtoolRehearsal}
              test -e ${r2PromtoolRehearsal}
              test -e ${fixtureRehearsal}
              test -e ${propertyRehearsal}
              test -e ${deadmanRehearsal}
              test -e ${deadmanPingRehearsal}
              test -e ${boundedRehearsal}
              test -e ${pingTransport}
              test -e ${deadmanClause}
              test -e ${sizeRuleClause}
              test -e ${readyRuleClause}
              test -e ${withdrawnClause}
              test -e ${staleRenderClause}
              test -e ${ietsSettlementClause}
              test -e ${declaredLoginsClause}
              test -e ${convergenceRenderClause}
              test -e ${dailyListRenderClause}
              test -e ${releaseRulesClause}
              test -e ${mainRulesClause}
              test -e ${signalsClause}
              test -e ${audienceClause}
              test -e ${storeTextClause}
              test -e ${storeDiskClause}
              test -e ${factsClause}
              touch "$out"
            '';
      };
    };
}
