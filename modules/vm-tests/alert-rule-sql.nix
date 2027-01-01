# vmTests.x86_64-linux.alert-rule-sql: the SQL of fleet-alert rules over
# fixture rows, answered by the packaged GreptimeDB with the store module's query
# limits, read as the evaluator's read-only `regulator` account. It needs
# only the store and the tables the rules read, not devloop-ingest's
# collection path.
#
# As deployed, ConvergenceHeldOrWaiting, ConvergenceWaitingForKey and
# ConvergenceBehind judge exactly the enrolled hosts that are not
# observe-only. Rendered over fixture hosts of which none is enrolled, each
# returns no row where it returns some with them enrolled.
#
# ConvergenceHeldOrWaiting: over fixture hosts it lists the held and waiting
# ones, each waiting one with what it waits for; each mutant changes the
# answer. ConvergenceWaitingForKey returns
# exactly the host whose wait for its machine key no convergence ended.
#
# HandDeployUnfinished: a hand deploy's hold over 3 h old that is neither
# released nor expired returns one row, on any host, with the command that
# releases it and whether a steering key can. A younger, released, expired or
# another session's hold returns none. A hold whose id, host or person is not
# in the form our programs write returns its row too, without a command and
# without that text. Each mutant changes the answer.
#
# ReleaseAwaited: one row with the newest reading's unreleased merges, and no
# row when that reading counts none, holds no count, as before the first
# release, or is over a day old. DeployHeadUnverified returns the newest head
# of `deploy` while it is no release. Each mutant changes an answer.
#
# ConvergenceBehind: a host whose target release has no stored build fires and
# says so, unless its own converged line names that release or a later one for
# the system it runs, it waits for that release, or a hold stands under a
# newer released one. The hold of an activation by hand counts like a converged
# line, also with a commit of main that is no release but was pushed after the
# target; one with an older commit still fires, however late it was written.
#
# CheckOutgrewItsClass: over fixture checks it returns exactly the checks
# with a median over their limit or with a run over an hour, each with the
# conditions it met, and not an unmeasured check for its three runs alone;
# each mutant changes the answer. Its EXPLAIN ANALYZE over the flushed rows
# prints the scan's output bytes.
#
# CheckHoldsUpTheRound: it returns one row with the checks whose median went
# over 5 or 15 minutes yesterday and those that ran 45 minutes and more, and not
# those that were over before.
#
# ChecksReadyToClassify: over the same checks it returns one row listing
# the unmeasured checks with three runs, no row when none has, and over
# more ready checks than its cap the capped list and how many more; each
# mutant changes the answer. That it is queried on Mondays only is
# checks.x86_64-linux.fleet-alert's.
#
# The rules that read nixbot's builds, rendered for a build repository of its
# own (flake.lib.fleetConvergence.built): the builds it made and those the
# followed repository made count together, each under its own check names, and
# neither repository's checks are taken for the other's. With the servers
# following another address too, the former repository's builds count only
# while `builtBefore` names it.
#
# SshLoginWithUndeclaredKey: over a set of its own it returns exactly the
# logins by an undeclared key, a declared key on another account, host or
# key type, another method or null fields, received in the last 12 h
# whatever their `ts`; not a declared login, Gitea's public-key login or an
# older row, nor with a start time a login before it. SshLoginRecordSilent
# returns exactly the collecting NixOS hosts with host memory and no login
# row in 24 h. TernAttachWithUndeclaredKey returns exactly the attaches
# whose key its own set does not hold for that host and account, and the
# sshd rules none of them. MergeQueueDeaf returns one row when builds of the
# queue's repositories finished at least 10 min apart since the last accepted delivery,
# and none for one build or without a recent reading. Each mutant changes the answer by exactly what
# its condition decides.
#
# SecretValueEndsSoon and SecretValueEnded, in PromQL over constants and no
# table: over planted dates the store returns the secrets that end within 14
# days, with their labels, and those whose date has come, and with no date
# registered it answers both with no series.
#
# alert_event keeps the `fired` row of an alert beside the `told` row of the
# same run, because `told` has a later second. The key is rule, instance and
# ts, so with the same second the second row would overwrite the first.
# The evaluator's query finds each beginning, also of an alert without labels,
# whose instance the store holds as null.
#
# LaunchdJobFailed, in PromQL: a job that an activation restarted raises no
# alert, and the store answers the rule also before any Mac has sent the
# time of an activation; without the rule's fallback it refuses the query.
#
# IronstarSilent, IronstarStagingSilent and IronstarFailing: while ironstar's
# table does not exist the store answers them with the words that the evaluator
# takes for no row. Then the silence of each copy returns a row after its own
# time and until the last report leaves the window, and none before a first
# report or for another app. Errors return one from 5 of them and 2 % on,
# counted over a start under a new id and under the same one, without refusals,
# health checks or what was counted before. Each mutant changes an answer.
#
# CommitTitlesUnidiomatic returns a day on which more than a fifth of at least
# 50 landed titles score below 1.8, each commit by its last stored row, while the
# last row of the day arrived in the last 48 h. CommitTitleRecordSilent returns a
# row once a push to main over 2 days old is later than the last stored title,
# and none for an empty table. Each mutant changes
# an answer.
#
# Every SQL rule of the table executes without an error, with the fixtures'
# names and thresholds. New SQL rules are included automatically.
#
# GROUP BY with ORDER BY on login_event's leading primary key column, over
# 4,000 rows of one host, returns one row per host with the full count when the
# query runs in four partitions. GreptimeDB 1.2.1 returned partial groups there.
{ self, lib, ... }:
let
  inherit (self.lib) devloopCollection otelCollectorSchema;
  # The rules as they read one repository, the one the fixture rows name, so a
  # change of flake.lib.fleetConvergence's repositories changes no case.
  plan = self.lib.nixbotBuilds.onlyIn "cameronraysmith/vanixiets" self.lib.fleetConvergence;
  # Fixture convergence: the hosts each case reads, all enrolled but the
  # observer (observe-only) and fx-other.
  hosts = [
    "fx-held"
    "fx-released"
    "fx-expired"
    "fx-held-under"
    "fx-held-twice"
    "fx-waiting"
    "fx-pushed"
    "fx-pushed-hold"
    "fx-unactivated"
    "fx-converged"
    "fx-old-wait"
    "fx-key"
    "fx-key-converged"
    "fx-observer"
    "fx-other"
  ];
  fixture = plan // {
    inherit hosts;
    enrolled = lib.remove "fx-other" hosts;
    observeOnly = [ "fx-observer" ];
    laptops = [ ];
  };
  # nixbot building another repository, whose flake prefixes the check names.
  switched =
    convergence:
    convergence
    // {
      built = {
        slug = "example/builder";
        attrPrefix = "member-";
      };
    };
  # The servers follow a new address too, which the plan does not remember
  # (`forgotten`) or does (`moved`).
  forgotten = convergence: switched convergence // { sourceSlug = "example/followed"; };
  moved = convergence: forgotten convergence // { builtBefore = [ convergence.built ]; };
  # ConvergenceBehind's hosts, each a 4 h holding time.
  behindFixture = fixture // {
    hosts = behindFixture.enrolled;
    enrolled = [
      "fb-old"
      "fb-converged"
      "fb-later"
      "fb-left"
      "fb-earlier"
      "fb-stranded"
      "fb-waiting"
      "fb-held-under"
      "fb-pushed"
      "fb-hand"
      "fb-hand-landed"
      "fb-hand-before"
      "fb-hand-older"
      "fb-hand-left"
      "fb-hand-other"
    ];
    observeOnly = [ ];
  };
  convergenceRuleOf =
    alert: convergence:
    ruleIn alert
      (self.lib.fleetAlertRules {
        inherit lib convergence;
        machineSystems = self.lib.machineSystems // lib.genAttrs convergence.hosts (_: "x86_64-linux");
      }).rules;
  dailyListOf = convergenceRuleOf "ConvergenceHeldOrWaiting";
  keyRuleOf = convergenceRuleOf "ConvergenceWaitingForKey";
  handRule = convergenceRuleOf "HandDeployUnfinished" (
    nobody plan
    // {
      hosts = map (n: "fh-${n}") [
        "dead"
        "switched"
        "young"
        "ended"
        "expired"
        "session"
        "unnamed"
        "odd"
      ];
    }
  );
  awaitedRule = convergenceRuleOf "ReleaseAwaited" plan;
  headRule = convergenceRuleOf "DeployHeadUnverified" plan;
  deployed = dailyListOf plan;
  nobody = convergence: convergence // { enrolled = [ ]; };
  # Throwaway credentials of this test's store only.
  passwords = {
    admin = "alert-rule-sql-admin";
    regulator = "alert-rule-sql-regulator";
  };
  # One fixture check per clause of CheckOutgrewItsClass; the comment on
  # each is its rows.
  sizeChecks =
    lib.mapAttrs (_: class: { inherit class; }) {
      # three runs of 420 s: over its limit
      "checks.x86_64-linux.fx-grown" = "medium";
      # three runs of 300 s: at its limit
      "checks.x86_64-linux.fx-at-limit" = "medium";
      # two runs of 420 s
      "checks.x86_64-linux.fx-two" = "medium";
      # nine runs of 10 s and one of 3,700 s
      "checks.x86_64-linux.fx-hour" = "small";
      # two builds of 100 s and one download of 4 s
      "checks.x86_64-linux.fx-two-built" = "small";
      # three builds of 100 s beside four downloads of 4 s
      "checks.x86_64-linux.fx-masked" = "small";
      # three runs of 100 s that do not say whether they were builds
      "checks.x86_64-linux.fx-unrecorded" = "small";
      # three runs of 30 s beside three cached rows of 400 s
      "checks.x86_64-linux.fx-cached" = "small";
      # three runs of 30 s beside three failed rows of 400 s
      "checks.x86_64-linux.fx-failed" = "small";
      # three runs of 30 s beside another project's three of 400 s
      "checks.x86_64-linux.fx-project" = "small";
      # three runs of 420 s that finished 32 days ago
      "checks.x86_64-linux.fx-old" = "medium";
      # two runs of 420 s, and two in the repository that builds after a switch
      "checks.x86_64-linux.fx-moved" = "medium";
      # three runs of 420 s that finished today
      "checks.x86_64-linux.fx-today" = "medium";
    }
    //
      lib.mapAttrs
        (_: class: {
          inherit class;
          measured = false;
        })
        {
          # three runs of 30 s
          "checks.aarch64-darwin.fx-unmeasured" = "medium";
          # two builds of 30 s and two downloads of 4 s
          "checks.aarch64-darwin.fx-downloads" = "medium";
          # three builds of 0.4 s
          "checks.x86_64-linux.fx-quick" = "medium";
          # three runs of 3,700 s
          "checks.x86_64-linux.fx-both" = "medium";
        };
  checkSizesOf = lib.mapAttrs (_: e: { measured = true; } // e);
  rulesOver =
    checks:
    (self.lib.fleetAlertRules {
      inherit lib;
      checkSizes = checkSizesOf checks;
      convergence = plan;
    }).rules;
  ruleIn =
    alert: rules: lib.findFirst (r: r.alert == alert) (throw "alert-rule-sql: no ${alert} rule") rules;
  sizeRule = ruleIn "CheckOutgrewItsClass" (rulesOver sizeChecks);
  sizeRuleIn =
    convergence:
    ruleIn "CheckOutgrewItsClass"
      (self.lib.fleetAlertRules {
        inherit lib;
        checkSizes = checkSizesOf sizeChecks;
        inherit convergence;
      }).rules;
  roundRule =
    ruleIn "CheckHoldsUpTheRound"
      (self.lib.fleetAlertRules {
        inherit lib;
        checkSizes = checkSizesOf sizeChecks;
        convergence = switched plan;
      }).rules;
  readyRule = ruleIn "ChecksReadyToClassify" (rulesOver sizeChecks);
  # The same checks with only fx-downloads, which has two builds, unmeasured.
  noneReadyRule = ruleIn "ChecksReadyToClassify" (
    rulesOver (
      sizeChecks
      // {
        "checks.aarch64-darwin.fx-unmeasured".class = "medium";
        "checks.x86_64-linux.fx-both".class = "medium";
        "checks.x86_64-linux.fx-quick".class = "medium";
      }
    )
  );
  # More ready checks than the list's cap: the fixture checks and
  # readyExtra more unmeasured ones, each with three runs of 5 s.
  readyExtra = 26;
  readyExtraChecks = lib.listToAttrs (
    map (
      i:
      lib.nameValuePair "checks.x86_64-linux.fx-ready-${lib.fixedWidthNumber 2 i}" {
        class = "medium";
        measured = false;
      }
    ) (lib.range 1 readyExtra)
  );
  manyReadyRule = ruleIn "ChecksReadyToClassify" (rulesOver (sizeChecks // readyExtraChecks));
  # SshLoginWithUndeclaredKey over a declared set of its own, with Gitea's
  # account on magnetite not judged by a public key; judgedRule also with a
  # start time, which the test script moves to six hours before its start.
  declaredLoginRows = [
    [
      "alpha"
      "cameron"
      "ED25519"
      "SHA256:fx-declared-a"
    ]
    [
      "alpha"
      "root"
      "RSA"
      "SHA256:fx-declared-b"
    ]
    [
      "beta"
      "cameron"
      "ED25519"
      "SHA256:fx-declared-a"
    ]
    [
      "magnetite"
      "root"
      "RSA"
      "SHA256:fx-declared-b"
    ]
    [
      "electrum"
      "root"
      "RSA"
      "SHA256:fx-declared-b"
    ]
  ];
  loginArgs = {
    declaredLogins = lib.concatMapStringsSep ",\n" (
      row: "(${lib.concatMapStringsSep ", " (v: "'${v}'") row}, false, false)"
    ) declaredLoginRows;
    # fx-attach may attach on alpha; fx-both may there attach and log in.
    declaredAttaches = "('alpha', 'cameron', 'ED25519', 'SHA256:fx-attach', false, false), ('alpha', 'cameron', 'ED25519', 'SHA256:fx-declared-a', false, false)";
    giteaLogin = {
      host = "magnetite";
      account = "gitea";
    };
  };
  loginRuleOver =
    args:
    ruleIn "SshLoginWithUndeclaredKey"
      (self.lib.fleetAlertRules ({ inherit lib; } // loginArgs // args)).rules;
  judgedStart = "2000-01-01T00:00:00Z";
  loginRule = loginRuleOver { };
  judgedRule = loginRuleOver { loginJudgedFrom = judgedStart; };
  silentRule = ruleIn "SshLoginRecordSilent" (self.lib.fleetAlertRules { inherit lib; }).rules;
  deafRule =
    ruleIn "MergeQueueDeaf"
      (self.lib.fleetAlertRules { inherit lib queueRepositories; }).rules;
  attachRule =
    ruleIn "TernAttachWithUndeclaredKey"
      (self.lib.fleetAlertRules ({ inherit lib; } // loginArgs)).rules;
  # The test script moves these dates to where their names say.
  secretEnds = {
    "vars:fx-passed" = "2030-01-01";
    "sops:fx/in-13-days" = "2030-01-02";
    "legacy:fx.yaml#in-15-days" = "2030-01-03";
  };
  secretRulesOver =
    ends:
    lib.genAttrs [ "SecretValueEndsSoon" "SecretValueEnded" ] (
      alert:
      let
        rule =
          ruleIn alert
            (self.lib.fleetAlertRules {
              inherit lib;
              secretEnds = ends;
            }).rules;
      in
      assert rule.language == "promql" && rule.database == "fleet";
      rule.expr
    );
  fixtureSteps =
    let
      step = repository: schedule: step: longestSilenceHours: {
        inherit
          repository
          schedule
          step
          longestSilenceHours
          ;
      };
    in
    [
      (step "s/one" "hourly" "compare" 3)
      (step "s/late" "hourly" "compare" 3)
      (step "s/slow" "nightly" "compare" 30)
      (step "s/renamed" "hourly" "compare" 3)
      (step "s/moved" "hourly" "compare" 3)
      (step "s/never" "hourly" "default.compare" 3)
    ];
  # Two, so that a rule which reads one alone is seen.
  queueRepositories = [
    "cameronraysmith/vanixiets"
    "sciexp/orbifold"
  ];
  sqlRulesOver =
    convergence:
    map (r: { inherit (r) alert database expr; }) (
      lib.filter (r: (r.language or "") == "sql")
        (self.lib.fleetAlertRules (
          {
            inherit lib;
            checkSizes = checkSizesOf sizeChecks;
            inherit convergence;
            machineSystems = lib.genAttrs hosts (_: "x86_64-linux");
            loginJudgedFrom = judgedStart;
            scheduledSteps = fixtureSteps;
            inherit queueRepositories;
          }
          // loginArgs
        )).rules
    );
  # The rules about scheduled steps while no step is listed.
  unawaited = lib.filter (lib.hasPrefix "ScheduledStep") (
    map (r: r.alert)
      (self.lib.fleetAlertRules {
        inherit lib;
        scheduledSteps = [ ];
      }).rules
  );
  sqlRules =
    let
      withLaptop = fixture // {
        laptops = [ "fx-old-wait" ];
      };
    in
    sqlRulesOver withLaptop ++ sqlRulesOver (switched withLaptop);
in
{
  perSystem =
    {
      pkgs,
      system,
      fleetPkgs,
      ...
    }:
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        alert-rule-sql = {
          class = "medium";
          measured = false;
          reason = "one container starts the store once and asks it several hundred queries, one after the other";
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        alert-rule-sql = pkgs.testers.runNixOSTest {
          name = "alert-rule-sql";
          requiredFeatures = {
            nixos-test = true;
            uid-range = true;
          };
          node.pkgs = lib.mkForce fleetPkgs;
          containers.store =
            { pkgs, ... }:
            {
              imports = [ self.modules.nixos.greptimedb ];
              system.stateVersion = lib.trivial.release;
              environment.systemPackages = [ pkgs.curl ];
              services.greptimedb = {
                databases = { inherit (otelCollectorSchema.databases) app devloop fleet; };
                tables.devloop = lib.attrValues devloopCollection.ddl;
              };
              environment.etc = {
                "alert-rule-sql/users".text = ''
                  admin:rw=${passwords.admin}
                  regulator:ro=${passwords.regulator}
                '';
                "alert-rule-sql/admin-password".text = passwords.admin;
              };
              systemd.services.greptimedb.serviceConfig.LoadCredential = [ "users:/etc/alert-rule-sql/users" ];
              systemd.services.greptimedb-schema.serviceConfig.LoadCredential = [
                "admin-password:/etc/alert-rule-sql/admin-password"
              ];
            };
          testScript = ''
            import datetime
            import json
            import re
            import shlex
            import zoneinfo
            from collections import Counter

            DEPLOYED = json.loads(${builtins.toJSON (builtins.toJSON deployed.expr)})
            NOBODY_LISTED = json.loads(${builtins.toJSON (builtins.toJSON (dailyListOf (nobody fixture)).expr)})
            DAILY = json.loads(${builtins.toJSON (builtins.toJSON (dailyListOf fixture).expr)})
            NONE_LISTED = json.loads(${
              builtins.toJSON (
                builtins.toJSON
                  (dailyListOf (
                    fixture
                    // {
                      enrolled = [
                        "fx-released"
                        "fx-converged"
                      ];
                    }
                  )).expr
              )
            })
            PASSWORDS = json.loads(${builtins.toJSON (builtins.toJSON passwords)})
            assert ${builtins.toJSON deployed.database} == "devloop", "ConvergenceHeldOrWaiting is not on devloop"


            def sql(user, query, db="devloop", partitions=None):
                hints = [] if partitions is None else ["-H", f"x-greptime-hints: query_parallelism={partitions}"]
                cmd = [
                    "curl", "-sS", "-o", "/tmp/answer", "-w", "%{http_code}", "-u", f"{user}:{PASSWORDS[user]}",
                    *hints,
                    "--data-urlencode", f"sql={query}", f"http://127.0.0.1:4000/v1/sql?db={db}",
                ]
                status = store.succeed(shlex.join(cmd)).strip()
                answer = store.succeed("cat /tmp/answer")
                assert status == "200", f"HTTP {status}: {answer}"
                return json.loads(answer)["output"][0]


            def rows(query, db="devloop", partitions=None):
                return sql("regulator", query, db, partitions)["records"]["rows"]


            store.wait_for_unit("greptimedb-schema.service", timeout=120)
            NOW = int(store.succeed("date -u +%s").strip())
            HOUR = 3600


            def at(seconds_ago):
                return datetime.datetime.fromtimestamp(NOW - seconds_ago, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")


            def rejects(name, query, old, new, run, expected):
                assert old in query, f"mutant {name} found nothing to replace"
                got = run(query.replace(old, new))
                assert got != expected, f"mutant {name} left the answer {got}"
                print(f"mutant {name} rejected: {got}", flush=True)


            SIZE = json.loads(${builtins.toJSON (builtins.toJSON sizeRule.expr)})
            assert ${builtins.toJSON sizeRule.database} == "devloop", "CheckOutgrewItsClass is not on devloop"
            SIZE_ROWS = []


            def runs(attr, seconds, days_ago=1, project="cameronraysmith/vanixiets", status="succeeded", cached=False, built=True):
                """One ci_attribute row per duration, each its own build, finished days_ago days ago."""
                for duration in seconds:
                    ago = days_ago * 86400 + (len(SIZE_ROWS) if days_ago else 0)
                    SIZE_ROWS.append(
                        f"({1000 + len(SIZE_ROWS)}, '{attr}', '{attr.split('.')[1]}', '{status}', {str(cached).lower()}, false, "
                        f"{'NULL' if built is None else str(built).lower()}, '{at(ago + duration)}', '{at(ago)}', '{project}')"
                    )


            runs("checks.x86_64-linux.fx-grown", [420] * 3)
            runs("checks.x86_64-linux.fx-at-limit", [300] * 3)
            runs("checks.x86_64-linux.fx-two", [420] * 2)
            runs("checks.x86_64-linux.fx-hour", [10] * 9 + [3700])
            runs("checks.x86_64-linux.fx-cached", [30] * 3)
            runs("checks.x86_64-linux.fx-cached", [400] * 3, cached=True)
            runs("checks.x86_64-linux.fx-failed", [30] * 3)
            runs("checks.x86_64-linux.fx-failed", [400] * 3, status="failed")
            runs("checks.x86_64-linux.fx-project", [30] * 3)
            runs("checks.x86_64-linux.fx-project", [400] * 3, project="sciexp/ironstar")
            runs("checks.x86_64-linux.fx-moved", [420] * 2)
            runs("checks.x86_64-linux.member-fx-moved", [420] * 2, project="example/builder")
            # A check of that repository's own, which shares fx-two's name.
            runs("checks.x86_64-linux.fx-two", [420] * 2, project="example/builder")
            runs("checks.x86_64-linux.fx-old", [420] * 3, days_ago=32)
            runs("checks.x86_64-linux.fx-today", [420] * 3, days_ago=0)
            runs("checks.aarch64-darwin.fx-unmeasured", [30] * 3)
            runs("checks.aarch64-darwin.fx-downloads", [30] * 2)
            runs("checks.aarch64-darwin.fx-downloads", [4] * 2, built=False)
            runs("checks.x86_64-linux.fx-quick", [0.4] * 3)
            runs("checks.x86_64-linux.fx-two-built", [100] * 2)
            runs("checks.x86_64-linux.fx-two-built", [4], built=False)
            runs("checks.x86_64-linux.fx-masked", [100] * 3)
            runs("checks.x86_64-linux.fx-masked", [4] * 4, built=False)
            runs("checks.x86_64-linux.fx-unrecorded", [100] * 3, built=None)
            runs("checks.x86_64-linux.fx-both", [3700] * 3)
            READY_EXTRA = [f"checks.x86_64-linux.fx-ready-{i:02d}" for i in range(1, ${toString readyExtra} + 1)]
            for attr in READY_EXTRA:
                runs(attr, [5] * 3)
            # A name with no entry: the rule judges declared checks only.
            runs("checks.x86_64-linux.fx-undeclared", [4000] * 3)
            # For CheckHoldsUpTheRound, in the repository that nixbot builds.
            ROUND = {"project": "example/builder"}
            runs("checks.x86_64-linux.own-new-long", [60] * 2, days_ago=5, **ROUND)
            runs("checks.x86_64-linux.own-new-long", [420] * 3, **ROUND)
            runs("checks.x86_64-linux.own-too-long", [420] * 3, days_ago=5, **ROUND)
            runs("checks.x86_64-linux.own-too-long", [1200] * 4, **ROUND)
            runs("checks.x86_64-linux.own-long-before", [420] * 3, days_ago=5, **ROUND)
            runs("checks.x86_64-linux.own-long-before", [420], **ROUND)
            runs("checks.x86_64-linux.own-short", [240] * 3, **ROUND)
            runs("checks.x86_64-linux.member-declared", [420] * 3, **ROUND)
            runs("checks.x86_64-linux.own-seldom", [420] * 2, **ROUND)
            runs("checks.x86_64-linux.own-fetched", [420] * 3, cached=True, **ROUND)
            runs("checks.x86_64-linux.own-failed-early", [420] * 3, status="failed", **ROUND)
            runs("checks.x86_64-linux.own-cut-off", [3300], status="failed", **ROUND)
            runs("checks.x86_64-linux.own-cut-off-before", [3300], days_ago=3, status="failed", **ROUND)
            runs("checks.x86_64-linux.own-canceled", [3300], status="cancelled", **ROUND)
            runs("checks.x86_64-linux.own-elsewhere", [3300], project="sciexp/ironstar")
            sql(
                "admin",
                'INSERT INTO "ci_attribute" ("build_id", "attr", "system", "status", "cached", "abandoned", '
                '"built", "started_at", "finished_at", "project") VALUES ' + ", ".join(SIZE_ROWS),
            )
            sql("admin", "ADMIN flush_table('ci_attribute')")
            assert rows('SELECT count(*) FROM "ci_attribute"') == [[len(SIZE_ROWS)]]
            OUTGROWN = [
                ["checks.x86_64-linux.fx-both", "medium", 300, "a run over an hour, median over its limit",
                 "median 3700.0 s, slowest 3700.0 s, 3 runs in the 30 days before today, which give over enormous"],
                ["checks.x86_64-linux.fx-grown", "medium", 300, "median over its limit",
                 "median 420.0 s, slowest 420.0 s, 3 runs in the 30 days before today, which give large"],
                ["checks.x86_64-linux.fx-hour", "small", 60, "a run over an hour",
                 "median 10.0 s, slowest 3700.0 s, 10 runs in the 30 days before today, which give small"],
                ["checks.x86_64-linux.fx-masked", "small", 60, "median over its limit",
                 "median 100.0 s, slowest 100.0 s, 3 runs in the 30 days before today, which give medium"],
            ]


            def outgrown(query):
                return sorted(rows(query))


            with subtest("CheckOutgrewItsClass returns the outgrown checks, each with the conditions it met"):
                got = outgrown(SIZE)
                print(f"CheckOutgrewItsClass: {got}", flush=True)
                assert got == OUTGROWN, got

            with subtest("each CheckOutgrewItsClass mutant changes the answer"):
                head, tail = SIZE.split(" JOIN (VALUES ", 1)
                SIZE_MUTANTS = {
                    "limitOff": ("'medium', 300, true", "'medium', 3000, true"),
                    "atLimit": ("r.median_s > l.limit_s", "r.median_s >= l.limit_s"),
                    "minimumTwo": ("r.runs >= 3", "r.runs >= 2"),
                    "noBuiltFilter": (" AND built", ""),
                    "unrecordedCounted": (" AND built", " AND coalesce(built, true)"),
                    "noCachedFilter": (" AND NOT cached", ""),
                    "noStatusFilter": ("status = 'succeeded' AND ", ""),
                    "noProjectFilter": ("project = 'cameronraysmith/vanixiets' AND ", ""),
                    "noWindow": (" AND finished_at >= date_trunc('day', now()) - INTERVAL '30 days'", ""),
                    "todayJudged": (" AND finished_at < date_trunc('day', now())", ""),
                    "noHourArm": ("r.slowest_s > 3600 OR ", ""),
                    # The rule before the ready checks moved to their own:
                    # fx-unmeasured returns for its three runs alone.
                    "unmeasuredArm": ("(r.runs >= 3 AND r.median_s > l.limit_s)",
                                      "(r.runs >= 3 AND (NOT l.measured OR r.median_s > l.limit_s))"),
                }
                for name, (old, new) in SIZE_MUTANTS.items():
                    assert old in SIZE, f"mutant {name} found nothing to replace"
                    got = outgrown(SIZE.replace(old, new))
                    assert got != OUTGROWN, f"mutant {name} left the answer {got}"
                    print(f"mutant {name} rejected: {[row[0] for row in got]}", flush=True)
                dropped = "'checks.x86_64-linux.fx-grown', "
                assert dropped in head, "mutant inListDropped found nothing to replace"
                got = outgrown(head.replace(dropped, "") + " JOIN (VALUES " + tail)
                assert got != OUTGROWN, f"mutant inListDropped left the answer {got}"
                print(f"mutant inListDropped rejected: {[row[0] for row in got]}", flush=True)

            with subtest("CheckOutgrewItsClass counts the builds of both repositories when nixbot builds another"):
                SIZE_SWITCHED = json.loads(${builtins.toJSON (builtins.toJSON (sizeRuleIn (switched plan)).expr)})
                moved = ["checks.x86_64-linux.fx-moved", "medium", 300, "median over its limit",
                         "median 420.0 s, slowest 420.0 s, 4 runs in the 30 days before today, which give large"]
                both = sorted(OUTGROWN + [moved])
                got = outgrown(SIZE_SWITCHED)
                assert got == both, got
                for name, old, new in (
                    ("sizePrefixDropped", "'checks.x86_64-linux.member-", "'checks.x86_64-linux."),
                    ("sizeStoredName", "replace(CAST(attr AS STRING), '.member-', '.')", "CAST(attr AS STRING)"),
                    ("sizeBuilderUnread", "project = 'example/builder'", "project = 'example/other'"),
                    ("sizeFollowedUnread", "project = 'cameronraysmith/vanixiets'", "project = 'example/other'"),
                ):
                    rejects(name, SIZE_SWITCHED, old, new, outgrown, both)
                SIZE_MOVED = json.loads(${builtins.toJSON (builtins.toJSON (sizeRuleIn (moved plan)).expr)})
                SIZE_FORGOTTEN = json.loads(${builtins.toJSON (builtins.toJSON (sizeRuleIn (forgotten plan)).expr)})
                got = outgrown(SIZE_MOVED)
                assert got == both, got
                assert outgrown(SIZE_FORGOTTEN) != both, "mutant sizeFormerForgotten accepted"
                print("mutant sizeFormerForgotten rejected", flush=True)

            READY = json.loads(${builtins.toJSON (builtins.toJSON readyRule.expr)})
            NONE_READY = json.loads(${builtins.toJSON (builtins.toJSON noneReadyRule.expr)})
            MANY_READY = json.loads(${builtins.toJSON (builtins.toJSON manyReadyRule.expr)})
            assert ${builtins.toJSON readyRule.database} == "devloop", "ChecksReadyToClassify is not on devloop"


            def ready_line(attr, median, runs, gives):
                return f"{attr} (medium): median {median} s of {runs} runs, gives {gives}"


            READY_LINES = [
                ready_line("checks.aarch64-darwin.fx-unmeasured", "30.0", 3, "small"),
                ready_line("checks.x86_64-linux.fx-both", "3700.0", 3, "over enormous"),
                ready_line("checks.x86_64-linux.fx-quick", "0.4", 3, "small"),
            ]
            ALL_READY = sorted(READY_LINES + [ready_line(attr, "5.0", 3, "small") for attr in READY_EXTRA])
            MANY_LINES = ALL_READY[:25] + [f"and {len(ALL_READY) - 25} more"]


            def ready_list(query):
                answer = rows(query)
                if not answer:
                    return None
                assert len(answer) == 1 and len(answer[0]) == 1, answer
                return answer[0][0].split("\n") if answer[0][0] is not None else [None]


            HOLDS_UP = json.loads(${builtins.toJSON (builtins.toJSON roundRule.expr)})
            HOLDS_UP_LINES = [
                "checks.x86_64-linux.fx-undeclared: ran 66.7 min yesterday, median 66.7 min and slowest 66.7 min in 30 days",
                "checks.x86_64-linux.fx-both: ran 61.7 min yesterday, median 61.7 min and slowest 61.7 min in 30 days",
                "checks.x86_64-linux.fx-hour: ran 61.7 min yesterday, median 0.2 min and slowest 61.7 min in 30 days",
                "checks.x86_64-linux.own-cut-off: ran 55.0 min yesterday, median 55.0 min and slowest 55.0 min in 30 days",
                "checks.x86_64-linux.own-too-long: its median is now over 15 minutes, median 20.0 min and slowest 20.0 min in 30 days",
                "checks.x86_64-linux.own-new-long: its median is now over 5 minutes, median 7.0 min and slowest 7.0 min in 30 days",
            ]
            with subtest("CheckHoldsUpTheRound names what went over a limit yesterday, and what was cut off"):
                got = ready_list(HOLDS_UP)
                assert got == HOLDS_UP_LINES, got
                for name, old, new in (
                    ("roundCutOffUnread", "status = 'failed'", "status = 'unknown'"),
                    ("roundEarlyFailures", " AND finished_at - started_at >= INTERVAL '45 minutes'", ""),
                    ("roundCached", " AND NOT cached", ""),
                    ("roundSeldom", "runs_now >= 3", "runs_now >= 2"),
                    ("roundLongBefore", "AND NOT coalesce(runs_before >= 3", "AND NOT coalesce(runs_before >= 9"),
                    ("roundEveryLimit", "median_now > 15", "median_now > 25"),
                    ("roundTheirChecks", " AND attr NOT LIKE 'checks.%.member-%'", ""),
                    ("roundElsewhere", "'example/builder')", "'example/builder', 'sciexp/ironstar')"),
                ):
                    rejects(name, HOLDS_UP, old, new, ready_list, HOLDS_UP_LINES)
                assert ready_list(HOLDS_UP.replace("yesterday >= 45 OR", "").replace("median_now > ", "median_now > 1000 + ")) is None

            with subtest("ChecksReadyToClassify returns one row listing the unmeasured checks with three runs"):
                got = ready_list(READY)
                print(f"ChecksReadyToClassify: {got}", flush=True)
                assert got == READY_LINES, got

            with subtest("ChecksReadyToClassify returns no row when no unmeasured check has three runs"):
                got = ready_list(NONE_READY)
                assert got is None, got

            with subtest("ChecksReadyToClassify lists 25 checks and how many more"):
                got = ready_list(MANY_READY)
                print(f"ChecksReadyToClassify over {len(ALL_READY)} ready checks: {len(got)} lines, ending {got[-2:]}", flush=True)
                assert got == MANY_LINES, got

            with subtest("each ChecksReadyToClassify mutant changes the answer"):
                in_list = "WHERE attr IN ("
                every_check = in_list + SIZE.split(in_list, 1)[1].split(")", 1)[0] + ")"
                unmeasured = in_list + READY.split(in_list, 1)[1].split(")", 1)[0] + ")"
                for name, query, expected, old, new in [
                    ("minimumTwo", READY, READY_LINES, "r.runs >= 3", "r.runs >= 2"),
                    ("noBuiltFilter", READY, READY_LINES, " AND built", ""),
                    ("floorKept", READY, READY_LINES, " AND built", " AND built AND finished_at - started_at >= INTERVAL '1 second'"),
                    # The scan over every declared check, as CheckOutgrewItsClass's.
                    ("measuredListed", READY, READY_LINES, unmeasured, every_check),
                    ("noHaving", NONE_READY, None, " HAVING count(*) > 0", ""),
                    ("noCap", MANY_READY, MANY_LINES, " WHERE rn <= 25", ""),
                ]:
                    assert old in query, f"mutant {name} found nothing to replace"
                    got = ready_list(query.replace(old, new))
                    assert got != expected, f"mutant {name} left the answer {got}"
                    print(f"mutant {name} rejected: {got if got is None else len(got)} lines", flush=True)

            with subtest("CheckOutgrewItsClass's EXPLAIN ANALYZE over flushed rows"):
                plan = "\n".join(row[-1] for row in rows("EXPLAIN ANALYZE " + SIZE))
                scans = [part for part in plan.splitlines() if "SeqScan:" in part]
                assert len(scans) == 1 and '"mem_ranges":0' in scans[0], scans
                scanned = scans[0].split("output_bytes: ", 1)[1].split(",", 1)[0]
                print(f"CheckOutgrewItsClass: the scan output {scanned} from {len(SIZE_ROWS)} rows", flush=True)

            COMMIT = {n: f"{n}" * 40 for n in "abcdef"}
            RECORD = []


            def line(host, hours_ago, kind, commit=None, hold=None, release=None, until=None, waiting=None, by=None, closure=None, session=None):
                def text(value):
                    return "NULL" if value is None else "'" + value.replace("'", "'" * 2) + "'"
                RECORD.append(
                    f"({text(host)}, {text(kind)}, {text(closure)}, {text(commit)}, {text(hold)}, {text(release)}, "
                    f"{text(None if until is None else at(-until * HOUR))}, {text(waiting)}, {text(by)}, {text(session)}, '{at(hours_ago * HOUR)}')"
                )


            HOSTS = ("fx-held", "fx-released", "fx-expired", "fx-waiting", "fx-pushed", "fx-pushed-hold",
                     "fx-unactivated", "fx-converged", "fx-old-wait", "fx-key", "fx-key-converged", "fx-observer", "fx-other",
                     "fx-held-under", "fx-held-twice")
            for host in HOSTS:
                line(host, 2000, "activation", closure=f"/nix/store/old-{host}")
            line("fx-held", 2, "hold", commit=COMMIT["a"], hold="h-held", until=20, by="sess-a", session="repair 0123456789ab")
            line("fx-released", 3, "hold", commit=COMMIT["b"], hold="h-released", until=20, by="sess-b")
            line("fx-released", 2, "release", release="h-released", by="sess-b")
            line("fx-expired", 30, "hold", commit=COMMIT["c"], hold="h-expired", until=-6, by="sess-c")
            # An older hold stands under a newer, released one.
            line("fx-held-under", 5, "hold", commit=COMMIT["a"], hold="h-under", until=20, by="sess-i")
            line("fx-held-under", 3, "hold", commit=COMMIT["b"], hold="h-over", until=21, by="sess-j")
            line("fx-held-under", 2, "release", release="h-over", by="sess-j")
            line("fx-held-twice", 5, "hold", commit=COMMIT["a"], hold="h-first", until=20, by="sess-k")
            line("fx-held-twice", 3, "hold", commit=COMMIT["b"], hold="h-second", until=21, by="sess-l")
            line("fx-waiting", 10, "waiting", commit=COMMIT["d"], waiting="needs-push")
            # A plain activation after the wait, which attributes no commit:
            # still waiting, as the gate judges it.
            line("fx-pushed", 10, "waiting", commit=COMMIT["e"], waiting="needs-push")
            line("fx-pushed", 5, "activation", closure="/nix/store/plain")
            # A push deploy after the wait: its hold, then an activation of the
            # hold's closure, written before `kind` existed.
            line("fx-pushed-hold", 10, "waiting", commit=COMMIT["e"], waiting="needs-push")
            line("fx-pushed-hold", 6, "hold", commit=COMMIT["f"], hold="h-push", until=-1, by="sess-f", closure="/nix/store/pushed")
            line("fx-pushed-hold", 5, None, closure="/nix/store/pushed")
            # A hold after the wait whose closure never activated.
            line("fx-unactivated", 10, "waiting", commit=COMMIT["e"], waiting="needs-push")
            line("fx-unactivated", 6, "hold", commit=COMMIT["f"], hold="h-unactivated", until=-1, by="sess-g", closure="/nix/store/never")
            line("fx-unactivated", 5, "activation", closure="/nix/store/other")
            line("fx-converged", 10, "waiting", commit=COMMIT["e"], waiting="needs-push")
            line("fx-converged", 5, "converged", commit=COMMIT["f"], closure="/nix/store/converged")
            # A wait 40 days old that nothing ended.
            line("fx-old-wait", 960, "waiting", commit=COMMIT["c"], waiting="needs-push")
            # A push deploy after a wait for a machine key does not end it.
            line("fx-key", 10, "waiting", commit=COMMIT["e"], waiting="machine-key")
            line("fx-key", 6, "hold", commit=COMMIT["f"], hold="h-key", until=-1, by="sess-h", closure="/nix/store/key-pushed")
            line("fx-key", 5, "activation", closure="/nix/store/key-pushed")
            line("fx-key-converged", 10, "waiting", commit=COMMIT["e"], waiting="machine-key")
            line("fx-key-converged", 5, "converged", commit=COMMIT["f"], closure="/nix/store/key-converged")
            line("fx-observer", 2, "hold", commit=COMMIT["a"], hold="h-observer", until=20, by="sess-d")
            line("fx-observer", 1, "waiting", commit=COMMIT["d"], waiting="machine-key")
            line("fx-other", 2, "hold", commit=COMMIT["a"], hold="h-other", until=20, by="sess-e")
            line("fh-dead", 4, "hold", commit=COMMIT["a"], hold="aa01aa01aa01", until=20, by="ada", session="hand", closure="/nix/store/hand")
            line("fh-dead", 3.5, "activation", closure="/nix/store/other")
            # Its older hold's system was activated, its newer one's not.
            line("fh-switched", 6, "hold", commit=COMMIT["a"], hold="aa02aa02aa02", until=18, by="ada", session="hand", closure="/nix/store/hand")
            line("fh-switched", 5, "activation", closure="/nix/store/hand")
            line("fh-switched", 3.1, "hold", commit=COMMIT["b"], hold="aa03aa03aa03", until=20.9, by="bob", session="hand", closure="/nix/store/next")
            line("fh-young", 2.9, "hold", commit=COMMIT["a"], hold="aa04aa04aa04", until=21.1, by="ada", session="hand", closure="/nix/store/hand")
            line("fh-ended", 5, "hold", commit=COMMIT["a"], hold="aa05aa05aa05", until=19, by="ada", session="hand", closure="/nix/store/hand")
            line("fh-ended", 4, "release", release="aa05aa05aa05", by="ada")
            line("fh-expired", 30, "hold", commit=COMMIT["a"], hold="aa06aa06aa06", until=-6, by="ada", session="hand", closure="/nix/store/hand")
            line("fh-session", 5, "hold", commit=COMMIT["a"], hold="aa07aa07aa07", until=19, by="ada", session="sess-o", closure="/nix/store/hand")
            # Lines our programs do not write.
            line("fh-odd", 6, "hold", commit=COMMIT["a"], hold="x'}'; touch /tmp/pwned; #", until=18, by="ada'; touch /tmp/pwned", session="hand")
            line("fh-odd", 5, "hold", commit=COMMIT["a"], hold="x'}'; touch /tmp/pwned; #2", until=19, by="ada", session="hand")
            line("fh-odd", 4, "hold", commit=COMMIT["a"], hold="aa09aa09aa09\n", until=20, by="ada", session="hand")
            line("fh-else'; touch /tmp/pwned", 4, "hold", commit=COMMIT["a"], hold="aa10aa10aa10", until=20, by="ada", session="hand")
            line("fh-unnamed", 5, "hold", commit=COMMIT["a"], hold="aa08aa08aa08", until=19, by="ada", closure="/nix/store/hand")
            sql(
                "admin",
                'INSERT INTO "deploy_record" ("host", "kind", "closure", "commit", "hold", "release", "until", "waiting", "by", "session", "ts") VALUES '
                + ", ".join(RECORD),
            )
            assert rows('SELECT count(*) FROM "deploy_record"') == [[len(RECORD)]]


            # Both queries judge every hold; this judges the newest alone.
            NEWEST_HOLD_ONLY = (
                "FROM record AS o LEFT JOIN",
                "FROM (SELECT * FROM (SELECT *, row_number() OVER (PARTITION BY host ORDER BY ts DESC) AS n FROM record WHERE kind = 'hold') "
                "AS ranked WHERE n = 1) AS o LEFT JOIN",
            )


            def listed(query):
                answer = rows(query)
                if not answer:
                    return None
                assert len(answer) == 1 and len(answer[0]) == 1, answer
                return sorted(answer[0][0].split("\n"))


            def new_york(time):
                return time.astimezone(zoneinfo.ZoneInfo("America/New_York")).strftime("%b %-d, %-I:%M %p ET")


            def minute(seconds_ago):
                """A stored time as the rules' posts write it."""
                return new_york(datetime.datetime.fromtimestamp(NOW - seconds_ago, datetime.timezone.utc))


            with subtest("ConvergenceHeldOrWaiting lists the held and the waiting converging hosts"):
                got = listed(DAILY)
                print(f"ConvergenceHeldOrWaiting: {got}", flush=True)
                assert got == [
                    f"fx-held is held by sess-a on a repair by hand of 0123456789ab, at {COMMIT['a'][:12]} until {minute(-20 * HOUR)}",
                    f"fx-held-twice is held by sess-l at {COMMIT['b'][:12]} until {minute(-21 * HOUR)}",
                    f"fx-held-under is held by sess-i at {COMMIT['a'][:12]} until {minute(-20 * HOUR)}",
                    f"fx-key waits for its machine key, named by main {COMMIT['e'][:12]}",
                    f"fx-old-wait waits for a push deploy of main {COMMIT['c'][:12]}",
                    f"fx-pushed waits for a push deploy of main {COMMIT['e'][:12]}",
                    f"fx-unactivated waits for a push deploy of main {COMMIT['e'][:12]}",
                    f"fx-waiting waits for a push deploy of main {COMMIT['d'][:12]}",
                ], got

            with subtest("ConvergenceHeldOrWaiting returns no row with nothing to list or nothing enrolled"):
                assert listed(NONE_LISTED) is None
                assert "FROM deploy_record WHERE false)" in NOBODY_LISTED, NOBODY_LISTED
                assert listed(NOBODY_LISTED) is None

            with subtest("each ConvergenceHeldOrWaiting mutant changes the answer"):
                MUTANTS = {
                    "newestHoldOnly": NEWEST_HOLD_ONLY,
                    "everyActiveHold": (" AS active WHERE rn = 1", " AS active"),
                    "noRelease": (' AND o."until" > now() AND r.host IS NULL', ' AND o."until" > now()'),
                    "noExpiry": (' AND o."until" > now()', ""),
                    "plainActivationEnds": ("c.kind = 'converged'", "c.kind IN ('converged', 'activation')"),
                    "anyActivationAfterHold": (" AND a.closure = h.closure", ""),
                    "keyWaitEndsAtPush": (" WHERE w.waiting = 'needs-push'", ""),
                    "repairUnnamed": ("WHEN \"session\" LIKE 'repair %' THEN", "WHEN false THEN"),
                    "waitUnnamed": ("WHEN waiting = 'machine-key' THEN", "WHEN false THEN"),
                    "legacyLineNotActivation": ("coalesce(kind, 'activation')", "kind"),
                    "thirtyDayBound": ("FROM deploy_record WHERE host IN (", "FROM deploy_record WHERE ts >= now() - INTERVAL '30 days' AND host IN ("),
                    "noHostFilter": ("WHERE host IN (", "WHERE true OR host IN ("),
                }
                expected = listed(DAILY)
                for name, (old, new) in MUTANTS.items():
                    assert old in DAILY, f"mutant {name} found nothing to replace"
                    got = listed(DAILY.replace(old, new))
                    assert got != expected, f"mutant {name} left the answer {got}"
                    print(f"mutant {name} rejected: {got}", flush=True)
                assert " HAVING count(*) > 0" in NONE_LISTED
                got = rows(NONE_LISTED.replace(" HAVING count(*) > 0", ""))
                assert got != [], "mutant noHaving left no row"
                print(f"mutant noHaving rejected: {got}", flush=True)

            with subtest("HandDeployUnfinished returns each hand deploy's hold that stands for over 3 h"):
                HAND = json.loads(${builtins.toJSON (builtins.toJSON handRule.expr)})

                def unfinished(host, hold, by, since, until, key):
                    release = json.dumps({"host": host, "kind": "release", "release": hold, "by": f"root on {host}"}, separators=(",", ":"))
                    return [
                        host, hold, by,
                        f"{host} takes no release and no other deploy since {minute(since * HOUR)}: a deploy by hand, started then by {by}, "
                        f"has not ended. By itself this ends at {minute(-until * HOUR)}. {key} "
                        f"The command, as root on {host}: /run/current-system/sw/bin/deploy-record-append '{release}'",
                    ]

                unswitched = "That deploy has not switched the server."
                standing = [
                    unfinished("fh-dead", "aa01aa01aa01", "ada", 4, 20, unswitched),
                    unfinished("fh-switched", "aa02aa02aa02", "ada", 6, 18, "That deploy has switched the server."),
                    unfinished("fh-switched", "aa03aa03aa03", "bob", 3.1, 20.9, unswitched),
                ]
                NO_COMMAND = "So this message gives no command, and nothing from it is to be pasted anywhere: first find out who wrote that line"
                ODD_ID = f"The record holds a hold with an unusual id, which none of our programs writes. {NO_COMMAND}"
                OTHER_HOST = f"The record names a server that is not one of ours. {NO_COMMAND}"

                def odd(host, hold, by, since, until, why):
                    return [
                        host, hold, by,
                        f"{host} takes no release and no other deploy since {minute(since * HOUR)}: a deploy by hand, started then by {by}, "
                        f"has not ended. By itself this ends at {minute(-until * HOUR)}. {why}",
                    ]

                def set_at(hours_ago):
                    return f"an unusual id, set {at(hours_ago * HOUR).replace('T', ' ').replace('Z', ' UTC')}"

                standing = sorted(standing + [
                    odd("fh-odd", set_at(6), "an unusual name", 6, 18, ODD_ID),
                    odd("fh-odd", set_at(5), "ada", 5, 19, ODD_ID),
                    odd("fh-odd", set_at(4), "ada", 4, 20, ODD_ID),
                    odd("unknown-server", "aa10aa10aa10", "ada", 4, 20, OTHER_HOST),
                ])
                got = sorted(rows(HAND))
                assert "touch" not in json.dumps(got) and "aa09" not in json.dumps(got), got
                print(f"HandDeployUnfinished: {got}", flush=True)
                assert got == standing, got
                for name, old, new in (
                    ("handReleasedCounted", " AND r.host IS NULL", ""),
                    ("handExpiredCounted", ' AND o."until" > now()', ""),
                    ("handAnySession", """ AND o."session" = 'hand'""", ""),
                    ("handAtOnce", " AND o.ts <= now() - INTERVAL '3 hours'", ""),
                    ("handAnyActivation", " AND a.closure = h.closure", ""),
                    ("handIdUnchecked", "'^[0-9a-f]{12}$'", "'.*'"),
                    ("handHostUnchecked", "coalesce(h.host IN (", "coalesce(true OR h.host IN ("),
                    ("handNameUnchecked", "'^[a-z_][a-z0-9_-]{0,31}$'", "'.*'"),
                    ("handOddOnesOneInstance", "to_char(ts, '%Y-%m-%d %H:%M:%S%.6f UTC')", "'once'"),
                    ("handOneHoldPerHost", ' AND a."hold" = h."hold"', ""),
                ):
                    rejects(name, HAND, old, new, lambda query: sorted(rows(query)), standing)

            BEHIND_DEPLOYED = json.loads(${builtins.toJSON (builtins.toJSON (convergenceRuleOf "ConvergenceBehind" self.lib.fleetConvergence).expr)})
            KEY = json.loads(${builtins.toJSON (builtins.toJSON (keyRuleOf fixture).expr)})
            KEY_NOBODY = json.loads(${builtins.toJSON (builtins.toJSON (keyRuleOf (nobody fixture)).expr)})
            KEY_DEPLOYED = json.loads(${builtins.toJSON (builtins.toJSON (keyRuleOf self.lib.fleetConvergence).expr)})

            with subtest("the deployed convergence rules judge the enrolled hosts that are not observe-only"):
                converging = sorted(json.loads(${builtins.toJSON (builtins.toJSON (lib.subtractLists self.lib.fleetConvergence.observeOnly self.lib.fleetConvergence.enrolled))}))
                planned = re.findall(r"\('([a-z0-9-]+)', 'checks\.[^']+', \d+, (?:true|false), (true|false)\)", BEHIND_DEPLOYED)
                judged = {"ConvergenceBehind": sorted(host for host, converges in planned if converges == "true")}
                for name, query in (("ConvergenceHeldOrWaiting", DEPLOYED), ("ConvergenceWaitingForKey", KEY_DEPLOYED)):
                    clause = re.search(r"FROM deploy_record WHERE (?:host IN \(([^)]*)\)|false)\)", query)
                    assert clause is not None, f"{name} has no clause on the hosts it reads: {query}"
                    judged[name] = sorted(re.findall(r"'([a-z0-9-]+)'", clause.group(1) or ""))
                print(f"deployed convergence rules: {judged}", flush=True)
                assert all(hosts == converging for hosts in judged.values()), (judged, converging)

            with subtest("ConvergenceWaitingForKey returns the host whose wait for its machine key no convergence ended"):
                waiting_for_key = [["fx-key", f"the release of main {COMMIT['e'][:12]} names the key, refused since {minute(10 * HOUR)}"]]
                got = rows(KEY)
                print(f"ConvergenceWaitingForKey: {got}", flush=True)
                assert got == waiting_for_key, got
                assert rows(KEY_NOBODY) == [], "it fires with nothing enrolled"
                for name, old, new in [
                    ("keyEndsAtActivation", "WHERE kind = 'converged' GROUP BY", "WHERE kind IN ('converged', 'activation') GROUP BY"),
                    ("keyAnyWait", "w.waiting = 'machine-key' AND ", ""),
                    ("keyNeverEnds", " AND c.host IS NULL", ""),
                    ("keyNoHostFilter", "WHERE host IN (", "WHERE true OR host IN ("),
                ]:
                    rejects(name, KEY, old, new, lambda query: sorted(rows(query)), waiting_for_key)

            AWAITED = json.loads(${builtins.toJSON (builtins.toJSON awaitedRule.expr)})
            HEAD = json.loads(${builtins.toJSON (builtins.toJSON headRule.expr)})
            BEHIND_NOBODY = json.loads(${builtins.toJSON (builtins.toJSON (convergenceRuleOf "ConvergenceBehind" (nobody behindFixture)).expr)})
            BEHIND_SWITCHED = json.loads(${builtins.toJSON (builtins.toJSON (convergenceRuleOf "ConvergenceBehind" (switched behindFixture)).expr)})
            BEHIND_MOVED = json.loads(${builtins.toJSON (builtins.toJSON (convergenceRuleOf "ConvergenceBehind" (moved behindFixture)).expr)})
            BEHIND_FORGOTTEN = json.loads(${builtins.toJSON (builtins.toJSON (convergenceRuleOf "ConvergenceBehind" (forgotten behindFixture)).expr)})
            BEHIND = json.loads(${builtins.toJSON (builtins.toJSON (convergenceRuleOf "ConvergenceBehind" behindFixture).expr)})
            RELEASE = {n: f"{n}{n + 1}" * 20 for n in range(1, 6)}


            def release(position, commit, hours_ago):
                sql(
                    "admin",
                    'INSERT INTO "release" ("release", "commit", "position", "ts") VALUES '
                    f"('{RELEASE[position]}', '{commit * 40}', {position}, '{at(hours_ago * HOUR)}')",
                )


            def deploy_heads(*heads):
                """Readings of the head, each (head, minutes ago[, unreleased, hours since the oldest])."""
                sql(
                    "admin",
                    'INSERT INTO "deploy_head" ("head", "unreleased", "unreleased_since", "ts") VALUES '
                    + ", ".join(
                        f"('{head}', {'NULL' if not counted else counted[0]}, "
                        f"{'NULL' if len(counted) < 2 else repr(at(counted[1] * HOUR))}, '{at(minutes * 60)}')"
                        for head, minutes, *counted in heads
                    ),
                )


            with subtest("ReleaseAwaited reports the newest reading's unreleased merges"):
                assert rows(AWAITED) == [], rows(AWAITED)
                deploy_heads(("ee" * 20, 26 * 60, 9, 200))
                assert rows(AWAITED) == [], rows(AWAITED)
                stale = [[f"9 merges are not released, the oldest from {minute(200 * HOUR)}"]]
                got = rows(AWAITED.replace(" WHERE ts >= now() - INTERVAL '1 day'", ""))
                assert got == stale, f"mutant awaitedStale left the answer {got}"
                print(f"mutant awaitedStale rejected: {got}", flush=True)
                deploy_heads((RELEASE[4], 300))
                assert rows(AWAITED) == [], "it posts before the first release"
                deploy_heads((RELEASE[4], 290, 5, 39), (RELEASE[4], 280, 1, 19))
                awaited = [[f"1 merge is not released, the oldest from {minute(19 * HOUR)}"]]
                got = rows(AWAITED)
                print(f"ReleaseAwaited: {got}", flush=True)
                assert got == awaited, got
                rejects("awaitedOldest", AWAITED, "ORDER BY ts DESC", "ORDER BY ts", rows, awaited)
                deploy_heads((RELEASE[4], 270, 0))
                assert rows(AWAITED) == [], rows(AWAITED)
                rejects("awaitedNone", AWAITED, " AND unreleased > 0", "", rows, [])
                rejects("awaitedAnyReading", AWAITED, "rn = 1 AND ", "", rows, [])


            with subtest("DeployHeadUnverified returns the newest head of deploy while it is no release"):
                release(4, "6", 5)
                assert rows(HEAD) == [], rows(HEAD)
                deploy_heads((RELEASE[4], 75), ("ef" * 20, 60), ("ef" * 20, 45))
                unverified = [["ef" * 20, f"there since {minute(HOUR)}"]]
                got = rows(HEAD)
                print(f"DeployHeadUnverified: {got}", flush=True)
                assert got == unverified, got
                rejects("neverFires", HEAD, "r.sha IS NULL", "r.sha <> h.head", rows, unverified)
                deploy_heads((RELEASE[4], 30))
                assert rows(HEAD) == [], rows(HEAD)
                rejects("everyHead", HEAD, "h.rn = 1 AND ", "", rows, [])

            DAY = 24 * HOUR


            def fleet_sql(query):
                cmd = [
                    "curl", "-sS", "-o", "/tmp/answer", "-w", "%{http_code}", "-u", f"admin:{PASSWORDS['admin']}",
                    "--data-urlencode", f"sql={query}", "http://127.0.0.1:4000/v1/sql?db=fleet",
                ]
                status = store.succeed(shlex.join(cmd)).strip()
                assert status == "200", f"HTTP {status}: {store.succeed('cat /tmp/answer')}"


            LOGIN = json.loads(${builtins.toJSON (builtins.toJSON loginRule.expr)})
            JUDGED = json.loads(${builtins.toJSON (builtins.toJSON judgedRule.expr)})
            SILENT = json.loads(${builtins.toJSON (builtins.toJSON silentRule.expr)})
            DECLARED = json.loads(${builtins.toJSON (builtins.toJSON declaredLoginRows)})
            assert ${builtins.toJSON loginRule.database} == "devloop", "SshLoginWithUndeclaredKey is not on devloop"
            assert ${builtins.toJSON silentRule.database} == "devloop", "SshLoginRecordSilent is not on devloop"
            LOGIN_ROWS = []


            def login(host, account, method, key_type, fingerprint, ago=HOUR, received_ago=None, address="10.0.0.1", port=True):
                """One login_event row, its ts ago seconds back and received_at received_ago (default ago) back."""
                def text(value):
                    return "NULL" if value is None else f"'{value}'"
                source_port = 40000 + len(LOGIN_ROWS) if port else "NULL"
                LOGIN_ROWS.append(
                    f"({text(host)}, {text(account)}, {text(method)}, {text(key_type)}, {text(fingerprint)}, {text(address)}, "
                    f"{source_port}, {1000 + len(LOGIN_ROWS)}, '{at(ago if received_ago is None else received_ago)}', '{at(ago)}')"
                )


            login("alpha", "cameron", "publickey", "ED25519", "SHA256:fx-declared-a")
            login("alpha", "cameron", "publickey", "ED25519", "SHA256:fx-undeclared", ago=2 * HOUR, address="10.0.0.1")
            login("alpha", "cameron", "publickey", "ED25519", "SHA256:fx-undeclared", ago=HOUR, address="10.0.0.2")
            login("alpha", "crs58", "publickey", "ED25519", "SHA256:fx-declared-a")
            login("gamma", "cameron", "publickey", "ED25519", "SHA256:fx-declared-a")
            login("alpha", "cameron", "publickey", "RSA", "SHA256:fx-declared-a")
            login("alpha", "cameron", "hostbased", "ED25519", "SHA256:fx-declared-a")
            login("alpha", "cameron", "password", None, None)
            login("magnetite", None, "unparsed", None, None, address=None, port=False)
            login("alpha", "cameron", "publickey", "ED25519", None)
            login("magnetite", "gitea", "publickey", "ED25519", "SHA256:fx-gitea")
            login("magnetite", "gitea", "password", None, None)
            login("magnetite", "root", "publickey", "RSA", "SHA256:fx-declared-b")
            login("magnetite", "root", "publickey", "ED25519", "SHA256:fx-magnetite-root")
            login("electrum", "root", "publickey", "RSA", "SHA256:fx-declared-b")
            login("alpha", "root", "publickey", "ED25519", "SHA256:fx-aged", ago=14 * HOUR, received_ago=13 * HOUR)
            login("alpha", "root", "publickey", "ED25519", "SHA256:fx-backlog", ago=3 * DAY, received_ago=60)
            login("delta", "cameron", "publickey", "ED25519", "SHA256:fx-before-start", ago=7 * HOUR)
            login("delta", "cameron", "publickey", "ED25519", "SHA256:fx-after-start", ago=5 * HOUR)
            login("pyrite", "cameron", "publickey", "RSA", "SHA256:fx-pyrite", ago=26 * HOUR, received_ago=25 * HOUR)
            # Tern's attaches: they never reach the sshd rules, so cinnabar and
            # pyrite, with no sshd login in 24 h, stay silent beside them.
            login("alpha", "cameron", "tern", None, "SHA256:fx-attach")
            login("alpha", "cameron", "tern", None, "SHA256:fx-declared-a")
            login("alpha", "cameron", "tern", None, "SHA256:fx-undeclared")
            login("alpha", "root", "tern", None, "SHA256:fx-attach")
            login("cinnabar", "cameron", "tern", None, "SHA256:fx-attach")
            login("pyrite", "cameron", "tern", None, "SHA256:fx-declared-b", ago=3 * DAY, received_ago=60)
            login("alpha", "cameron", "tern", None, "SHA256:fx-attach-aged", ago=14 * HOUR, received_ago=13 * HOUR)
            login("alpha", None, "tern-unparsed", None, None, address=None, port=False)
            # A key declared to attach only is not one to log in to sshd with.
            login("alpha", "cameron", "publickey", "ED25519", "SHA256:fx-attach")
            sql(
                "admin",
                'INSERT INTO "login_event" ("host", "account", "method", "key_type", "fingerprint", "source_address", '
                '"source_port", "pid", "received_at", "ts") VALUES ' + ", ".join(LOGIN_ROWS),
            )
            assert rows('SELECT count(*) FROM "login_event"') == [[len(LOGIN_ROWS)]]
            UNDECLARED = ["alpha", "cameron", "ED25519", "SHA256:fx-undeclared", "publickey"]
            NULL_FINGERPRINT = ["alpha", "cameron", "ED25519", None, "publickey"]
            ATTACH_KEY_LOGIN = ["alpha", "cameron", "ED25519", "SHA256:fx-attach", "publickey"]
            BACKLOG = ["alpha", "root", "ED25519", "SHA256:fx-backlog", "publickey"]
            BEFORE_START = ["delta", "cameron", "ED25519", "SHA256:fx-before-start", "publickey"]
            UNDECLARED_LOGINS = [
                UNDECLARED,
                ["alpha", "crs58", "ED25519", "SHA256:fx-declared-a", "publickey"],
                ["gamma", "cameron", "ED25519", "SHA256:fx-declared-a", "publickey"],
                ["alpha", "cameron", "RSA", "SHA256:fx-declared-a", "publickey"],
                ["alpha", "cameron", "ED25519", "SHA256:fx-declared-a", "hostbased"],
                ["alpha", "cameron", None, None, "password"],
                ["magnetite", None, None, None, "unparsed"],
                NULL_FINGERPRINT,
                ["magnetite", "gitea", None, None, "password"],
                ["magnetite", "root", "ED25519", "SHA256:fx-magnetite-root", "publickey"],
                BACKLOG,
                BEFORE_START,
                ["delta", "cameron", "ED25519", "SHA256:fx-after-start", "publickey"],
                ATTACH_KEY_LOGIN,
            ]


            def by_text(row):
                return [str(v) for v in row]


            def instances(query):
                return sorted((row[:5] for row in rows(query)), key=by_text)


            def changed(expected, removed=(), added=()):
                return sorted([r for r in expected if r not in removed] + list(added), key=by_text)


            with subtest("SshLoginWithUndeclaredKey returns exactly the logins the declared set does not allow"):
                answer = rows(LOGIN)
                for row in answer:
                    print(f"SshLoginWithUndeclaredKey: {row}", flush=True)
                assert instances(LOGIN) == changed(UNDECLARED_LOGINS), instances(LOGIN)
                value = next(row[5] for row in answer if row[:5] == UNDECLARED)
                assert value.startswith("2 logins, first ") and "10.0.0.1" in value and "10.0.0.2" in value, value
                value = next(row[5] for row in answer if row[4] == "unparsed")
                assert value.startswith("1 login, first ") and value.endswith(", from no address"), value

            with subtest("SshLoginWithUndeclaredKey with a start time leaves out the logins before it"):
                start = datetime.datetime.fromtimestamp(NOW - 6 * HOUR, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
                clause = " AND ts >= CAST('${judgedStart}' AS TIMESTAMP)"
                assert clause in JUDGED and clause not in LOGIN, "the start time's clause is not where its case expects it"
                judged = JUDGED.replace("${judgedStart}", start)
                assert instances(judged) == changed(UNDECLARED_LOGINS, removed=[BACKLOG, BEFORE_START]), instances(judged)
                got = instances(judged.replace(clause.replace("${judgedStart}", start), ""))
                assert got == changed(UNDECLARED_LOGINS), f"mutant startIgnored read {got}"
                print("mutant startIgnored rejected: it returns the logins before the start", flush=True)

            with subtest("each SshLoginWithUndeclaredKey mutant changes the answer by the rows its condition decides"):
                in_set = ", ".join(f"'{' '.join(row)}'" for row in DECLARED)
                for name, old, new, removed, added in [
                    ("windowOnTs", "WHERE received_at >= now()", "WHERE ts >= now()", [BACKLOG], []),
                    ("noWindow", " WHERE received_at >= now() - INTERVAL '12 hours'", "", [],
                     [["alpha", "root", "ED25519", "SHA256:fx-aged", "publickey"], ["pyrite", "cameron", "RSA", "SHA256:fx-pyrite", "publickey"]]),
                    ("notIn", "OR d.host IS NULL)",
                     f"OR (l.host || ' ' || l.account || ' ' || l.key_type || ' ' || l.fingerprint) NOT IN ({in_set}))",
                     [NULL_FINGERPRINT], []),
                    ("exemptionEveryAccount", "l.host = 'magnetite' AND l.account = 'gitea'", "l.host = 'magnetite'",
                     [["magnetite", "root", "ED25519", "SHA256:fx-magnetite-root", "publickey"]], []),
                    ("exemptionEveryMethod", " AND l.method = 'publickey', false)", ", false)",
                     [["magnetite", "gitea", None, None, "password"]], []),
                    ("keyTypeUnmatched", " AND d.key_type = l.key_type", "", [["alpha", "cameron", "RSA", "SHA256:fx-declared-a", "publickey"]], []),
                    ("accountUnmatched", " AND d.account = l.account", "", [["alpha", "crs58", "ED25519", "SHA256:fx-declared-a", "publickey"]], []),
                    ("hostUnmatched", "ON d.host = l.host AND ", "ON ", [["gamma", "cameron", "ED25519", "SHA256:fx-declared-a", "publickey"]], []),
                    ("fingerprintUnmatched", " AND d.fingerprint = l.fingerprint", "", [UNDECLARED, NULL_FINGERPRINT, ATTACH_KEY_LOGIN], []),
                    ("methodUnjudged", "(coalesce(l.method, ''') <> 'publickey' OR d.host IS NULL)", "(d.host IS NULL)",
                     [["alpha", "cameron", "ED25519", "SHA256:fx-declared-a", "hostbased"]], []),
                ]:
                    assert old in LOGIN, f"mutant {name} found nothing to replace"
                    got = instances(LOGIN.replace(old, new))
                    assert got != changed(UNDECLARED_LOGINS), f"mutant {name} left the answer {got}"
                    assert got == changed(UNDECLARED_LOGINS, removed, added), f"mutant {name} changed other rows: {got}"
                    print(f"mutant {name} rejected: removed {removed}, added {added}", flush=True)

            ATTACH = json.loads(${builtins.toJSON (builtins.toJSON attachRule.expr)})
            assert ${builtins.toJSON attachRule.database} == "devloop", "TernAttachWithUndeclaredKey is not on devloop"
            ATTACH_KEY = ["alpha", "cameron", "SHA256:fx-undeclared", "tern"]
            ATTACH_ROOT = ["alpha", "root", "SHA256:fx-attach", "tern"]
            ATTACH_HOST = ["cinnabar", "cameron", "SHA256:fx-attach", "tern"]
            ATTACH_BACKLOG = ["pyrite", "cameron", "SHA256:fx-declared-b", "tern"]
            ATTACH_UNPARSED = ["alpha", None, None, "tern-unparsed"]
            UNDECLARED_ATTACHES = [ATTACH_KEY, ATTACH_ROOT, ATTACH_HOST, ATTACH_BACKLOG, ATTACH_UNPARSED]


            def attaches(query):
                return sorted((row[:4] for row in rows(query)), key=by_text)


            with subtest("TernAttachWithUndeclaredKey returns exactly the attaches the declared set does not allow"):
                answer = rows(ATTACH)
                print(f"TernAttachWithUndeclaredKey: {answer}", flush=True)
                assert attaches(ATTACH) == changed(UNDECLARED_ATTACHES), answer
                assert all(row[4].startswith("1 attach, first ") for row in answer), answer

            with subtest("TernAttachWithUndeclaredKey with no declared key returns every attach"):
                declared = ${builtins.toJSON loginArgs.declaredAttaches}
                assert ATTACH.count(declared) == 1, "the declared attaches are not where the case expects them"
                got = attaches(ATTACH.replace(declared, "(''', ''', ''', ''', false, false)"))
                every = [["alpha", "cameron", "SHA256:fx-attach", "tern"], ["alpha", "cameron", "SHA256:fx-declared-a", "tern"]]
                assert got == changed(UNDECLARED_ATTACHES, added=every), got

            with subtest("each TernAttachWithUndeclaredKey mutant changes the answer by the rows its condition decides"):
                for name, old, new, removed, added in [
                    ("attachWindowOnTs", "WHERE received_at >= now()", "WHERE ts >= now()", [ATTACH_BACKLOG], []),
                    ("attachNoWindow", " WHERE received_at >= now() - INTERVAL '12 hours'", "", [], [["alpha", "cameron", "SHA256:fx-attach-aged", "tern"]]),
                    ("attachHostUnmatched", "ON d.host = l.host AND ", "ON ", [ATTACH_HOST], []),
                    ("attachAccountUnmatched", " AND d.account = l.account", "", [ATTACH_ROOT], []),
                    ("attachFingerprintUnmatched", " AND d.fingerprint = l.fingerprint", "", [ATTACH_KEY], []),
                    ("attachUnparsedUnjudged", "(l.method <> 'tern' OR d.host IS NULL)", "(l.method = 'tern' AND d.host IS NULL)", [ATTACH_UNPARSED], []),
                ]:
                    assert old in ATTACH, f"mutant {name} found nothing to replace"
                    got = attaches(ATTACH.replace(old, new))
                    assert got == changed(UNDECLARED_ATTACHES, removed, added), f"mutant {name} read {got}"
                    print(f"mutant {name} rejected: removed {removed}, added {added}", flush=True)

            with subtest("the sshd rules without their method filter judge Tern's attaches"):
                old = " AND coalesce(l.method, ''') NOT IN ('tern', 'tern-unparsed')"
                assert LOGIN.count(old) == 1, "mutant loginTernJudged found nothing to replace"
                got = instances(LOGIN.replace(old, ""))
                assert ["alpha", "cameron", None, "SHA256:fx-attach", "tern"] in got, f"mutant loginTernJudged read {got}"
                print("mutant loginTernJudged rejected: it returns Tern's attaches", flush=True)

            fleet_sql(
                "CREATE TABLE IF NOT EXISTS system_memory_usage_bytes (host_name STRING, state STRING, greptime_value DOUBLE, "
                "greptime_timestamp TIMESTAMP(3) TIME INDEX, PRIMARY KEY (host_name, state))"
            )
            fleet_sql(
                'INSERT INTO "system_memory_usage_bytes" ("host_name", "state", "greptime_value", "greptime_timestamp") VALUES '
                + ", ".join(
                    f"('{host}', 'used', 1.0, '{at(ago)}')"
                    for host, ago in (
                        ("magnetite", 60), ("pyrite", 120), ("cinnabar", 2 * HOUR), ("argentum", 60),
                        ("rosegold", 25 * HOUR), ("galena", 25 * HOUR),
                    )
                )
            )
            SILENT_HOSTS = [["cinnabar"], ["pyrite"]]


            def silent(query):
                return sorted(row[:1] for row in rows(query))


            with subtest("SshLoginRecordSilent returns the collecting NixOS hosts with host memory and no login row in 24 h"):
                answer = rows(SILENT)
                print(f"SshLoginRecordSilent: {answer}", flush=True)
                assert silent(SILENT) == SILENT_HOSTS, answer
                assert all(row[1].startswith("host memory last reported ") for row in answer), answer

            with subtest("each SshLoginRecordSilent mutant changes the answer by the host its condition decides"):
                for name, old, new, expected in [
                    ("loginWindowDropped", " WHERE received_at >= now() - INTERVAL '24 hours' AND ", " WHERE ", [["cinnabar"]]),
                    ("attachesCounted", " AND coalesce(CAST(method AS STRING), ''') NOT IN ('tern', 'tern-unparsed')", "", []),
                    ("memoryWindowDropped", " AND greptime_timestamp >= now() - INTERVAL '24 hours'", "", [["cinnabar"], ["galena"], ["pyrite"]]),
                    ("darwinHostsListed", "WHERE host_name IN (", "WHERE host_name IN ('argentum', 'rosegold', ", [["argentum"], ["cinnabar"], ["pyrite"]]),
                    ("loginsIgnored", "WHERE r.host IS NULL", "WHERE true", [["cinnabar"], ["magnetite"], ["pyrite"]]),
                ]:
                    assert old in SILENT, f"mutant {name} found nothing to replace"
                    got = silent(SILENT.replace(old, new))
                    assert got == expected, f"mutant {name} read {got}"
                    print(f"mutant {name} rejected: it returns {got}", flush=True)

            SECRET_RULES = json.loads(${builtins.toJSON (builtins.toJSON (secretRulesOver secretEnds))})
            NO_SECRET_RULES = json.loads(${builtins.toJSON (builtins.toJSON (secretRulesOver { }))})


            def ask(query, fail="--fail-with-body"):
                """The series of an instant query, as the evaluator asks it; with fail empty the store's answer as text."""
                cmd = [
                    "curl", "-sS", *([fail] if fail else []), "-u", f"regulator:{PASSWORDS['regulator']}",
                    "--header", "x-greptime-db-name: fleet", "--get", "--data-urlencode", f"query={query}",
                    "http://127.0.0.1:4000/v1/prometheus/api/v1/query",
                ]
                text = store.succeed(shlex.join(cmd))
                if not fail:
                    return text
                answer = json.loads(text)
                assert answer["status"] == "success" and answer["data"]["resultType"] == "vector", answer
                return answer["data"]["result"]


            def prom(query):
                return sorted((r["metric"]["secret"], r["metric"]["ends"], float(r["value"][1])) for r in ask(query))


            with subtest("the secret end date rules return the secrets whose dates are within 14 days or have come"):
                PLANTED = {"2030-01-01": -2.5, "2030-01-02": 12.5, "2030-01-03": 14.5}


                def planted(query):
                    for date, days in PLANTED.items():
                        epoch = f"vector({int(datetime.datetime.fromisoformat(date + 'T00:00:00+00:00').timestamp())})"
                        assert epoch in query, f"{epoch} is not in {query}"
                        query = query.replace(epoch, f"vector({NOW + int(days * 86400)})")
                    return query


                soon = prom(planted(SECRET_RULES["SecretValueEndsSoon"]))
                ended = prom(planted(SECRET_RULES["SecretValueEnded"]))
                print(f"SecretValueEndsSoon: {soon}; SecretValueEnded: {ended}", flush=True)
                assert soon == [("sops:fx/in-13-days", "2030-01-02", 13.0), ("vars:fx-passed", "2030-01-01", -2.0)], soon
                assert ended == [("vars:fx-passed", "2030-01-01", 2.0)], ended
                for alert, query in NO_SECRET_RULES.items():
                    assert prom(query) == [], f"{alert} returns a series with no date registered"

            with subtest("alert_event keeps an episode's beginning beside the word that a person was told"):
                RECORDED = json.loads(${
                  builtins.toJSON (builtins.toJSON (self.lib.fleetAlertRules { inherit lib; }).recordedQuery)
                })
                began, second_later = at(300), at(299)
                for rule, instance, told_at in (("Kept", "'host_name=alpha'", second_later), ("Replaced", "NULL", began)):
                    for state, ts in (("fired", began), ("told", told_at)):
                        sql(
                            "admin",
                            'INSERT INTO "alert_event" ("rule", "instance", "severity", "state", "fired_at", "audience", "told_person_at", "ts") '
                            f"VALUES ('{rule}', {instance}, 'warning', '{state}', '{began}', 'person', '{began}', '{ts}')",
                        )
                got = rows('SELECT "rule", "state" FROM "alert_event" WHERE "rule" IN (\'Kept\', \'Replaced\') ORDER BY "rule", "ts"')
                assert got == [["Kept", "fired"], ["Kept", "told"], ["Replaced", "told"]], got
                sql(
                    "admin",
                    f'INSERT INTO "alert_event" ("rule", "severity", "state", "ts") VALUES (\'Unlabelled\', \'warning\', \'fired\', \'{began}\')',
                )
                got = [row for row in rows(RECORDED) if row[0] in ("Kept", "Replaced", "Unlabelled")]
                assert sorted(got) == [["Kept", "host_name=alpha", int(NOW - 300)], ["Unlabelled", "", int(NOW - 300)]], got

            with subtest("the list of alerts for agents has the open ones and those that ended in the last day"):
                AGENT_ALERTS = ${builtins.toJSON (builtins.readFile ../nixos/fleet-alert/agent-alerts.sql)}
                day = 86400
                for rule, audience, state, fired, told, ago in (
                    ("Open", "agents", "fired", 2 * day, None, 2 * day),
                    ("Open", "agents", "told", 2 * day, day, day),
                    ("Back", "agents", "fired", 3000, None, 3000),
                    ("Back", "agents", "resolved", 3000, None, 2000),
                    ("Back", "agents", "fired", 3000, None, 1000),
                    ("Ended", "agents", "fired", 7000, None, 7000),
                    ("Ended", "agents", "resolved", 7000, None, 6000),
                    ("Long over", "agents", "fired", 4 * day, None, 4 * day),
                    ("Long over", "agents", "resolved", 4 * day, None, 3 * day),
                    ("Person", "person", "fired", 500, None, 500),
                ):
                    sql(
                        "admin",
                        'INSERT INTO "alert_event" ("rule", "instance", "severity", "state", "fired_at", "audience", "told_person_at", "ts") '
                        f"VALUES ('{rule}', 'host_name=alpha', 'warning', '{state}', '{at(fired)}', '{audience}', "
                        + ("NULL" if told is None else f"'{at(told)}'")
                        + f", '{at(ago)}')",
                    )
                got = [(row[0], row[1], row[5] is not None, row[6] is not None) for row in rows(AGENT_ALERTS)]
                assert got == [("open", "Open", True, False), ("open", "Back", False, False), ("ended", "Ended", False, True)], got

            with subtest("LaunchdJobFailed is answered before any Mac has told when it was activated"):
                JOB_FAILED = json.loads(${
                  builtins.toJSON (
                    builtins.toJSON (ruleIn "LaunchdJobFailed" (self.lib.fleetAlertRules { inherit lib; }).rules).expr
                  )
                })
                JOB = "org.nixos.nix-daemon"
                for table, more in (("last_exit_code", ""), ("runs_total", ""), ("state", ", launchd_state")):
                    columns = "host_name, launchd_label" + more
                    fields = ", ".join(f"{name} STRING" for name in columns.split(", "))
                    sql(
                        "admin",
                        f"CREATE TABLE launchd_job_{table} ({fields}, greptime_value DOUBLE, "
                        f"greptime_timestamp TIMESTAMP(3) TIME INDEX, PRIMARY KEY ({columns}))",
                        "fleet",
                    )
                # Launched again 10 min ago after an abnormal exit; one runs since.
                samples = {"last_exit_code": [], "runs_total": [], "state": []}
                for host, runs_now in (("fx-restarted", 1), ("fx-down", 0)):
                    for minutes in range(20, -1, -1):
                        after = minutes <= 10
                        for table, labels, value in (
                            ("last_exit_code", f"'{host}', '{JOB}'", -1 if after else 0),
                            ("runs_total", f"'{host}', '{JOB}'", 2 if after else 1),
                            ("state", f"'{host}', '{JOB}', 'running'", runs_now if after else 1),
                        ):
                            samples[table].append(f"({labels}, {value}, '{at(minutes * 60)}')")
                for table, rows_ in samples.items():
                    sql("admin", f"INSERT INTO launchd_job_{table} VALUES " + ", ".join(rows_), "fleet")

                def failed_jobs(query):
                    return [r["metric"]["host_name"] for r in ask(query)]

                assert sorted(failed_jobs(JOB_FAILED)) == ["fx-down", "fx-restarted"], failed_jobs(JOB_FAILED)
                fallback = " or max by (host_name) (launchd_job_state) * 0"
                assert fallback in JOB_FAILED, "mutant noFallback found nothing to replace"
                refused = ask(JOB_FAILED.replace(fallback, ""), "")
                assert "different column sets" in refused, refused
                print(f"mutant noFallback rejected: {refused}", flush=True)
                sql(
                    "admin",
                    "CREATE TABLE vanixiets_activation_timestamp_seconds (host_name STRING, greptime_value DOUBLE, "
                    "greptime_timestamp TIMESTAMP(3) TIME INDEX, PRIMARY KEY (host_name))",
                    "fleet",
                )
                for host in ("fx-restarted", "fx-down"):
                    sql(
                        "admin",
                        f"INSERT INTO vanixiets_activation_timestamp_seconds SELECT '{host}', date_part('epoch', now()) - 660, now()",
                        "fleet",
                    )
                assert failed_jobs(JOB_FAILED) == ["fx-down"], failed_jobs(JOB_FAILED)

            with subtest("NixStoreStillFull is answered with and without the clean-up's series, and has its disk to itself"):
                DISK = json.loads(${
                  builtins.toJSON (
                    builtins.toJSON (
                      let
                        inherit (self.lib.fleetAlertRules { inherit lib; }) rules;
                      in
                      {
                        store = removeAttrs (ruleIn "NixStoreStillFull" rules) [ "say" ];
                        filling = (ruleIn "FilesystemFillingWarn" rules).expr;
                      }
                    )
                  )
                })
                fleet_sql(
                    "CREATE TABLE system_filesystem_usage_bytes (host_name STRING, mountpoint STRING, state STRING, greptime_value DOUBLE, "
                    "greptime_timestamp TIMESTAMP(3) TIME INDEX, PRIMARY KEY (host_name, mountpoint, state))"
                )
                for host in ("magnetite", "pyrite"):
                    for state, bytes_ in (("used", 86), ("free", 14)):
                        fleet_sql(f"INSERT INTO system_filesystem_usage_bytes VALUES ('{host}', '/nix', '{state}', {bytes_}, now())")

                def hosts_and_values(query):
                    return [(r["metric"].get("host_name"), float(r["value"][1])) for r in ask(query)]

                assert hosts_and_values(DISK["filling"]) == [("pyrite", 0.86)], ask(DISK["filling"])
                assert hosts_and_values(DISK["store"]["expr"]) == [("magnetite", 0.86)]
                assert hosts_and_values(DISK["store"]["goesOn"]) == [("magnetite", 0.86)]
                assert hosts_and_values(DISK["store"]["fireNow"]) == [("magnetite", 0.0)]
                assert {name for name, query in DISK["store"]["facts"].items() if ask(query)} == {"disk_free"}
                for name, label in (("result", "result"), ("last_end_timestamp_seconds", None)):
                    more = f', "{label}" STRING' if label else ""
                    keys = f'host_name, "{label}"' if label else "host_name"
                    fleet_sql(
                        f"CREATE TABLE vanixiets_nix_store_relief_{name} (host_name STRING{more}, greptime_value DOUBLE, "
                        f"greptime_timestamp TIMESTAMP(3) TIME INDEX, PRIMARY KEY ({keys}))"
                    )
                fleet_sql("INSERT INTO vanixiets_nix_store_relief_last_end_timestamp_seconds VALUES ('magnetite', 1798000000, now())")
                fleet_sql("INSERT INTO vanixiets_nix_store_relief_result VALUES ('magnetite', 'failed', 1, now()), ('magnetite', 'helped', 0, now())")
                assert hosts_and_values(DISK["store"]["fireNow"]) == [("magnetite", 1798000000.0)]

            SQL_RULES = json.loads(${builtins.toJSON (builtins.toJSON sqlRules)})

            ${builtins.readFile ./alert-rule-sql/ironstar.py}

            with subtest("GROUP BY with ORDER BY on a leading primary key column returns no partial groups"):
                # Insert several 1,024-row read batches, because GreptimeDB
                # distributes batches, not rows, across partitions.
                for start in range(0, 4000, 1000):
                    sql(
                        "admin",
                        'INSERT INTO "login_event" ("host", "pid", "received_at", "ts") VALUES '
                        + ", ".join(f"('fx-many', {pid}, '{at(3 * DAY)}', '{at(3 * DAY)}')" for pid in range(start, start + 1000)),
                    )
                counts = Counter(host for [host] in rows("SELECT host FROM login_event"))
                assert counts["fx-many"] == 4000 and len(counts) > 1, counts
                whole = sorted([host, count] for host, count in counts.items())
                # A single partition, the store module's setting, cannot split a
                # group, so override it for this query.
                query = "SELECT host, count(*) FROM login_event GROUP BY host ORDER BY host"
                grouped = rows(query, partitions=4)
                assert grouped == whole, f"the store returned {grouped}, not {whole}"
                plan = "\n".join(row[-1] for row in rows("EXPLAIN ANALYZE " + query, partitions=4))
                assert re.search(r"partitioning=Hash\(.*\], 4\)", plan), f"the query did not run in four partitions:\n{plan}"

            def behind_build(build, host, commit, output, hours_ago, project="cameronraysmith/vanixiets", prefix=""):
                """One host's machine check in a landed build on a merge-queue batch branch."""
                sql(
                    "admin",
                    'INSERT INTO "ci_build" ("build_id", "created_at", "started_at", "finished_at", "status", "branch", "project", "commit_sha") VALUES '
                    f"({build}, '{at(hours_ago * HOUR)}', '{at(hours_ago * HOUR)}', '{at(hours_ago * HOUR)}', 'succeeded', "
                    f"'gitea-mq/batch/{build}', '{project}', '{commit * 40}')",
                )
                sql(
                    "admin",
                    'INSERT INTO "ci_attribute" ("build_id", "attr", "status", "outputs_out", "finished_at", "commit_sha", "branch", "project") VALUES '
                    f"({build}, 'checks.x86_64-linux.{prefix}nixos-{host}', 'succeeded', '/nix/store/{output}', '{at(hours_ago * HOUR)}', "
                    f"'{commit * 40}', 'gitea-mq/batch/{build}', '{project}')",
                )


            with subtest("ConvergenceBehind says so when the store has no build of its target"):
                RECORD.clear()
                # The older release has a build of every host, which each runs.
                for number, host in enumerate(${builtins.toJSON behindFixture.enrolled}):
                    behind_build(7000 + number, host, "8", f"eight-{host}", 60)
                    line(host, 50, "activation", closure=f"/nix/store/eight-{host}")
                line("fb-converged", 40, "converged", commit="9" * 40, closure="/nix/store/nine")
                line("fb-later", 40, "converged", commit="a" * 40, closure="/nix/store/ten")
                line("fb-left", 40, "converged", commit="9" * 40, closure="/nix/store/nine")
                line("fb-left", 30, "activation", closure="/nix/store/eight-fb-left")
                line("fb-earlier", 40, "converged", commit="8" * 40, closure="/nix/store/eight-fb-earlier")
                # Its comin follows a branch nobody moves: it took the older
                # release as every host did, and the newer one is on `deploy`
                # for longer than the holding time.
                line("fb-stranded", 49, "converged", commit="8" * 40, closure="/nix/store/eight-fb-stranded")
                behind_build(7101, "fb-stranded", "9", "nine-fb-stranded", 49)
                line("fb-held-under", 5, "hold", commit="8" * 40, hold="b-under", until=20, by="sess-m")
                line("fb-held-under", 3, "hold", commit="8" * 40, hold="b-over", until=20, by="sess-n")
                line("fb-held-under", 2, "release", release="b-over", by="sess-n")
                line("fb-waiting", 40, "waiting", commit="9" * 40, waiting="needs-push")
                # A push deploy, its hold released, moved it from the older
                # release's system, which the newer release has too.
                line("fb-pushed", 49.8, "converged", commit="8" * 40, closure="/nix/store/eight-fb-pushed")
                line("fb-pushed", 49.6, "hold", commit="7" * 40, closure="/nix/store/pushed", hold="b-pushed", until=20, by="sess-p")
                line("fb-pushed", 49.5, "activation", closure="/nix/store/pushed")
                line("fb-pushed", 49.4, "release", release="b-pushed", by="sess-p")
                behind_build(7100, "fb-pushed", "9", "eight-fb-pushed", 49)
                # Activated by hand 2 h ago, each hold released at once.
                for host, commit, session in (
                    ("fb-hand", "a", "activate"),
                    ("fb-hand-landed", "c", "activate"),
                    ("fb-hand-before", "b", "activate"),
                    ("fb-hand-older", "8", "activate"),
                    ("fb-hand-left", "9", "activate"),
                    ("fb-hand-other", "9", "hand"),
                ):
                    line(host, 2.2, "hold", commit=commit * 40, closure=f"/nix/store/{host}", hold=f"b-{host}", until=22, by="ada", session=session)
                    line(host, 2.1, "activation", closure=f"/nix/store/{host}")
                    line(host, 2, "release", release=f"b-{host}", by="ada")
                line("fb-hand-left", 1, "activation", closure="/nix/store/eight-fb-hand-left")
                # Neither is a release: one came to main before the target, one after.
                sql(
                    "admin",
                    'INSERT INTO "main_event" ("project", "kind", "commit_sha", "pushed_at", "status", "ts") VALUES '
                    + ", ".join(
                        f"('cameronraysmith/vanixiets', 'judged', '{commit * 40}', '{at(pushed * HOUR)}', 'succeeded', '{at(pushed * HOUR)}')"
                        for commit, pushed in (("8", 60), ("b", 50), ("9", 49), ("c", 3))
                    ),
                )
                sql(
                    "admin",
                    'INSERT INTO "deploy_record" ("host", "kind", "closure", "commit", "hold", "release", "until", "waiting", "by", "session", "ts") VALUES '
                    + ", ".join(RECORD),
                )
                sql("admin", 'DELETE FROM "release"')
                release(1, "8", 59)
                release(2, "9", 48)
                release(3, "a", 1)
                behind = [
                    [
                        host,
                        f"it runs /nix/store/eight-{host}; it should run main {'9' * 12} or newer, released 48.0 h ago; "
                        "no build of that version for this server is on record, so it may run it already",
                    ]
                    for host in ("fb-earlier", "fb-hand-left", "fb-left", "fb-old")
                ] + [
                    [
                        host,
                        f"it runs /nix/store/{host}; it should run main {'9' * 12} or newer, released 48.0 h ago; "
                        "no build of that version for this server is on record, so it may run it already",
                    ]
                    for host in ("fb-hand-before", "fb-hand-older", "fb-hand-other")
                ] + [
                    [host, f"it runs /nix/store/{system}; it should run main {'9' * 12} or newer, released 48.0 h ago"]
                    for host, system in (("fb-pushed", "pushed"), ("fb-stranded", "eight-fb-stranded"))
                ]
                behind.sort()
                got = sorted(rows(BEHIND))
                print(f"ConvergenceBehind: {got}", flush=True)
                assert got == behind, got
                assert rows(BEHIND_NOBODY) == [], "it fires with nothing enrolled"
                for name, old, new in [
                    (
                        "behindOlderBuilt",
                        "FROM cutoff AS k JOIN releases AS r ON r.released <= k.cut",
                        'FROM cutoff AS k JOIN releases AS r ON r.released <= k.cut JOIN builds AS b ON b.attr = k.attr AND b.commit_sha = r."commit"',
                    ),
                    ("behindNewestHoldOnly", *NEWEST_HOLD_ONLY),
                    ("behindConvergedSystem", "d.kind IN ('activation', 'converged')", "d.kind = 'converged'"),
                    ("behindUnsaid", "WHEN tb.built IS NULL THEN", "WHEN false THEN"),
                    ("behindConvergedOnce", " AND c.closure = n.closure", ""),
                    ("behindAnyConverged", "g.position >= t.position", "g.position IS NOT NULL"),
                    ("behindTargetOnly", "g.position >= t.position", "g.position = t.position"),
                    ("behindHandUnread", """ OR (c.kind = 'hold' AND c."session" = 'activate')""", ""),
                    ("behindAnyHold", """ AND c."session" = 'activate'""", ""),
                    ("behindAnyPush", "g.at >= a.at", "g.at IS NOT NULL"),
                    ("behindReleasesOnly", "g.at >= a.at", "false"),
                ]:
                    rejects(name, BEHIND, old, new, lambda query: sorted(rows(query)), behind)

                # nixbot now builds another repository; the target release's
                # build is still the followed repository's.
                assert sorted(rows(BEHIND_SWITCHED)) == behind, "the switch alone changes the answer"
                behind_build(7200, "fb-stranded", "e", "eleven-fb-stranded", 3, "example/builder", "member-")
                # A check of that repository's own, which shares a host's name.
                behind_build(7201, "fb-pushed", "e", "pushed", 3, "example/builder")
                RECORD.clear()
                line("fb-stranded", 2, "activation", closure="/nix/store/eleven-fb-stranded")
                sql(
                    "admin",
                    'INSERT INTO "deploy_record" ("host", "kind", "closure", "commit", "hold", "release", "until", "waiting", "by", "session", "ts") VALUES '
                    + ", ".join(RECORD),
                )
                moved_on = [row for row in behind if row[0] != "fb-stranded"]
                got = sorted(rows(BEHIND_SWITCHED))
                assert got == moved_on, got
                assert [row[0] for row in sorted(rows(BEHIND))] == [row[0] for row in behind], "the followed repository's builds alone know the new system"
                for name, old, new in (
                    ("behindPrefixDropped", "'checks.x86_64-linux.member-", "'checks.x86_64-linux."),
                    ("behindStoredName", "replace(CAST(attr AS STRING), '.member-', '.')", "CAST(attr AS STRING)"),
                    ("behindBuilderUnread", "IN ('cameronraysmith/vanixiets', 'example/builder')", "IN ('cameronraysmith/vanixiets')"),
                    ("behindFollowedUnread", "IN ('cameronraysmith/vanixiets', 'example/builder')", "IN ('example/builder')"),
                ):
                    rejects(name, BEHIND_SWITCHED, old, new, lambda query: sorted(rows(query)), moved_on)
                got = sorted(rows(BEHIND_MOVED))
                assert got == moved_on, got
                assert sorted(rows(BEHIND_FORGOTTEN)) != moved_on, "mutant behindFormerForgotten accepted"
                print("mutant behindFormerForgotten rejected", flush=True)
                # The cases below read these tables with rows of their own.
                sql("admin", """DELETE FROM "deploy_record" WHERE "host" LIKE 'fb-%'""")
                sql("admin", 'DELETE FROM "main_event"')

            # Rows that reach every join of the rules no case above runs.
            release(5, "a", 90)
            sql(
                "admin",
                'INSERT INTO "ci_build" ("build_id", "created_at", "started_at", "finished_at", "status", "branch", "project", "commit_sha") VALUES '
                f"(5000, '{at(101 * HOUR)}', '{at(101 * HOUR)}', '{at(100 * HOUR)}', 'succeeded', 'main', 'cameronraysmith/vanixiets', '{COMMIT['a']}')",
            )
            sql(
                "admin",
                'INSERT INTO "ci_attribute" ("build_id", "attr", "status", "outputs_out", "started_at", "finished_at", "commit_sha", '
                '"branch", "project") VALUES '
                + ", ".join(
                    f"(5000, 'checks.x86_64-linux.nixos-{host}', 'succeeded', '/nix/store/new-{host}', '{at(100 * HOUR + 60)}', "
                    f"'{at(100 * HOUR)}', '{COMMIT['a']}', 'main', 'cameronraysmith/vanixiets')"
                    for host in HOSTS
                ),
            )
            sql(
                "admin",
                'INSERT INTO "ci_build" ("build_id", "created_at", "started_at", "finished_at", "status", "pr_number") VALUES '
                f"(1, '{at(2 * HOUR)}', '{at(2 * HOUR)}', '{at(HOUR)}', 'failed', 1)",
            )
            sql(
                "admin",
                'INSERT INTO "eval_run" ("build_id", "evaluator", "exit_status", "ts") VALUES '
                f"(1, 'iets', 1, '{at(2 * HOUR)}')",
            )
            sql(
                "admin",
                'INSERT INTO "runtime_test_result" ("host", "test", "class", "limit_s", "outcome", "script_ms", "finished_at") VALUES '
                f"('pyrite', 'fx-test', 'small', 60, 'passed', 1000, '{at(HOUR)}')",
            )

            DEAF = json.loads(${builtins.toJSON (builtins.toJSON deafRule.expr)})
            assert ${builtins.toJSON deafRule.database} == "devloop", "MergeQueueDeaf is not on devloop"
            DELIVERIES = "${self.lib.queueDeliveryProbe.seriesName}"
            fleet_sql(
                f"CREATE TABLE IF NOT EXISTS {DELIVERIES} (host_name STRING, greptime_value DOUBLE, "
                "greptime_timestamp TIMESTAMP TIME INDEX, PRIMARY KEY (host_name))"
            )


            def delivered(seconds_ago, read_ago=60):
                """The probe's newest reading: the last delivery that long ago, or never."""
                fleet_sql(f"DELETE FROM {DELIVERIES}")
                value = 0 if seconds_ago is None else NOW - seconds_ago
                fleet_sql(f"INSERT INTO {DELIVERIES} (host_name, greptime_value, greptime_timestamp) VALUES ('magnetite', {value}, '{at(read_ago)}')")


            with subtest("MergeQueueDeaf returns the builds finished since the last delivery once two lie 10 min apart"):
                sql(
                    "admin",
                    'INSERT INTO "ci_build" ("build_id", "created_at", "started_at", "finished_at", "status", "project") VALUES '
                    + ", ".join(
                        f"({build}, '{at(ago + 60)}', '{at(ago + 60)}', '{at(ago)}', 'succeeded', '{project}')"
                        for build, ago, project in (
                            (9001, 3 * HOUR, "cameronraysmith/vanixiets"),
                            (9002, 3 * HOUR - 300, "cameronraysmith/vanixiets"),
                            (9003, 2 * HOUR, "sciexp/orbifold"),
                            (9004, HOUR, "sciexp/ironstar"),
                        )
                    ),
                )
                three = [["magnetite", "3 builds finished since the last accepted delivery"]]
                delivered(4 * HOUR)
                got = rows(DEAF)
                print(f"MergeQueueDeaf: {got}", flush=True)
                assert got == three, got
                rejects("deafAnyDelivery", DEAF, "SELECT max(greptime_value)", "SELECT max(greptime_value) + 86400", rows, three)
                delivered(2.5 * HOUR)
                assert rows(DEAF) == [], rows(DEAF)
                rejects("deafOneBuild", DEAF, ">= 600", ">= 0", rows, [])
                rejects("deafAnyProject", DEAF, "project IN ('cameronraysmith/vanixiets', 'sciexp/orbifold') AND ", "", rows, [])
                delivered(4 * HOUR)
                rejects("deafVanixietsOnly", DEAF, ", 'sciexp/orbifold'", "", rows, three)
                delivered(HOUR)
                assert rows(DEAF) == [], rows(DEAF)
                delivered(None)
                assert len(rows(DEAF)) == 1, rows(DEAF)
                delivered(4 * HOUR, read_ago=HOUR)
                assert rows(DEAF) == [], rows(DEAF)
                rejects("deafOldReading", DEAF, " WHERE greptime_timestamp >= now() - INTERVAL '15 minutes'", "", rows, [])
                delivered(4 * HOUR)

            with subtest("MainRed and MainNotJudged judge main by its newest push with a verdict"):
                RED, UNJUDGED = (
                    next(rule["expr"] for rule in SQL_RULES if rule["alert"] == name) for name in ("MainRed", "MainNotJudged")
                )

                def main_moved(project, commit, pushed, verdict=None, judged=None, failed=0, failing=None, subject="fix: it"):
                    """A push so many hours ago, and its build's verdict so many hours ago."""
                    told = f"'{subject}', 'ada'" if subject else "NULL, NULL"
                    events = [f"('{project}', 'moved', '{commit * 40}', {told}, '{at(pushed * HOUR)}', NULL, NULL, NULL, NULL, NULL, '{at(pushed * HOUR)}')"]
                    if verdict:
                        assert judged is not None, "a verdict needs its time"
                        names = f"'{failing}'" if failing else "NULL"
                        events.append(
                            f"('{project}', 'judged', '{commit * 40}', {told}, '{at(pushed * HOUR)}', '{verdict}', 7, 80, {failed}, {names}, '{at(judged * HOUR)}')"
                        )
                    sql(
                        "admin",
                        'INSERT INTO "main_event" ("project", "kind", "commit_sha", "subject", "actor", "pushed_at", "status", "build_number", "checks", "failed", "failing", "ts") VALUES '
                        + ", ".join(events),
                    )

                # Red since the first of two, with an older red mended before.
                main_moved("m/red", "9", 20, "failed", 19, 1, "z")
                main_moved("m/red", "0", 10, "succeeded", 9)
                main_moved("m/red", "a", 6, "failed", 5, 2, "x, y")
                main_moved("m/red", "b", 4, "failed", 3, 7, "p, q, r, s, t")
                # Mended by a later push, and by running the build again.
                main_moved("m/mended", "a", 6, "failed", 5, 2, "x, y")
                main_moved("m/mended", "b", 4, "succeeded", 3)
                main_moved("m/rerun", "a", 6, "failed", 5, 2, "x, y")
                main_moved("m/rerun", "a", 6, "succeeded", 2)
                # The older push's build finishes last.
                main_moved("m/late", "a", 6, "succeeded", 1)
                main_moved("m/late", "b", 5, "failed", 4, 2, "x, y")
                # Red, and the next push waits for its result.
                main_moved("m/waits", "a", 6, "failed", 5, 0, None, None)
                main_moved("m/waits", "b", 3)
                main_moved("m/waits", "d", 2.5)
                main_moved("m/waits", "c", 1)
                # A push nobody judged, because a newer one was; and a young one.
                main_moved("m/passed-over", "a", 6)
                main_moved("m/passed-over", "b", 5, "succeeded", 4)
                main_moved("m/passed-over", "c", 1)

                READ = "cameronraysmith/vanixiets"

                OTHER = "sciexp/orbifold"

                def main_read(commit, *hours_ago, skip="false", project=READ):
                    """Readings of main's head at the forge."""
                    sql(
                        "admin",
                        'INSERT INTO "main_head" ("project", "commit_sha", "skip_ci", "ts") VALUES '
                        + ", ".join(f"('{project}', '{commit * 40}', {skip}, '{at(ago * HOUR)}')" for ago in hours_ago),
                    )

                def broken(project, since, commit, checks, by=' "fix: it", pushed by ada'):
                    return [
                        project,
                        f"main does not build since {minute(since * HOUR)}. Commit {commit * 12}{by}. {checks}. "
                        f"Details: https://nixbot.scientistexperience.net/repos/github/{project}/builds/7",
                    ]

                red = [
                    broken("m/late", 4, "b", "2 of 80 checks fail: x, y"),
                    broken("m/red", 5, "b", "7 of 80 checks fail: p, q, r, s, t and more"),
                    broken("m/waits", 5, "a", "nixbot could not work out its checks", ""),
                ]
                got = sorted(rows(RED))
                print(f"MainRed: {got}", flush=True)
                assert got == red, got
                unjudged = [[
                    "m/waits",
                    f"no result since {minute(3 * HOUR)}, when main was at {'b' * 12}. Its builds: https://nixbot.scientistexperience.net/repos/github/m/waits",
                ]]
                main_read("e", 0.1)
                main_read("e", 0.1, project=OTHER)
                main_moved(OTHER, "e", 0.3, "succeeded", 0.2)
                main_moved(READ, "e", 0.3, "succeeded", 0.2)
                got = rows(UNJUDGED)
                print(f"MainNotJudged: {got}", flush=True)
                assert got == unjudged, got
                for name, old, new in (
                    ("redNewestVerdict", "ORDER BY pushed_at DESC, ts DESC", "ORDER BY ts DESC"),
                    ("redFirstVerdict", "ORDER BY pushed_at DESC, ts DESC", "ORDER BY pushed_at DESC, ts"),
                    ("redOnceRed", "WHERE place = 1), green", "), green"),
                    ("redGreenToo", " WHERE n.status = 'failed'", ""),
                    ("redSinceEver", " AND (g.pushed_at IS NULL OR j.pushed_at > g.pushed_at)", ""),
                ):
                    rejects(name, RED, old, new, lambda query: sorted(rows(query)), red)
                for name, old, new in (
                    ("waitsNotAtAll", "INTERVAL '2 hours'", "INTERVAL '0 hours'"),
                    ("waitsForPassedOver", " AND (j.pushed_at IS NULL OR m.pushed_at > j.pushed_at)", ""),
                    ("waitsForNewest", "ORDER BY rank, since)", "ORDER BY rank, since DESC)"),
                ):
                    rejects(name, UNJUDGED, old, new, lambda query: sorted(rows(query)), unjudged)

            with subtest("MainNotJudged asks the forge for main, past nixbot"):

                def fresh(other=0.1):
                    for table in ("main_event", "main_head"):
                        sql("admin", f'DELETE FROM "{table}"')

                    # The other repository is read and judged throughout.
                    main_moved(OTHER, "e", 9, "succeeded", 8.5)
                    main_read("e", 8, other, project=OTHER)

                def silent(since, commit, project=READ):
                    return [[project, f"no result since {minute(since * HOUR)}, when main was at {commit * 12}. Its builds: https://nixbot.scientistexperience.net/repos/github/{project}"]]

                def unread(when):
                    return [[READ, f"main was not read from GitHub {when}. The merge queue reads it, and until it does again nobody asks whether the newest commit was judged"]]

                def says(want, *mutants):
                    got = sorted(rows(UNJUDGED))
                    print(f"MainNotJudged: {got}", flush=True)
                    assert got == want, (got, want)
                    for name, old, new in mutants:
                        rejects(name, UNJUDGED, old, new, lambda query: sorted(rows(query)), want)

                forge_forgotten = ("forgeForgotten", "WHERE NOT r.skip_ci AND", "WHERE false AND")
                # Judged, and read ever since.
                fresh()
                main_moved(READ, "a", 9, "succeeded", 8.5)
                main_read("a", 8, 5, 3, 0.1)
                says([], ("forgeJudgedToo", "AND (l.ts IS NULL OR r.ts > l.ts)", ""))
                # nixbot deaf: no row of a new head, first under two hours.
                fresh()
                main_moved(READ, "a", 9, "succeeded", 8.5)
                main_read("a", 8, 5, 3)
                main_read("b", 1.9, 0.2)
                says([], ("forgeAtOnce", "WHERE since < now() - INTERVAL '2 hours'", "WHERE true"))
                main_read("b", 2.1)
                says(silent(2.1, "b"), forge_forgotten)
                # Another head on top does not start the wait anew.
                main_read("c", 2.02, 0.05)
                says(silent(2.1, "b"), ("forgeNewestHead", "ORDER BY rank, since)", "ORDER BY rank, since DESC)"))
                # Nor does one that asks for no build.
                main_read("d", 0.02, skip="true")
                says(silent(2.1, "b"), ("forgeNewestReading", "SELECT r.project, r.commit_sha, r.ts FROM (", "SELECT r.project, r.commit_sha, max(r.ts) OVER (PARTITION BY r.project) FROM ("))
                # The newest is judged, by a build the older one never had.
                main_moved(READ, "c", 0.05, "failed", 0.01)
                says([])
                # A head that nixbot does not build is not awaited.
                fresh()
                main_moved(READ, "a", 9, "succeeded", 8.5)
                main_read("a", 4)
                main_read("d", 3, 0.1, skip="true")
                says([], ("forgeSkippedToo", "WHERE NOT r.skip_ci AND", "WHERE"))
                # The table of pushes is empty: every reading lacks a verdict.
                fresh()
                main_read("a", 5, 0.1)
                says(silent(5, "a"), forge_forgotten)
                # The forge does not answer, though the last head was judged.
                fresh()
                main_moved(READ, "a", 9, "succeeded", 8.5)
                main_read("a", 2.1)
                says(unread(f"since {minute(2.1 * HOUR)}"), ("forgeSilenceForgotten", "WHERE r.ts IS NULL OR r.ts <", "WHERE false AND r.ts <"))
                # Read again, at a commit still within its two hours: over.
                main_read("b", 0.1)
                says([])
                fresh()
                says(unread("in the last 7 days"), ("forgeNeverRead", "WHERE r.ts IS NULL OR r.ts <", "WHERE r.ts <"))
                # Both at once are one message, the missing verdict first.
                main_read("a", 3)
                says(silent(3, "a"), ("forgeReadingFirst", "ORDER BY rank, since)", "ORDER BY rank DESC, since)"))
                # Each repository is judged by its own commits: this one's
                # verdict on `e` is none for the other's.
                fresh(other=7)
                main_read("e", 2.5, 0.1)
                main_moved(READ, "a", 9, "succeeded", 8.5)
                main_read("b", 2.6, 0.05, project=OTHER)
                says(
                    silent(2.5, "e") + silent(2.6, "b", OTHER),
                    ("forgeAnyRepository", "JOIN (SELECT DISTINCT project, commit_sha FROM judged) AS j ON j.project = k.project AND", "JOIN (SELECT DISTINCT project, commit_sha FROM judged) AS j ON"),
                    ("forgeOneRepository", ", 'sciexp/orbifold')", ")"),
                )
                fresh()

            with subtest("MainStepFailed returns each step that fails after a green main"):
                STEP = next(rule["expr"] for rule in SQL_RULES if rule["alert"] == "MainStepFailed")

                def stepped(project, commit, pushed, step, status, ended):
                    sql(
                        "admin",
                        'INSERT INTO "main_event" ("project", "kind", "commit_sha", "step", "subject", "pushed_at", "status", "build_number", "ts") VALUES '
                        f"('{project}', 'stepped', '{commit * 40}', '{step}', 'fix: it', '{at(pushed * HOUR)}', '{status}', 7, '{at(ended * HOUR)}')",
                    )

                # One step of two fails, on two pushes in a row, after an
                # earlier failure that was mended.
                main_moved("s/twice", "9", 20, "succeeded", 19)
                stepped("s/twice", "9", 20, "publish", "failed", 18)
                main_moved("s/twice", "0", 10, "succeeded", 9)
                stepped("s/twice", "0", 10, "publish", "succeeded", 8)
                main_moved("s/twice", "a", 6, "succeeded", 5.5)
                stepped("s/twice", "a", 6, "publish", "failed", 5)
                main_moved("s/twice", "b", 4, "succeeded", 3.5)
                stepped("s/twice", "b", 4, "publish", "failed", 3)
                stepped("s/twice", "b", 4, "deploy", "succeeded", 2.9)
                # Green on a later push, though the older run ends last.
                main_moved("s/mended", "a", 6, "succeeded", 5.5)
                main_moved("s/mended", "b", 4, "succeeded", 3.5)
                stepped("s/mended", "b", 4, "publish", "succeeded", 3)
                stepped("s/mended", "a", 6, "publish", "failed", 1)
                # A later push without steps is no news.
                main_moved("s/no-news", "a", 6, "succeeded", 5.5)
                stepped("s/no-news", "a", 6, "publish", "failed", 5)
                main_moved("s/no-news", "b", 4, "succeeded", 3.5)
                # It fails while a newer main is red already.
                main_moved("s/red", "a", 6, "succeeded", 5.5)
                main_moved("s/red", "b", 5, "failed", 4, 1, "x")
                stepped("s/red", "a", 6, "publish", "failed", 3)
                # The same, and main is green again.
                main_moved("s/red-over", "a", 6, "succeeded", 5.5)
                main_moved("s/red-over", "b", 5, "failed", 4, 1, "x")
                stepped("s/red-over", "a", 6, "publish", "failed", 3)
                main_moved("s/red-over", "c", 2, "succeeded", 1)
                # It failed before main turned red, and once more since.
                main_moved("s/red-later", "a", 6, "succeeded", 5.5)
                stepped("s/red-later", "a", 6, "publish", "failed", 5)
                main_moved("s/red-later", "b", 4, "failed", 3, 1, "x")
                stepped("s/red-later", "a", 6, "publish", "failed", 2)

                def step_fails(project, commit, since):
                    return [
                        project, "publish",
                        f"main was built, but the step publish after it fails since {minute(since * HOUR)}. Commit {commit * 12} \"fix: it\". "
                        f"Details: https://nixbot.scientistexperience.net/repos/github/{project}/builds/7",
                    ]

                failing = [
                    step_fails("s/no-news", "a", 5),
                    step_fails("s/red-later", "a", 5),
                    step_fails("s/red-over", "a", 3),
                    step_fails("s/twice", "b", 5),
                ]
                got = sorted(rows(STEP))
                print(f"MainStepFailed: {got}", flush=True)
                assert got == failing, got
                assert [row[0] for row in sorted(rows(RED)) if row[0].startswith("s/")] == ["s/red", "s/red-later"]
                for name, old, new in (
                    ("stepNewestRun", "ORDER BY pushed_at DESC, ts DESC) AS place FROM main_event WHERE kind = 'stepped'", "ORDER BY ts DESC) AS place FROM main_event WHERE kind = 'stepped'"),
                    ("stepOnceFailed", "n.place = 1 AND ", ""),
                    ("stepSinceEver", " AND (g.pushed_at IS NULL OR s.pushed_at > g.pushed_at)", ""),
                    ("stepWhileRed", " WHERE q.project IS NULL", ""),
                    ("stepQuietForever", " AND j.place = 1 AND j.status = 'failed'", " AND j.place = 1"),
                    ("stepEndsWithRed", " WHERE j.ts <= f.at", ""),
                    ("stepAnyStep", "CAST(step AS STRING) ORDER BY", "'any' ORDER BY"),
                ):
                    rejects(name, STEP, old, new, lambda query: sorted(rows(query)), failing)

            with subtest("the rules about commit titles judge each day by itself and wait for a push that is not recorded"):
                LOW = next(rule["expr"] for rule in SQL_RULES if rule["alert"] == "CommitTitlesUnidiomatic")
                UNRECORDED = next(rule["expr"] for rule in SQL_RULES if rule["alert"] == "CommitTitleRecordSilent")
                NOON = NOW - NOW % (24 * HOUR) - 12 * HOUR
                TITLES: list[float] = []

                def landed(day, *scores, commit=None, version="one", on_main=True, received=HOUR):
                    """Commits of the day so many before yesterday, each with one of the scores."""
                    values = []
                    for score in scores:
                        TITLES.append(score)
                        values.append(
                            f"('root', '{commit or len(TITLES)}', {score}, 'typesafe/jev-1.14', '{version}', {str(on_main).lower()}, "
                            f"'{at(received)}', '{at(NOW - NOON + day * 24 * HOUR)}')"
                        )
                    sql(
                        "admin",
                        'INSERT INTO "commit_title" ("project", "commit", "score", "model", "rule_version", "landed", "received_at", "ts") VALUES '
                        + ", ".join(values),
                    )

                def day_of(days):
                    return datetime.datetime.fromtimestamp(NOON - days * 24 * HOUR, datetime.timezone.utc).strftime("%Y-%m-%d")

                def pushed(days_ago, project="sciexp/orbifold"):
                    sql(
                        "admin",
                        'INSERT INTO "main_event" ("project", "kind", "commit_sha", "pushed_at", "ts") VALUES '
                        f"('{project}', 'moved', '{days_ago}', '{at(days_ago * 24 * HOUR)}', '{at(days_ago * 24 * HOUR)}')",
                    )

                sql("admin", """DELETE FROM "main_event" WHERE "project" = 'sciexp/orbifold'""")
                assert rows(LOW) == [] and rows(UNRECORDED) == []
                pushed(3)
                pushed(2.5)
                pushed(1)
                pushed(4, "s/other")
                # No title was ever recorded, as before the job is installed.
                assert rows(UNRECORDED) == []
                # Yesterday: 11 of 50 are low, one of them by a later answer to
                # another question. One is at the bound by its later answer.
                landed(0, 1.0, 1.79, *[1.0] * 8, *[2.5] * 38)
                landed(0, 2.5, commit="twice", received=2 * HOUR)
                landed(0, 1.2, commit="twice", version="two")
                landed(0, 2.5, commit="bound", received=2 * HOUR)
                landed(0, 1.8, commit="bound", version="two")
                landed(0, *[0.5] * 5, on_main=False)
                # The day before: 10 of 50, which is not more than a fifth.
                landed(1, *[1.0] * 10, *[2.5] * 40)
                # A day that arrives late, as after days without a network.
                landed(6, *[0.5] * 50)
                # The rows of one day arrived long ago, and one is a backfill.
                landed(5, *[0.5] * 50, received=60 * HOUR)
                landed(20, *[0.5] * 50)
                low_days = [
                    [day_of(6), "50 of 50 commit titles score below 1.8"],
                    [day_of(0), "11 of 50 commit titles score below 1.8"],
                ]
                got = sorted(rows(LOW))
                print(f"CommitTitlesUnidiomatic: {got}", flush=True)
                assert got == low_days, got
                for name, old, new in (
                    ("titleAnyShare", "low * 5 > titles", "low > 0"),
                    ("titleManyMore", "titles >= 50", "titles >= 51"),
                    ("titleBoundIncluded", "score < 1.8", "score <= 1.8"),
                    ("titleEachVersion", " WHERE place = 1", ""),
                    ("titleFirstAnswer", "ORDER BY received_at DESC", "ORDER BY received_at"),
                    ("titleNotLanded", "landed AND ", ""),
                    ("titleByItsAge", "INTERVAL '14 days'", "INTERVAL '2 days'"),
                    ("titleBackfill", "INTERVAL '14 days'", "INTERVAL '30 days'"),
                    ("titleForGood", " AND arrived >= now() - INTERVAL '48 hours'", ""),
                ):
                    rejects(name, LOW, old, new, lambda query: sorted(rows(query)), low_days)
                # The rows arrived an hour ago, after every push.
                assert rows(UNRECORDED) == []
                rejects("titleOnceSilent", UNRECORDED, "AND pushed_at > (SELECT", "AND pushed_at < (SELECT", rows, [])
                # A few titles on a quiet day do not count.
                sql("admin", 'DELETE FROM "commit_title"')
                landed(0, *[0.5] * 49)
                assert rows(LOW) == []
                # The last row arrived between the two older pushes.
                sql("admin", 'DELETE FROM "commit_title"')
                landed(0, 0.5, received=66 * HOUR)
                pushed(2.6, "s/other")
                unrecorded = [["sciexp/orbifold", f"no commit title was recorded since the push to main on {minute(60 * HOUR)}"]]
                got = rows(UNRECORDED)
                print(f"CommitTitleRecordSilent: {got}", flush=True)
                assert got == unrecorded, got
                for name, old, new in (
                    ("titleWaitsLonger", "INTERVAL '2 days'", "INTERVAL '3 days'"),
                    ("titleAnyRepository", "WHERE CAST(project AS STRING) = 'sciexp/orbifold' AND", "WHERE"),
                    ("titleByCommitTime", "max(received_at)", "max(ts)"),
                ):
                    rejects(name, UNRECORDED, old, new, rows, unrecorded)
                sql("admin", """DELETE FROM "main_event" WHERE "project" = 'sciexp/orbifold' OR "commit_sha" = '2.6' OR "commit_sha" = '4'""")

            with subtest("the rules about scheduled steps tell a red one from a silent one"):
                CLOCK_RED = next(rule["expr"] for rule in SQL_RULES if rule["alert"] == "ScheduledStepFailed")
                CLOCK_SILENT = next(rule["expr"] for rule in SQL_RULES if rule["alert"] == "ScheduledStepSilent")
                RUNS = "Its runs: https://nixbot.scientistexperience.net/repos/github/"

                def ran(project, status, ended, schedule="hourly", step="compare"):
                    sql(
                        "admin",
                        'INSERT INTO "scheduled_run" ("project", "schedule", "step", "status", "ts") VALUES '
                        f"('{project}', '{schedule}', '{step}', '{status}', '{at(ended * HOUR)}')",
                    )

                def silent(project, said, hours=3, schedule="hourly", step="compare"):
                    return [
                        project, schedule, step,
                        f"the scheduled step {step} {said}; more than {hours} h without one is too long. {RUNS}{project}/effects?trigger=schedule",
                    ]

                def last(hours):
                    return f"last ended a run at {minute(hours * HOUR)}"

                # Nothing has run yet, so every awaited step is silent.
                got = sorted(rows(CLOCK_SILENT))
                assert [row[0] for row in got] == ["s/late", "s/moved", "s/never", "s/one", "s/renamed", "s/slow"], got
                assert rows(CLOCK_RED) == []

                # Red twice in a row, after an earlier failure that was mended.
                ran("s/one", "failed", 5)
                ran("s/one", "succeeded", 4)
                ran("s/one", "failed", 2)
                ran("s/one", "failed", 1)
                # The same names in a repository nobody lists, red and silent.
                ran("s/other", "failed", 50)
                # Red, then green.
                ran("s/mended", "failed", 2)
                ran("s/mended", "succeeded", 1)
                # An end that is neither.
                ran("s/stopped", "succeeded", 2)
                ran("s/stopped", "cancelled", 1)
                # One of two steps of a schedule, and one of two schedules.
                ran("s/pair", "failed", 2, step="a")
                ran("s/pair", "succeeded", 1, step="b")
                ran("s/pair", "succeeded", 1, schedule="nightly", step="a")
                ran("s/late", "succeeded", 9)
                ran("s/late", "succeeded", 4)
                ran("s/slow", "succeeded", 20, schedule="nightly")
                # It still runs, under another name.
                ran("s/renamed", "succeeded", 6)
                ran("s/renamed", "succeeded", 1, step="compare-all")
                # They ran only under another schedule, or another step.
                ran("s/moved", "succeeded", 1, schedule="nightly")
                ran("s/never", "succeeded", 1)

                def red(project, since, step="compare"):
                    return [
                        project, "hourly", step,
                        f"the scheduled step {step} fails since {minute(since * HOUR)}. {RUNS}{project}/effects?trigger=schedule",
                    ]

                reds = [red("s/one", 2), red("s/other", 50), red("s/pair", 2, "a")]
                silents = [
                    silent("s/late", last(4)),
                    silent("s/moved", "has never ended a run"),
                    silent("s/never", "has never ended a run", step="default.compare"),
                    silent("s/renamed", last(6)),
                ]
                for query, want in ((CLOCK_RED, reds), (CLOCK_SILENT, silents)):
                    got = sorted(rows(query))
                    print(f"scheduled steps: {got}", flush=True)
                    assert got == want, (got, want)
                for name, query, old, new, want in (
                    ("clockOnceRed", CLOCK_RED, "(g.ts IS NULL OR r.ts > g.ts)", "true", reds),
                    ("clockNeverGreen", CLOCK_RED, "g.ts IS NULL OR ", "", reds),
                    ("clockLastRed", CLOCK_RED, "min(r.ts)", "max(r.ts)", reds),
                    ("clockAnyStep", CLOCK_RED, " AND g.step = r.step", "", reds),
                    ("clockAnySchedule", CLOCK_RED, " AND g.schedule = r.schedule", "", reds),
                    ("clockAnyRepository", CLOCK_RED, "g.project = r.project AND ", "", reds),
                    ("clockGreenToo", CLOCK_RED, "r.status = 'failed' AND ", "", reds),
                    ("silentNeverRan", CLOCK_SILENT, "n.at IS NULL OR ", "", silents),
                    ("silentAnyStep", CLOCK_SILENT, " AND n.step = d.step", "", silents),
                    ("silentAnySchedule", CLOCK_SILENT, " AND n.schedule = d.schedule", "", silents),
                    ("silentAnyRepository", CLOCK_SILENT, "n.project = d.repository AND ", "", silents),
                    ("silentFirstRun", CLOCK_SILENT, "max(ts)", "min(ts)", silents),
                    ("silentOneBound", CLOCK_SILENT, "> d.hours * 3600", "> 3 * 3600", silents),
                    ("silentRunning", CLOCK_SILENT, "> d.hours * 3600", "> 0", silents),
                ):
                    rejects(name, query, old, new, lambda q: sorted(rows(q)), want)
                assert ${builtins.toJSON unawaited} == ["ScheduledStepFailed"], "with no step listed, only the rule about red ones may stand"

            with subtest("MainTextFindings tells what a check of the texts on main reported"):
                TEXTS = next(rule["expr"] for rule in SQL_RULES if rule["alert"] == "MainTextFindings")

                def checked(project, commit, pushed, name, status, ended, report="NULL, NULL, NULL"):
                    sql(
                        "admin",
                        'INSERT INTO "main_event" ("project", "kind", "commit_sha", "step", "subject", "pushed_at", "status", "build_number", "texts", "findings", "brought_by", "ts") VALUES '
                        f"('{project}', 'stepped', '{commit * 40}', '{name}', 'fix: it', '{at(pushed * HOUR)}', '{status}', 7, {report}, '{at(ended * HOUR)}')",
                    )

                def found(count, commit):
                    return f"'findings', {count}, '{commit * 40}'"

                CHECK = "default.check-texts-of-ironstar"
                # Findings on two pushes, then a push that ran no check.
                main_moved("t/two", "a", 6, "succeeded", 5.5)
                checked("t/two", "a", 6, CHECK, "failed", 5, found(3, "9"))
                main_moved("t/two", "b", 4, "succeeded", 3.5)
                checked("t/two", "b", 4, CHECK, "failed", 3, found(2, "8"))
                main_moved("t/two", "c", 2, "succeeded", 1.5)
                main_moved("t/one", "a", 6, "succeeded", 5.5)
                checked("t/one", "a", 6, "check-texts-of-ironstar", "failed", 5, found(1, "9"))
                main_moved("t/not-judged", "a", 6, "succeeded", 5.5)
                checked("t/not-judged", "a", 6, CHECK, "failed", 5, "'not-judged', NULL, NULL")
                # No report, or one the database did not take.
                main_moved("t/no-report", "a", 6, "succeeded", 5.5)
                checked("t/no-report", "a", 6, CHECK, "failed", 5)
                main_moved("t/green", "a", 6, "succeeded", 5.5)
                checked("t/green", "a", 6, CHECK, "failed", 5, found(2, "9"))
                main_moved("t/green", "b", 4, "succeeded", 3.5)
                checked("t/green", "b", 4, CHECK, "succeeded", 3)
                # Beside a step that failed to publish.
                main_moved("t/publish", "a", 6, "succeeded", 5.5)
                checked("t/publish", "a", 6, CHECK, "failed", 5, found(2, "9"))
                checked("t/publish", "a", 6, "publish", "failed", 5)
                # Main is red: before the check ended, and after.
                main_moved("t/red", "a", 6, "succeeded", 5.5)
                main_moved("t/red", "b", 5, "failed", 4, 1, "x")
                checked("t/red", "a", 6, CHECK, "failed", 3, found(2, "9"))
                main_moved("t/red-later", "a", 6, "succeeded", 5.5)
                checked("t/red-later", "a", 6, CHECK, "failed", 5, found(2, "9"))
                main_moved("t/red-later", "b", 4, "failed", 3, 1, "x")
                # Not a check of texts, though its name ends like one.
                main_moved("t/alike", "a", 6, "succeeded", 5.5)
                checked("t/alike", "a", 6, "default.recheck-texts-of-ironstar", "failed", 5)

                def told(project, text, step=CHECK):
                    return [project, step, f"{text}. Details: https://nixbot.scientistexperience.net/repos/github/{project}/builds/7"]

                texts = [
                    told("t/no-report", "the check of ironstar's texts failed"),
                    told("t/not-judged", "ironstar: the texts on main could not be checked"),
                    told("t/one", f"ironstar: 1 prose finding on main, brought by {'9' * 12}", "check-texts-of-ironstar"),
                    told("t/publish", f"ironstar: 2 prose findings on main, brought by {'9' * 12}"),
                    told("t/red-later", f"ironstar: 2 prose findings on main, brought by {'9' * 12}"),
                    told("t/two", f"ironstar: 2 prose findings on main, brought by {'8' * 12}"),
                ]
                got = sorted(rows(TEXTS))
                print(f"MainTextFindings: {got}", flush=True)
                assert got == texts, got

                def steps_of(query):
                    return sorted(row[:2] for row in rows(query) if row[0].startswith("t/"))

                others = [["t/alike", "default.recheck-texts-of-ironstar"], ["t/publish", "publish"]]
                assert steps_of(STEP) == others, steps_of(STEP)
                assert sorted(row[0] for row in rows(RED) if row[0].startswith("t/")) == ["t/red", "t/red-later"]
                rejects("stepTextsToo", STEP, "WHERE kind = 'stepped' AND NOT ", "WHERE kind = 'stepped' OR NOT ", steps_of, others)
                for name, old, new in (
                    ("textsPlural", "CASE WHEN findings = 1 THEN ''' ELSE 's' END", "'s'"),
                    ("textsNotJudged", "WHEN texts = 'not-judged'", "WHEN texts = 'none'"),
                    ("textsWithoutReport", "ELSE concat('the check of ', name, ''''s texts failed') END", "END"),
                    ("textsEveryStep", " AND (CAST(step AS STRING) LIKE", " AND (true OR CAST(step AS STRING) LIKE"),
                    ("textsAlike", "LIKE '%.check-texts-of-%'", "LIKE '%check-texts-of-%'"),
                    ("textsBareName", "LIKE 'check-texts-of-%' OR", "LIKE 'none' OR"),
                    ("textsWhileRed", " WHERE q.project IS NULL", ""),
                    ("textsOnceFound", "n.place = 1 AND ", ""),
                ):
                    rejects(name, TEXTS, old, new, lambda query: sorted(rows(query)), texts)

            with subtest("every SQL rule executes without an error"):
                for rule in SQL_RULES:
                    print(f"{rule['alert']}: {len(rows(rule['expr'], rule['database']))} rows", flush=True)
          '';
        };
      };
    };
}
