# vmTests.x86_64-linux.alert-rule-sql: the SQL of fleet-alert rules over
# fixture rows, answered by GreptimeDB 1.2.1 with the store module's query
# limits, read as the evaluator's read-only `regulator` account. It needs
# only the store and the tables the rules read, not devloop-ingest's
# collection path.
#
# ConvergenceHeldOrWaiting: as deployed it returns no row; over fixture
# hosts it lists the held and waiting ones; each mutant changes the answer.
{ self, lib, ... }:
let
  inherit (self.lib) devloopCollection otelCollectorSchema;
  # Fixture convergence: the hosts each case reads, all enrolled but the
  # observer (observe-only) and fx-other.
  waves = [
    [
      "fx-held"
      "fx-released"
      "fx-expired"
    ]
    [
      "fx-waiting"
      "fx-pushed"
      "fx-pushed-hold"
      "fx-unactivated"
      "fx-converged"
      "fx-old-wait"
    ]
    [
      "fx-observer"
      "fx-other"
    ]
  ];
  fixture = self.lib.fleetConvergence // {
    inherit waves;
    enrolled = lib.remove "fx-other" (lib.concatLists waves);
    observeOnly = [ "fx-observer" ];
    laptops = [ ];
  };
  dailyListOf =
    convergence:
    lib.findFirst (r: r.alert == "ConvergenceHeldOrWaiting")
      (throw "alert-rule-sql: no ConvergenceHeldOrWaiting rule")
      (self.lib.fleetAlertRules { inherit lib convergence; }).rules;
  deployed = dailyListOf self.lib.fleetConvergence;
  # Throwaway credentials of this test's store only.
  passwords = {
    admin = "alert-rule-sql-admin";
    regulator = "alert-rule-sql-regulator";
  };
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
          class = "small";
          reason = "one container starts the store once and runs each query once";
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
                databases = { inherit (otelCollectorSchema.databases) devloop fleet; };
                tables.devloop = [ devloopCollection.ddl.deploy_record ];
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
            import shlex

            DEPLOYED = json.loads(${builtins.toJSON (builtins.toJSON deployed.expr)})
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


            def sql(user, query):
                cmd = [
                    "curl", "-sS", "-o", "/tmp/answer", "-w", "%{http_code}", "-u", f"{user}:{PASSWORDS[user]}",
                    "--data-urlencode", f"sql={query}", "http://127.0.0.1:4000/v1/sql?db=devloop",
                ]
                status = store.succeed(shlex.join(cmd)).strip()
                answer = store.succeed("cat /tmp/answer")
                assert status == "200", f"HTTP {status}: {answer}"
                return json.loads(answer)["output"][0]


            def rows(query):
                return sql("regulator", query)["records"]["rows"]


            store.wait_for_unit("greptimedb-schema.service", timeout=120)
            NOW = int(store.succeed("date -u +%s").strip())
            HOUR = 3600


            def at(seconds_ago):
                return datetime.datetime.fromtimestamp(NOW - seconds_ago, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")


            COMMIT = {n: f"{n}" * 40 for n in "abcdef"}
            RECORD = []


            def line(host, hours_ago, kind, commit=None, hold=None, release=None, until=None, waiting=None, by=None, closure=None):
                def text(value):
                    return "NULL" if value is None else f"'{value}'"
                RECORD.append(
                    f"('{host}', {text(kind)}, {text(closure)}, {text(commit)}, {text(hold)}, {text(release)}, "
                    f"{text(None if until is None else at(-until * HOUR))}, {text(waiting)}, {text(by)}, '{at(hours_ago * HOUR)}')"
                )


            HOSTS = ("fx-held", "fx-released", "fx-expired", "fx-waiting", "fx-pushed", "fx-pushed-hold",
                     "fx-unactivated", "fx-converged", "fx-old-wait", "fx-observer", "fx-other")
            for host in HOSTS:
                line(host, 2000, "activation", closure=f"/nix/store/old-{host}")
            line("fx-held", 2, "hold", commit=COMMIT["a"], hold="h-held", until=20, by="sess-a")
            line("fx-released", 3, "hold", commit=COMMIT["b"], hold="h-released", until=20, by="sess-b")
            line("fx-released", 2, "release", release="h-released", by="sess-b")
            line("fx-expired", 30, "hold", commit=COMMIT["c"], hold="h-expired", until=-6, by="sess-c")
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
            line("fx-observer", 2, "hold", commit=COMMIT["a"], hold="h-observer", until=20, by="sess-d")
            line("fx-observer", 1, "waiting", commit=COMMIT["d"], waiting="needs-push")
            line("fx-other", 2, "hold", commit=COMMIT["a"], hold="h-other", until=20, by="sess-e")
            sql(
                "admin",
                'INSERT INTO "deploy_record" ("host", "kind", "closure", "commit", "hold", "release", "until", "waiting", "by", "ts") VALUES '
                + ", ".join(RECORD),
            )
            assert rows('SELECT count(*) FROM "deploy_record"') == [[len(RECORD)]]


            def listed(query):
                answer = rows(query)
                if not answer:
                    return None
                assert len(answer) == 1 and len(answer[0]) == 1, answer
                return sorted(answer[0][0].split("; "))


            with subtest("ConvergenceHeldOrWaiting lists the held and the waiting converging hosts"):
                got = listed(DAILY)
                print(f"ConvergenceHeldOrWaiting: {got}", flush=True)
                assert got is not None and len(got) == 5, got
                assert got[0].startswith(f"fx-held is held by sess-a at {COMMIT['a'][:12]} until "), got
                assert got[1:] == [
                    f"fx-old-wait waits for a push deploy of main {COMMIT['c'][:12]}",
                    f"fx-pushed waits for a push deploy of main {COMMIT['e'][:12]}",
                    f"fx-unactivated waits for a push deploy of main {COMMIT['e'][:12]}",
                    f"fx-waiting waits for a push deploy of main {COMMIT['d'][:12]}",
                ], got

            with subtest("ConvergenceHeldOrWaiting returns no row with nothing to list or nothing enrolled"):
                assert listed(NONE_LISTED) is None
                assert "WHERE false)" in DEPLOYED, DEPLOYED
                assert listed(DEPLOYED) is None

            with subtest("each ConvergenceHeldOrWaiting mutant changes the answer"):
                MUTANTS = {
                    "noRelease": (' AND o."until" > now() AND r.host IS NULL', ' AND o."until" > now()'),
                    "noExpiry": (' AND o."until" > now()', ""),
                    "plainActivationEnds": ("c.kind = 'converged'", "c.kind IN ('converged', 'activation')"),
                    "anyActivationAfterHold": (" AND a.closure = h.closure", ""),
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

            # The wave observations' writer as built, its two queries rendered
            # for four converging hosts (argentum observes), over rows in
            # devloop.deploy_record and fleet.system_memory_usage_bytes.
            OBSERVATIONS = json.loads(${
              builtins.toJSON (
                builtins.toJSON (
                  self.lib.fleetConvergeObservationsConfigOf {
                    converging = [
                      "cinnabar"
                      "magnetite"
                      "pyrite"
                      "rosegold"
                    ];
                    silentSeconds = 86400;
                    sentinel = "magnetite";
                    storeUrl = "http://127.0.0.1:4000";
                    output = "/tmp/observations/observations.json";
                  }
                )
              )
            })
            WRITER = "${lib.getExe fleetPkgs.fleet-converge-observations}"
            # The writer with its stale-store check removed.
            STALE_TRUSTED = "${
              let
                source = builtins.readFile ../../pkgs/by-name/fleet-converge-observations/fleet_converge_observations.py;
                check = ''if seen is None or (as_of - seen).total_seconds() > sentinel["maxAgeSeconds"]:'';
              in
              assert lib.assertMsg (lib.hasInfix check source)
                "alert-rule-sql: the writer's stale-store check is not where its mutant expects it";
              lib.getExe (
                fleetPkgs.fleet-converge-observations.override {
                  programText = builtins.replaceStrings [ check ] [ "if seen is False:" ] source;
                }
              )
            }"
            OBS_OUT = "/tmp/observations/observations.json"
            store.succeed(
                "mkdir -p /tmp/observations/credentials && chmod 700 /tmp/observations/credentials && printf %s "
                + shlex.quote(PASSWORDS["regulator"]) + " > /tmp/observations/credentials/regulator-password"
            )


            def fleet_sql(query):
                cmd = [
                    "curl", "-sS", "-o", "/tmp/answer", "-w", "%{http_code}", "-u", f"admin:{PASSWORDS['admin']}",
                    "--data-urlencode", f"sql={query}", "http://127.0.0.1:4000/v1/sql?db=fleet",
                ]
                status = store.succeed(shlex.join(cmd)).strip()
                assert status == "200", f"HTTP {status}: {store.succeed('cat /tmp/answer')}"


            def observe(writer, config):
                store.succeed("printf %s " + shlex.quote(json.dumps(config)) + " > /tmp/observations/config.json")
                return store.execute(f"CREDENTIALS_DIRECTORY=/tmp/observations/credentials {writer} /tmp/observations/config.json 2>&1")


            def stamp(seconds_ago):
                return datetime.datetime.fromtimestamp(NOW - seconds_ago, datetime.timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")


            def memory(host, seconds_ago, state="used"):
                return f"('{host}', '{state}', 1.0, '{at(seconds_ago)}')"


            DAY = 24 * HOUR
            SHA = {n: n * 40 for n in "0123"}
            MAIN = {n: n * 40 for n in "6789"}
            sql(
                "admin",
                'INSERT INTO "deploy_record" ("host", "kind", "closure", "converged", "rejected", "commit", "ts") VALUES '
                + ", ".join([
                    f"('cinnabar', 'rejected', NULL, NULL, '{SHA['2']}', '{MAIN['8']}', '{at(40 * DAY)}')",
                    f"('pyrite', 'converged', '/nix/store/pyrite', '{SHA['1']}', NULL, '{MAIN['7']}', '{at(3 * HOUR)}')",
                    f"('pyrite', 'converged', '/nix/store/pyrite-old', '{SHA['0']}', NULL, '{MAIN['6']}', '{at(31 * DAY)}')",
                    f"('argentum', 'rejected', NULL, NULL, '{SHA['3']}', '{MAIN['9']}', '{at(HOUR)}')",
                    f"('rosegold', 'hold', NULL, NULL, NULL, '{MAIN['7']}', '{at(2 * HOUR)}')",
                    f"('cinnabar', NULL, '/nix/store/cinnabar', NULL, NULL, NULL, '{at(HOUR)}')",
                ]),
            )
            fleet_sql(
                "CREATE TABLE IF NOT EXISTS system_memory_usage_bytes (host_name STRING, state STRING, greptime_value DOUBLE, "
                "greptime_timestamp TIMESTAMP(3) TIME INDEX, PRIMARY KEY (host_name, state))"
            )
            fleet_sql(
                'INSERT INTO "system_memory_usage_bytes" ("host_name", "state", "greptime_value", "greptime_timestamp") VALUES '
                + ", ".join([memory("magnetite", 700), memory("pyrite", 120), memory("cinnabar", 2 * HOUR),
                             memory("rosegold", 25 * HOUR), memory("argentum", 60)])
            )

            with subtest("the observations writer writes nothing while the store's own host is stale"):
                store.succeed(f"printf previous > {OBS_OUT}")
                status, said = observe(WRITER, OBSERVATIONS)
                assert status == 1 and "is not current" in said, (status, said)
                assert store.succeed(f"cat {OBS_OUT}") == "previous", "the writer replaced the file"
                status, said = observe(STALE_TRUSTED, OBSERVATIONS)
                assert status == 0 and store.succeed(f"cat {OBS_OUT}") != "previous", (status, said)
                print(f"mutant staleTrusted rejected: it wrote the file ({said.strip()})", flush=True)

            fleet_sql(
                'INSERT INTO "system_memory_usage_bytes" ("host_name", "state", "greptime_value", "greptime_timestamp") VALUES '
                + ", ".join([memory("magnetite", 60), memory("magnetite", 60, "free")])
            )
            KEPT_REJECTION = {"host": "cinnabar", "kind": "rejected", "rejected": SHA["2"], "commit": MAIN["8"], "ts": stamp(40 * DAY)}
            CONVERGED = {"host": "pyrite", "kind": "converged", "converged": SHA["1"], "commit": MAIN["7"], "ts": stamp(3 * HOUR)}


            def written(config):
                status, said = observe(WRITER, config)
                assert status == 0, (status, said)
                return json.loads(store.succeed(f"cat {OBS_OUT}"))


            with subtest("the observations writer reads the converging hosts' rejections of any age and recent convergences"):
                got = written(OBSERVATIONS)
                print(f"observations: {got}", flush=True)
                assert got["records"] == [KEPT_REJECTION, CONVERGED], got["records"]
                assert got["reporting"] == {
                    "cinnabar": stamp(2 * HOUR), "magnetite": stamp(60), "pyrite": stamp(120), "rosegold": None,
                }, got["reporting"]
                assert store.succeed(f"stat -c %a {OBS_OUT}").strip() == "640"

            with subtest("each observations query mutant changes the records it reads"):
                RECORDS = OBSERVATIONS["queries"]["records"]["sql"]
                for name, old, new, expected in [
                    ("rejectionsAgedOut", "(kind = 'rejected' OR (kind = 'converged' AND ts >= now() - INTERVAL '30 days'))",
                     "kind IN ('converged', 'rejected') AND ts >= now() - INTERVAL '30 days'", [CONVERGED]),
                    ("observerRead", "WHERE host IN ('cinnabar', ", "WHERE host IN ('argentum', 'cinnabar', ",
                     [{"host": "argentum", "kind": "rejected", "rejected": SHA["3"], "commit": MAIN["9"], "ts": stamp(HOUR)},
                      KEPT_REJECTION, CONVERGED]),
                    ("convergedUnbounded", " AND ts >= now() - INTERVAL '30 days'", "",
                     [KEPT_REJECTION, {"host": "pyrite", "kind": "converged", "converged": SHA["0"], "commit": MAIN["6"], "ts": stamp(31 * DAY)},
                      CONVERGED]),
                ]:
                    assert old in RECORDS, f"mutant {name} found nothing to replace"
                    mutant = json.loads(json.dumps(OBSERVATIONS))
                    mutant["queries"]["records"]["sql"] = RECORDS.replace(old, new)
                    got = written(mutant)["records"]
                    assert got == expected, f"mutant {name} read {got}"
                    print(f"mutant {name} rejected: it reads {len(got)} records", flush=True)
          '';
        };
      };
    };
}
