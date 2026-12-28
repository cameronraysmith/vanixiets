# On-demand runtime test of the record files that the collector ships for
# programs of the fleet: program, file, receiver, exporter, pipeline and table.
# modules/vm-tests/README.md says what it establishes. The script of
# devloop-ingest is near its limit, so its unfedTables name this test.
{ self, ... }:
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
            inherit (self.lib) devloopCollection otelCollectorSchema;
            usersGenerator = reference.clan.core.vars.generators.greptimedb-users;
            vars = "/run/record-files-vars";
            credentialConsumers = [
              "greptimedb.service"
              "greptimedb-schema.service"
              "opentelemetry-collector.service"
            ];
            pki = self.lib.otelTestPki pkgs;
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
                ];
                system.stateVersion = lib.trivial.release;
                environment.systemPackages = [ pkgs.curl ];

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

                # The ingress receivers on loopback with throwaway certificates.
                vanixiets.otelCollector.caFile = "${pki}/ca.crt";
                services.opentelemetry-collector.settings.receivers."otlp/mesh".protocols.http.endpoint =
                  lib.mkForce "127.0.0.1:4319";
                services.opentelemetry-collector.settings.receivers."otlp/mesh-tincr".protocols.http.endpoint =
                  lib.mkForce "127.0.0.1:4320";
                services.observability-notify.units = [
                  "opentelemetry-collector"
                  "otel-envelope"
                ];
                systemd.timers.otel-envelope.wantedBy = lib.mkForce [ ];
              };
            testScript = ''
              import datetime as dt
              import json
              import shlex
              import time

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


              def at(seconds):
                  """The time so many seconds before the test's start."""
                  return (START - dt.timedelta(seconds=seconds)).strftime("%Y-%m-%dT%H:%M:%SZ")


              start_all()
              store.wait_for_unit("multi-user.target")
              store.wait_for_unit("opentelemetry-collector.service")
              START = dt.datetime.fromtimestamp(int(store.succeed("date +%s")), dt.timezone.utc)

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

              with subtest("closed"):
                  store.fail("runuser -u nobody -- ls /var/log/deploy-request-record")
            '';
          };
      };
    };
}
