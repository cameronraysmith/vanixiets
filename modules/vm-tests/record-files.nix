# On-demand runtime test of the record files that the collector ships for
# programs of the fleet: program, file, receiver, exporter, pipeline and table.
# modules/vm-tests/README.md says what it establishes. The script of
# devloop-ingest is near its limit, so its unfedTables name this test.
{ inputs, self, ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      system,
      fleetPkgs,
      ...
    }:
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        record-files = {
          class = "medium";
          measured = false;
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        record-files =
          let
            reference = self.nixosConfigurations.magnetite.config;
            inherit (self.lib) devloopCollection fleetRecords otelCollectorSchema;
            usersGenerator = reference.clan.core.vars.generators.greptimedb-users;
            vars = "/run/record-files-vars";
            credentialConsumers = [
              "greptimedb.service"
              "greptimedb-schema.service"
              "opentelemetry-collector.service"
              "fleet-records.service"
            ];
            pki = self.lib.otelTestPki pkgs;
            # The fields that make a table's row one row.
            keys = lib.genAttrs fleetRecords.tables (
              table:
              let
                t = otelCollectorSchema.devloop.tables.${table};
              in
              t.primaryKey ++ [ t.timeIndex ]
            );
            # The finished rules that magnetite's evaluator runs with.
            rules = reference.systemd.services.fleet-alert.environment.FLEET_ALERT_CONFIG;
          in
          pkgs.testers.runNixOSTest {
            name = "record-files";
            requiredFeatures = {
              nixos-test = true;
              uid-range = true;
            };
            node.pkgs = lib.mkForce fleetPkgs;
            containers.store =
              { pkgs, ... }:
              {
                imports = [
                  self.modules.nixos.greptimedb
                  self.modules.nixos.otel-collector-agent
                  self.modules.nixos.otel-collector-ingress
                  self.modules.nixos.deploy-request-record
                  self.modules.nixos.export-record
                  self.modules.nixos.fleet-records
                  self.modules.nixos.postgresql-collation
                ];
                system.stateVersion = lib.trivial.release;
                environment.systemPackages = [
                  pkgs.curl
                  pkgs.git
                  pkgs.zstd
                ];

                services.greptimedb = {
                  inherit (otelCollectorSchema) databases;
                  tables.devloop = lib.attrValues devloopCollection.ddl;
                  pipelines.devloop = lib.mapAttrs' (
                    name: lib.nameValuePair "devloop_${name}"
                  ) devloopCollection.pipelines;
                };

                # The deployer's account and its record, without the deployer.
                users.users.deployer = {
                  isSystemUser = true;
                  group = "deployer";
                };
                users.groups.deployer = { };
                systemd.tmpfiles.rules = [ "d /var/lib/deployer 0700 deployer deployer -" ];
                services.deploy-request-record = {
                  requests = "/var/lib/deployer/requests.jsonl";
                  user = "deployer";
                };

                # The file that commits-title-record appends to on stibnite.
                vanixiets.otelCollector.devloopRecordFiles.commit-title = {
                  file = "/var/log/commit-title.jsonl";
                  table = "commit_title";
                };

                # nixbot's account, database and directories, without nixbot.
                users.users.nixbot = {
                  isSystemUser = true;
                  group = "nixbot";
                };
                users.groups.nixbot = { };
                services.postgresql = {
                  enable = true;
                  package = reference.services.postgresql.package;
                  ensureDatabases = [ "nixbot" ];
                  ensureUsers = [
                    {
                      name = "nixbot";
                      ensureDBOwnership = true;
                    }
                  ];
                };
                systemd.timers.export-record.wantedBy = lib.mkForce [ ];

                services.fleet-records.rulesFile = rules;
                systemd.timers.fleet-records.wantedBy = lib.mkForce [ ];
                systemd.services.fleet-records.serviceConfig.LoadCredential = [
                  "regulator-password:${vars}/regulator-password"
                ];

                # Credentials from magnetite's own generator script, run at
                # boot, so no credential value exists in the repository.
                systemd.services.record-files-vars = {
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
                    printf 'machine 127.0.0.1 login admin password %s\n' "$(cat ${vars}/admin-password)" > ${vars}/admin.netrc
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

                # otlp/mesh on loopback with throwaway certificates.
                vanixiets.otelCollector.caFile = "${pki}/ca.crt";
                services.opentelemetry-collector.settings.receivers."otlp/mesh".protocols.http.endpoint =
                  lib.mkForce "127.0.0.1:4319";
                services.observability-notify.units = [
                  "opentelemetry-collector"
                  "otel-envelope"
                ];
                systemd.timers.otel-envelope.wantedBy = lib.mkForce [ ];
              };
            testScript = ''
              import datetime as dt
              import json
              import re
              import shlex
              import time

              DIR = "${fleetRecords.dir}"
              KEYS = json.loads(${builtins.toJSON (builtins.toJSON keys)})
              STAMP = "/var/lib/fleet-records/last-success"
              REQUESTS = "/var/log/deploy-request-record/requests.jsonl"


              def sql(query):
                  status = store.succeed(shlex.join([
                      "curl", "-sS", "-o", "/tmp/answer", "-w", "%{http_code}", "--netrc-file", "${vars}/admin.netrc",
                      "--data-urlencode", f"sql={query}", "http://127.0.0.1:4000/v1/sql?db=devloop",
                  ]))
                  answer = store.succeed("cat /tmp/answer")
                  assert status == "200", (query, status, answer)
                  return json.loads(answer)["output"][0].get("records", {}).get("rows")


              def until(what, condition):
                  for _ in range(60):
                      if condition():
                          return
                      time.sleep(1)
                  raise AssertionError(f"not within 60 s: {what}")


              def at(seconds, fraction=""):
                  """The time so many seconds before the test's start."""
                  return (START - dt.timedelta(seconds=seconds)).strftime(f"%Y-%m-%dT%H:%M:%S{fraction}Z")


              def written():
                  """Every line of each table's files, the moved ones too."""
                  return {
                      table: [json.loads(x) for x in store.succeed(f"cat {DIR}/{table}.jsonl*").splitlines()] for table in KEYS
                  }


              def arrived():
                  lines = written()
                  return all(
                      sql(f'SELECT count(*) FROM "{table}"') == [[len({tuple(x[k] for k in KEYS[table]) for x in lines[table]})]]
                      for table in KEYS
                  )


              def run():
                  # A failed run does not fail the unit; only a success is stamped.
                  store.succeed(
                      f"touch -d '2 hours ago' {STAMP}",
                      "systemctl start fleet-records.service",
                      f"test $(( $(date +%s) - $(stat -c %Y {STAMP}) )) -lt 600",
                  )


              def second_run_is_quiet():
                  before = written()
                  run()
                  after = written()
                  assert all(before[t] == after[t] for t in KEYS if t != "look"), (before, after)


              def accepted(receiver):
                  text = store.succeed("curl -sSf http://localhost:8888/metrics")
                  got = re.findall(r'^otelcol_receiver_accepted_log_records\S*\{[^}]*receiver="file_log/' + receiver + r'"[^}]*\} (\S+)$', text, re.M)
                  return sum(int(float(n)) for n in got)


              def alert(rule, instance, state, fired_at, ts):
                  first = "NULL" if fired_at is None else f"'{fired_at}'"
                  sql(
                      'INSERT INTO "alert_event" ("rule", "instance", "host", "severity", "state", "fired_at", "ts") '
                      f"VALUES ('{rule}', '{instance}', 'alpha', 'warning', '{state}', {first}, '{ts}')"
                  )


              def disk():
                  return sql("""SELECT "ended_at", "ended_why", "subject", "fired_at" FROM "episode" WHERE "rule" = 'FilesystemFull'""")


              start_all()
              with open("${rules}") as f:
                  RULES = len(json.load(f)["rules"])
              store.wait_for_unit("multi-user.target")
              store.wait_for_unit("opentelemetry-collector.service")
              START = dt.datetime.fromtimestamp(int(store.succeed("date +%s")), dt.timezone.utc)

              # The span ends in the future, so its rows stay the same during the test.
              EVALUATED = "${reference.services.fleet-records.evaluatedFile}"
              SINCE, UNTIL = int(START.timestamp()) - 600, int(START.timestamp()) + 3600
              HOURS = (UNTIL - 1) // 3600 - SINCE // 3600 + 1
              store.succeed(
                  f"install -d {EVALUATED.rsplit('/', 1)[0]}",
                  "echo " + shlex.quote(json.dumps({"since": SINCE, "until": UNTIL, "before": None})) + f" > {EVALUATED}",
              )

              with subtest("deployRequest"):
                  request = {
                      "id": "00000000000a", "verb": "deploy", "machine": "alpha", "commit": "c" * 40, "closure": None,
                      "outcome": "refused", "ts": at(500), "finished": at(400), "target": "alpha",
                  } | {name: f"SECRET {name}" for name in ("reason", "command", "requester", "session")}

                  def ask(line):
                      store.succeed(f"runuser -u deployer -- sh -c {shlex.quote('umask 077; echo ' + shlex.quote(line) + ' >> /var/lib/deployer/requests.jsonl')}")

                  ask(json.dumps(request))
                  until("the first request", lambda: sql('SELECT count(*) FROM "deploy_request"') == [[1]])
                  got = sql('SELECT "id", "host", "commit", "closure", "outcome", CAST("finished_at" AS BIGINT) - CAST("ts" AS BIGINT) FROM "deploy_request"')
                  assert got == [["00000000000a", "alpha", "c" * 40, None, "refused", 100 * 10**6]], got
                  store.fail(f"grep -r SECRET {REQUESTS} /var/lib/opentelemetry-collector/queue")
                  ask("no request")
                  until("the failed unit", lambda: "failed" in store.execute("systemctl is-failed deploy-request-record.service")[1])
                  ask(json.dumps(request | {"id": "00000000000b", "outcome": "deployed"}))
                  until("the next request", lambda: sql('SELECT count(*) FROM "deploy_request"') == [[2]])
                  until("the unit after it", lambda: "inactive" in store.execute("systemctl is-active deploy-request-record.service")[1])
                  assert len(store.succeed(f"cat {REQUESTS}").splitlines()) == 2

              with subtest("commitTitle"):
                  def scored(commit, score, version="c46c77ad5d18"):
                      """One line as commits-title-record writes it."""
                      return json.dumps({
                          "ts": at(600), "project": "root", "commit": commit * 40, "score": score,
                          "model": "typesafe/jev-1.14-20261014", "rule_version": version, "landed": True,
                      })

                  def record_titles(*lines):
                      store.succeed(f"echo {shlex.quote(chr(10).join(lines))} >> /var/log/commit-title.jsonl")

                  # A whole number, a second question, and a run that scores a commit again.
                  record_titles(scored("a", 1.49), scored("b", 2), scored("a", 2.5, "0123456789ab"))
                  until("the first titles", lambda: sql('SELECT count(*) FROM "commit_title"') == [[3]])
                  record_titles(scored("a", 1.51))
                  until("the second score", lambda: sql("""SELECT count(*) FROM "commit_title" WHERE "score" = 1.51""") == [[1]])
                  got = sql(
                      'SELECT "project", "commit", "score", "model", "rule_version", "landed", CAST("ts" AS BIGINT), "received_at" >= "ts" '
                      'FROM "commit_title" ORDER BY "score"'
                  )
                  when = (int(START.timestamp()) - 600) * 10**6
                  assert got == [
                      ["root", commit * 40, score, "typesafe/jev-1.14-20261014", version, True, when, True]
                      for commit, score, version in (("a", 1.51, "c46c77ad5d18"), ("b", 2.0, "c46c77ad5d18"), ("a", 2.5, "0123456789ab"))
                  ], got

              with subtest("export"):
                  STATE = "/var/lib/nixbot"
                  CLONE = f"{STATE}/clones/github/${self.lib.fleetConvergence.built.slug}/clone.git"
                  EXPORTS = "/var/log/export-record/exports.jsonl"
                  store.wait_for_unit("postgresql.target")

                  def nixbot(command, given=""):
                      return store.succeed(f"printf %s {shlex.quote(given)} | runuser -u nixbot -- {command}").strip()

                  def database(text):
                      return nixbot("psql -XAtq -v ON_ERROR_STOP=1 -d nixbot", text)

                  store.succeed(
                      "cat ${inputs.nixbot}/nixbot/nixbot/migrations/*.sql | runuser -u nixbot -- psql -Xq -v ON_ERROR_STOP=1 -d nixbot",
                      f"install -d -o nixbot -g nixbot -m 0700 {STATE}",
                      f"runuser -u nixbot -- mkdir -p {STATE}/logs/effects",
                      f"runuser -u nixbot -- git init -q --bare -b main {CLONE}",
                  )
                  git = f"git --git-dir={CLONE} -c user.name=x -c user.email=x@example.invalid"
                  file = nixbot(f"{git} hash-object -w --stdin", "x")
                  tree = nixbot(f"{git} mktree", f"100644 blob {file}\tfile\n")
                  for name in ("vanixiets", "platform"):
                      tree = nixbot(f"{git} mktree", f"040000 tree {tree}\t{name}\n")
                  empty = nixbot(f"{git} mktree")
                  before = nixbot(f"{git} commit-tree {empty} -m before")
                  after = nixbot(f"{git} commit-tree {tree} -p {before} -m after")
                  nixbot(f"{git} update-ref refs/heads/main {after}")
                  owner, name = "${self.lib.fleetConvergence.built.slug}".split("/")
                  payload = {"forge": "github", "forge_repo_id": "1", "branch": "main"}
                  pushes = ", ".join(
                      f"('change', '{commit}', '{json.dumps(payload | {'commit_sha': commit})}', '{at(age)}')"
                      for commit, age in ((before, 900), (after, 800))
                  )
                  effect = database(
                      f"INSERT INTO projects (forge, forge_repo_id, owner, name, default_branch, url) VALUES ('github', '1', '{owner}', '{name}', 'main', 'x');"
                      f"INSERT INTO work_queue (kind, dedup_key, payload, created_at) VALUES {pushes};"
                      f"INSERT INTO builds (project_id, number, commit_sha, branch, status) SELECT id, 1, '{after}', 'main', 'succeeded' FROM projects;"
                      "INSERT INTO effect_runs (project_id, kind, build_id, name, status, finished_at) "
                      f"SELECT project_id, 'push', id, 'default.publish-vanixiets', 'succeeded', '{at(700)}' FROM builds RETURNING id;"
                  )
                  public = "d" * 40
                  nixbot(f"zstd -q -o {STATE}/logs/effects/{effect}.zst", f"PUBLISHED member=vanixiets here={after} there={public} state=pushed\n")
                  store.succeed("systemctl start export-record.service")
                  until("the export", lambda: sql('SELECT count(*) FROM "export"') == [[1]])
                  got = sql('SELECT "project", "source_commit", "public_commit", "changed", CAST("ts" AS BIGINT) FROM "export"')
                  assert got == [["vanixiets", after, public, True, (int(START.timestamp()) - 700) * 10**6]], got
                  store.succeed("systemctl start export-record.service")
                  assert len(store.succeed(f"cat {EXPORTS}").splitlines()) == 1

              with subtest("nixbotSecrets"):
                  # Made-up files where nixbot's account finds its real secrets.
                  SECRETS = {
                      "/run/secrets.d/1/vars/key.pem": "InaccessiblePaths=",
                      # systemd hides another unit's credentials without a setting.
                      "/run/credentials/nixbot.service/key": None,
                      "/run/nixbot/netrc": "InaccessiblePaths=",
                      f"{STATE}/session-key": "TemporaryFileSystem=",
                  }
                  for path in SECRETS:
                      folder = path.rsplit("/", 1)[0]
                      store.succeed(f"mkdir -p {folder} && chown nixbot {folder} && echo made-up > {path} && chown nixbot {path} && chmod 0400 {path}")
                  store.succeed("ln -sfn /run/secrets.d/1 /run/secrets")
                  UNIT = store.succeed("systemctl cat export-record.service")

                  def reads(path, without=None):
                      """Whether a command under the unit's settings, less one of them, reads the file."""
                      lines = [line for line in UNIT.splitlines() if without is None or not line.startswith(without)]
                      assert without is None or len(lines) < len(UNIT.splitlines()), without
                      text = re.sub(r"(?m)^ExecStart=.*$", f"ExecStart=/run/current-system/sw/bin/cat {path}", "\n".join(lines))
                      store.succeed(f"printf %s {shlex.quote(text)} > /run/systemd/system/reads-as-export-record.service", "systemctl daemon-reload")
                      return store.execute("systemctl start reads-as-export-record.service")[0] == 0

                  assert reads(f"{STATE}/logs/effects/{effect}.zst")
                  for path, setting in (SECRETS | {"/run/secrets/vars/key.pem": "InaccessiblePaths="}).items():
                      assert not reads(path), path
                      if setting is None:
                          continue
                      assert reads(path, without=setting), f"{path} stays hidden without {setting}"
                      print(f"mutant without {setting} rejected: it reads {path}", flush=True)

              with subtest("secondRun"):
                  closure = store.succeed("readlink -f /run/current-system").strip()
                  sql(
                      'INSERT INTO "deploy_record" ("host", "kind", "closure", "previous_closure", "ts") '
                      f"VALUES ('store', 'activation', '{closure}', '{closure}-before', '{at(3000, '.123')}')"
                  )
                  fired = at(2000, ".000456")
                  alert("FilesystemFull", "host_name=alpha,mountpoint=/", "fired", None, fired)
                  alert("SshLoginWithUndeclaredKey", "fingerprint=SECRET", "fired", None, at(1900))
                  run()
                  until("the rows of the first run", arrived)
                  series = "${fleetRecords.seriesName}"
                  until(
                      "the time of the last success at node_exporter",
                      lambda: store.execute(f"curl -sSf http://127.0.0.1:9100/metrics | grep '^{series} ' >/dev/null")[0] == 0,
                  )
                  assert {t: len(lines) for t, lines in written().items()} == {"episode": 2, "deploy": 2, "rule_change": RULES, "look": 4 + HOURS}
                  assert "SECRET" not in store.succeed(f"cat {DIR}/*.jsonl")
                  second_run_is_quiet()

              with subtest("evaluated"):
                  got = sql("""SELECT CAST(min("covers_from") AS BIGINT), CAST(max("covers_to") AS BIGINT), count(*) FROM "look" WHERE "source" = 'alerts'""")
                  assert got == [[SINCE * 10**6, UNTIL * 10**6, HOURS]], got
                  # Without the file the run is no success, and the unit does not fail.
                  store.succeed(
                      f"mv {EVALUATED} {EVALUATED}.away",
                      f"touch -d '2 hours ago' {STAMP}",
                      "systemctl start fleet-records.service",
                      f"test $(( $(date +%s) - $(stat -c %Y {STAMP}) )) -gt 600",
                      f"mv {EVALUATED}.away {EVALUATED}",
                  )
                  run()

              with subtest("openAgain"):
                  was_open = disk()
                  assert was_open[0][:3] == [None, None, "mountpoint=/"], was_open
                  alert("FilesystemFull", "host_name=alpha,mountpoint=/", "resolved", fired, at(1000))
                  run()
                  until("the end of the episode", lambda: disk()[0][0] is not None)

              with subtest("moved"):
                  # Rows of a rule that does not run, which the program passes
                  # over, fill the file in two parts, each within the queue.
                  filler = {"episode": "", "watcher": "test", "rule": "Filler", "missing": "x" * 700, "fired_at": at(900)}
                  for part in range(2):
                      line = json.dumps(filler | {"episode": f"{part}-&"})
                      store.succeed(f"seq 700 | sed {shlex.quote(f's|.*|{line}|')} | runuser -u fleet-records -- tee -a {DIR}/episode.jsonl >/dev/null")
                      until("the filler", lambda n=part: sql("""SELECT count(*) FROM "episode" WHERE "rule" = 'Filler'""") == [[700 * n + 700]])
                  alert("FilesystemFull", "host_name=alpha,mountpoint=/", "fired", fired, at(900))
                  run()
                  store.succeed(f"test -e {DIR}/episode.jsonl.1")
                  assert len(store.succeed(f"cat {DIR}/episode.jsonl").splitlines()) == 1
                  until("the open episode", lambda: disk() == was_open)
                  second_run_is_quiet()
                  lines = written()
                  for table in KEYS:
                      receiver = "fleet-records-" + table.replace("_", "-")
                      until(f"every line of {table}, once", lambda r=receiver, t=table: accepted(r) == len(lines[t]))

              with subtest("closed"):
                  for folder in (DIR, "/var/log/deploy-request-record", "/var/log/export-record"):
                      store.fail(f"runuser -u nobody -- ls {folder}")
            '';
          };
      };
    };
}
