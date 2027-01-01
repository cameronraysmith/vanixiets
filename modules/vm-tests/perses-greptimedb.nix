# Runtime test of the dashboard service's read path.
#
# One systemd-nspawn container on a builder that advertises uid-range
# (magnetite) runs GreptimeDB with magnetite's databases, devloop tables and
# store accounts, Perses from flake.modules.nixos.perses, and nginx with the
# module's vhost on plain HTTP. No Kanidm runs, so the test replaces the
# providers with native login and adds a test-only provisioning folder
# (perses-greptimedb/) holding one native User and greptimedb-sql-open, the
# SQL datasource without allowHeaders. The module's assertion is held to
# exactly the serving-predicate failures those overrides explain (native
# login, no OIDC provider, no TLS), so every other clause holds here as on
# magnetite.
#
# What it establishes:
#   - an unauthenticated request is refused;
#   - the provisioned user logs in;
#   - the provisioned set is exactly the committed dashboards after a planted
#     view and a restart. A session opened before that restart, whose user
#     record no provisioning folder holds, still answers whoami after it;
#   - dashboard writes are refused;
#   - PromQL and SQL reads through the two datasources return data, and a
#     caller's database header is overwritten;
#   - every query-checked view's query succeeds and each PromQL query returns
#     series, while a view with one query naming an absent series fails that
#     case (the views it does not run are named with their reasons in
#     notQueryChecked);
#   - an INSERT through the SQL datasource is refused by the store;
#   - the four out-of-pattern routes, sent as written, are refused by Perses
#     before any request is made;
#   - a caller's x-greptime-auth carrying the admin credential reaches the
#     store as perses, both through nginx and sent directly to Perses. Sent
#     directly through greptimedb-sql-open (the negative control), it reaches
#     the store as admin. allowHeaders is therefore what protects the store
#     from a caller that bypasses nginx, and the strip works on its own;
#   - /metrics is 404 through nginx and 200 directly;
#   - /api/config serves the module's frontend.information, the home page text;
#   - over empty devloop tables, and over hours in which nothing merged, the
#     delivery view's tables and tiles say unknown or none, and never a 0;
#   - each delivery query returns the rows worked out for the fixture, and
#     each mutant changes them;
#   - the host-health view's numbers and its table of failed services say what
#     the written series say, and not that nothing is known;
#   - the object-storage view's costs and growth are those worked out from the
#     written usage, and a poll that found nothing does not empty a bucket;
#   - over the host-deployments view's empty tables its panels say unknown or
#     nothing, and never a 0; each query returns the rows worked out for a
#     server of each kind, and each mutant changes them;
#   - the ironstar view tells working, faulty, unvisited, silent and never
#     seen apart, counts over a restart with and without a new id and across a
#     silence before the range, and orders builds by their first report; each
#     mutant changes that. The totum view, which asks the same, shows totum's
#     reports and not ironstar's;
#   - the requests view lists the failed, refused and slowest requests of one
#     app and environment, without health checks, and the request-steps view
#     the spans of one request; each mutant changes them;
#   - the old address of each renamed view redirects to its new one with its
#     query string.
#
# What it does not establish: Kanidm's refusal and admission, TLS and ACME,
# R2 storage, OOM behaviour (a container shares the host's kernel), or that
# a chart renders the values it reads. It lives in the non-gating vmTests
# lane: on-demand evidence, not pull-request coverage.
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
      # Size class: medium; modules/vm-tests/README.md records the measured durations.
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        perses-greptimedb.class = "medium";
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        perses-greptimedb =
          let
            nodePkgs = fleetPkgs;
            reference = self.nixosConfigurations.magnetite.config;
            inherit (self.lib.otelCollectorSchema) databases;
            usersGenerator = reference.clan.core.vars.generators.greptimedb-users;
            referenceClient = reference.services.kanidm.provision.systems.oauth2.perses;
            schema = self.lib.otelCollectorSchema;
            vars = "/run/perses-test-vars";
            domain = "obs.scientistexperience.net";
            resourcesDir = ../nixos/perses/resources;
            testFolder = builtins.path {
              path = ./perses-greptimedb;
              name = "perses-test-provisioning";
            };
            readJSON = dir: name: lib.importJSON (dir + "/${name}");
            # Every Dashboard the module provisions, read from the files it
            # provisions from, so cases 3 to 5 expect exactly what the service
            # is given and a new view needs no edit here to be listed.
            provisioned = lib.filter (r: (r.kind or null) == "Dashboard") (
              map (readJSON resourcesDir) (lib.attrNames (builtins.readDir resourcesDir))
            );
            provisionedNames = map (d: d.metadata.name) provisioned;
            fleetNames = lib.sort lib.lessThan (
              map (d: d.metadata.name) (lib.filter (d: d.metadata.project == "fleet") provisioned)
            );
            # Case 14 runs every query of these views against the data the
            # test writes.
            queryChecked = [
              "delivery"
              "host-deployments"
              "host-health"
              "ironstar"
              "object-storage"
              "omnigraph"
              "request-steps"
              "requests"
              "totum"
            ];
            # The views case 14 does not run, each with its reason. A
            # provisioned view in neither list fails evaluation, so a new view
            # is placed by a decision rather than passing unchecked.
            notQueryChecked = { };
            placed = queryChecked ++ lib.attrNames notQueryChecked;
            unplaced = lib.subtractLists placed provisionedNames;
            unprovisioned = lib.subtractLists provisionedNames placed;
            inBoth = lib.intersectLists queryChecked (lib.attrNames notQueryChecked);
            dashboards = lib.listToAttrs (
              map (d: lib.nameValuePair d.metadata.name d) (
                lib.filter (d: lib.elem d.metadata.name queryChecked) provisioned
              )
            );
            # The delivery view as a server serves it when nixbot builds
            # orbifold and vanixiets.
            deliveryOfTwo = builtins.fromJSON (
              self.lib.persesViewText (
                self.lib.nixbotBuilds.onlyIn "cameronraysmith/vanixiets" self.lib.fleetConvergence
                // {
                  built = {
                    slug = "sciexp/orbifold";
                    attrPrefix = "";
                  };
                }
              ) (builtins.readFile (resourcesDir + "/dashboard-delivery.json"))
            );
            # The rows each delivery query returns over the fixture; a
            # query without an entry, or an entry without a query, fails
            # evaluation.
            deliveryExpected = lib.importJSON ./perses-greptimedb-fixture/delivery-expected.json;
            deliveryQueries = lib.concatLists (
              lib.mapAttrsToList (
                panel: p: lib.imap0 (i: _: "${panel}/${toString i}") p.spec.queries
              ) dashboards.delivery.spec.panels
            );
            unexpected = lib.subtractLists (lib.attrNames deliveryExpected) deliveryQueries;
            unqueried = lib.subtractLists deliveryQueries (lib.attrNames deliveryExpected);
            # The host-deployments view's list of servers, as committed and
            # with the fixture's in its place. hd-watch takes no releases, so
            # no panel may name it.
            deploymentServers = lib.mapAttrs (_: self.lib.persesConvergenceHosts) {
              committed = self.lib.fleetConvergence;
              fixture = {
                enrolled = map (name: "hd-${name}") [
                  "watch"
                  "back"
                  "boot"
                  "laptop"
                  "late"
                  "never"
                  "new"
                  "other"
                  "same"
                  "silent"
                  "turn"
                ];
                observeOnly = [ "hd-watch" ];
                laptops = [ "hd-laptop" ];
              };
            };
            committedSql = readJSON resourcesDir "globaldatasource-sql.json";
            openSql = readJSON ./perses-greptimedb "globaldatasource-sql-open.json";
            # Kanidm is absent, so its client is copied from magnetite for the
            # predicate's client clauses.
            client = {
              inherit (referenceClient)
                displayName
                originUrl
                originLanding
                preferShortUsername
                scopeMaps
                ;
            };
            credentialConsumers = [
              "greptimedb.service"
              "greptimedb-schema.service"
              "perses.service"
            ];
            json2pb =
              pkgs.writers.writePython3Bin "otlp-json-to-pb"
                {
                  libraries = [ pkgs.python3Packages.opentelemetry-proto ];
                }
                ''
                  import sys

                  from google.protobuf import json_format
                  from opentelemetry.proto.collector.metrics.v1 import metrics_service_pb2
                  from opentelemetry.proto.collector.trace.v1 import trace_service_pb2

                  request = {
                      "metrics": metrics_service_pb2.ExportMetricsServiceRequest,
                      "traces": trace_service_pb2.ExportTraceServiceRequest,
                  }[sys.argv[1]]()
                  json_format.Parse(sys.stdin.read(), request)
                  sys.stdout.buffer.write(request.SerializeToString())
                '';
          in
          assert lib.assertMsg (reference.services.greptimedb.databases == databases)
            "perses-greptimedb: magnetite does not declare flake.lib.otelCollectorSchema.databases: magnetite ${builtins.toJSON reference.services.greptimedb.databases}, flake data ${builtins.toJSON databases}";
          # Every provisioned view is query-checked or named with the reason it
          # is not, exactly once, and each name in the two lists is provisioned.
          assert lib.assertMsg (unplaced == [ ] && unprovisioned == [ ] && inBoth == [ ])
            "perses-greptimedb: place every provisioned dashboard in exactly one of queryChecked or notQueryChecked (with its reason); unplaced ${builtins.toJSON unplaced}, listed but not provisioned ${builtins.toJSON unprovisioned}, in both ${builtins.toJSON inBoth}";
          assert lib.assertMsg (unexpected == [ ] && unqueried == [ ])
            "perses-greptimedb: delivery-expected.json must hold exactly the delivery view's queries; without an entry ${builtins.toJSON unexpected}, without a query ${builtins.toJSON unqueried}";
          # The bypass control's datasource is the committed SQL datasource
          # without allowHeaders under another name, and nothing else.
          assert lib.assertMsg
            (
              openSql == lib.updateManyAttrsByPath [
                {
                  path = [
                    "metadata"
                    "name"
                  ];
                  update = _: "greptimedb-sql-open";
                }
                {
                  path = [
                    "spec"
                    "plugin"
                    "spec"
                    "proxy"
                    "spec"
                  ];
                  update = s: removeAttrs s [ "allowHeaders" ];
                }
              ] committedSql
            )
            "perses-greptimedb: globaldatasource-sql-open.json must be globaldatasource-sql.json without allowHeaders, named greptimedb-sql-open";
          pkgs.testers.runNixOSTest {
            name = "perses-greptimedb";
            requiredFeatures = {
              nixos-test = true;
              uid-range = true;
            };
            node.pkgs = lib.mkForce nodePkgs;
            containers.machine =
              { pkgs, ... }:
              {
                imports = [
                  self.modules.nixos.greptimedb
                  self.modules.nixos.perses
                ];
                system.stateVersion = lib.trivial.release;
                environment.systemPackages = [
                  pkgs.curl
                  pkgs.jq
                  pkgs.devloop-classify-builds
                  json2pb
                ];

                services.greptimedb = {
                  inherit databases;
                  tables.devloop = reference.services.greptimedb.tables.devloop;
                };

                # Credentials from magnetite's own users generator script, run
                # at boot, and a fixed-length throwaway encryption key; the
                # netrc files keep passwords out of the driver's command log.
                systemd.services.perses-test-vars = {
                  description = "Test credentials for the store and Perses";
                  requiredBy = credentialConsumers;
                  before = credentialConsumers;
                  path = [
                    pkgs.bash
                    pkgs.coreutils
                    pkgs.openssl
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
                    printf '%s' "$(openssl rand -hex 16)" > ${vars}/encryption-key
                  '';
                };
                systemd.services.greptimedb.serviceConfig.LoadCredential = [ "users:${vars}/users" ];
                systemd.services.greptimedb-schema.serviceConfig.LoadCredential = [
                  "admin-password:${vars}/admin-password"
                ];
                systemd.services.perses.serviceConfig.LoadCredential = [
                  "encryption-key:${vars}/encryption-key"
                  "perses-password:${vars}/perses-password"
                ];

                services.perses.settings = {
                  security.authentication.providers = lib.mkForce {
                    enable_native = true;
                    oidc = [ ];
                  };
                  provisioning.folders = [ "${testFolder}" ];
                };
                services.kanidm.provision.systems.oauth2.perses = client;

                services.nginx = {
                  enable = true;
                  recommendedProxySettings = true;
                  virtualHosts.${domain} = {
                    forceSSL = lib.mkForce false;
                    enableACME = lib.mkForce false;
                  };
                };

                # The cases expect the committed views.
                vanixiets.perses.convergence = self.lib.nixbotBuilds.onlyIn "cameronraysmith/vanixiets" self.lib.fleetConvergence;
                vanixiets.perses.acceptedServingFailures = [
                  "2: native login must be disabled"
                  "3: exactly one OIDC provider must be configured"
                  "9: the vhost must set forceSSL and enableACME"
                ];
              };
            testScript = ''
              import base64
              import copy
              import datetime as dt
              import hashlib
              import json
              import shlex
              import zoneinfo

              VARS = "${vars}"
              DOMAIN = "${domain}"
              PROMOTE = "${lib.concatStringsSep ";" schema.promotedResourceAttributes}"
              DASHBOARDS = json.loads(${builtins.toJSON (builtins.toJSON dashboards)})
              DELIVERY_OF_TWO = json.loads(${builtins.toJSON (builtins.toJSON deliveryOfTwo)})
              DEPLOYMENT_SERVERS = json.loads(${builtins.toJSON (builtins.toJSON deploymentServers)})
              DELIVERY_EXPECTED = json.loads(${builtins.toJSON (builtins.toJSON deliveryExpected)})
              # Every fleet dashboard the module provisions, from its resource files.
              PROVISIONED = json.loads(${builtins.toJSON (builtins.toJSON fleetNames)})
              # Old name to new name of each renamed view.
              MOVED_VIEWS = json.loads(${builtins.toJSON (builtins.toJSON self.lib.persesMovedViews)})
              # Provisioning runs as Perses starts; the list is complete well
              # within this, and a wrong list fails here, inside the class limit.
              PROVISIONING_WAIT_S = 10
              USER = json.loads(${builtins.toJSON (builtins.toJSON (readJSON ./perses-greptimedb "user-tester.json"))})
              LOGIN = USER["metadata"]["name"]
              PASSWORD = USER["spec"]["nativeProvider"]["password"]
              # A user record outside every provisioning folder, as Perses' sign-in writes one.
              SIGNED_IN = "signed-in"
              NGINX = "http://127.0.0.1"
              DIRECT = "http://127.0.0.1:8095"
              REFUSED = "you are not allowed to use this endpoint"
              # The store's PermissionDenied (GreptimeTeam/greptimedb@v1.2.1:
              # src/auth/src/error.rs:86-90), so a refusal is the store's own.
              NOT_AUTHORIZED = "User is not authorized to perform this action"
              ADMIN_AUTH = (
                  '-H "x-greptime-auth: Basic $(printf \'admin:%s\' "$(cat ${vars}/admin-password)" | base64 -w0)"'
              )

              cookie = ""


              def ok(message):
                  print(f"ok: {message}")


              def curl(url, *args, base=NGINX, auth=True, raw=""):
                  """Run curl in the container; return (status, body)."""
                  cmd = ["curl", "-sS", "--path-as-is", "-o", "/tmp/response", "-w", "%{http_code}"]
                  if base == NGINX:
                      cmd += ["-H", f"Host: {DOMAIN}"]
                  if auth and cookie:
                      cmd += ["-H", f"Cookie: {cookie}"]
                  cmd += list(args)
                  cmd.append(base + url)
                  line = shlex.join(cmd) + (" " + raw if raw else "")
                  status = int(machine.succeed(line))
                  return status, machine.succeed("cat /tmp/response")


              def session(name):
                  """Log in natively as name; return the session's Cookie header value."""
                  body = json.dumps({"login": name, "password": PASSWORD})
                  status = machine.succeed(
                      "curl -sS -o /dev/null -w '%{http_code}' -c /tmp/jar -H 'Content-Type: application/json' "
                      f"--data {shlex.quote(body)} {DIRECT}/api/auth/providers/native/login"
                  )
                  assert status == "200", status
                  pairs = []
                  for line in machine.succeed("cat /tmp/jar").splitlines():
                      fields = line.split("\t")
                      if len(fields) == 7 and (not line.startswith("#") or line.startswith("#HttpOnly_")):
                          pairs.append(f"{fields[5]}={fields[6]}")
                  assert pairs, "no session cookie"
                  return "; ".join(pairs)


              def login():
                  global cookie
                  cookie = session(LOGIN)


              def dashboards():
                  status, body = curl("/api/v1/projects/fleet/dashboards")
                  assert status == 200, (status, body)
                  return sorted(d["metadata"]["name"] for d in json.loads(body))


              def assert_provisioned(when):
                  """Poll the fleet list until it is PROVISIONED; fail with the list last seen."""
                  seen = []

                  def provisioned(_last):
                      seen[:] = dashboards()
                      return seen == PROVISIONED

                  try:
                      retry(provisioned, timeout=dt.timedelta(seconds=PROVISIONING_WAIT_S))
                  except Exception as error:
                      raise AssertionError(
                          f"{when}: fleet lists {seen} after {PROVISIONING_WAIT_S} s, expected {PROVISIONED}"
                      ) from error
                  return list(seen)


              def promql(path, query, base=NGINX, extra=()):
                  now = int(machine.succeed("date +%s"))
                  return curl(
                      f"/proxy/globaldatasources/greptimedb-promql{path}",
                      "--data-urlencode", f"query={query}",
                      "--data-urlencode", f"start={now - 900}",
                      "--data-urlencode", f"end={now}",
                      "--data-urlencode", "step=60",
                      *extra,
                      base=base,
                  )


              def sql(statement, datasource="greptimedb-sql", base=NGINX, raw=""):
                  return curl(
                      f"/proxy/globaldatasources/{datasource}/v1/sql",
                      "--data-urlencode", f"sql={statement}",
                      base=base,
                      raw=raw,
                  )


              def store_user(datasource, base, raw=""):
                  status, body = sql('SELECT current_user() AS "u"', datasource, base, raw)
                  assert status == 200, (datasource, base, status, body)
                  return json.loads(body)["output"][0]["records"]["rows"][0][0]


              def store_sql(statement, db, netrc="admin"):
                  out = machine.succeed(
                      f"curl -sS --fail-with-body --netrc-file {VARS}/{netrc}.netrc "
                      f"-H 'x-greptime-db-name: {db}' --data-urlencode {shlex.quote('sql=' + statement)} "
                      "http://127.0.0.1:4000/v1/sql"
                  )
                  return json.loads(out)["output"][0]


              def views_failures(views):
                  """Every committed query through its datasource; the failures.

                  An SQL query that bins with date_bin must return at least
                  two rows, one per bin of the devloop fixture's first and
                  third day, so a query that stops binning fails. A tile's
                  PromQL query answers -1 when its series are absent, so that
                  fails as an empty answer does.
                  """
                  now_ms = int(machine.succeed("date +%s").strip()) * 1000
                  failures = []
                  for view in views.values():
                      asked = [(panel_name, query["spec"]["plugin"]) for panel_name, panel in view["spec"]["panels"].items() for query in panel["spec"]["queries"]]
                      marks = [(f"mark {index}", mark["plugin"]) for index, mark in enumerate(view["spec"].get("annotations", []))]
                      for panel_name, plugin in asked + marks:
                          spec = plugin["spec"]
                          text = (spec["query"] if "query" in spec else spec["expr"]).replace("$host_name", ".*").replace("$bucket", ".*")
                          text = text.replace("$environment", "staging").replace("$app", "totum").replace("$trace", REQUEST_TRACES["failed"])
                          text = text.replace("$__from", str(now_ms - 30 * 86400 * 1000))
                          text = text.replace("$__to", str(now_ms + 86400 * 1000))
                          name = spec["datasource"]["name"]
                          if plugin["kind"] in ("PrometheusTimeSeriesQuery", "PrometheusPromQLAnnotation"):
                              status, body = curl(
                                  f"/proxy/globaldatasources/{name}/api/v1/query",
                                  "--data-urlencode", f"query={text}",
                              )
                              good = (
                                  status == 200
                                  and json.loads(body).get("status") == "success"
                                  and len(json.loads(body)["data"]["result"]) > 0
                                  and all(float(s["value"][1]) != -1 for s in json.loads(body)["data"]["result"])
                              )
                          else:
                              status, body = curl(
                                  f"/proxy/globaldatasources/{name}/v1/sql",
                                  "--data-urlencode", f"sql={text}",
                              )
                              minimum = 2 if "date_bin(" in spec["query"] else 1
                              good = status == 200 and len(json.loads(body)["output"][0]["records"]["rows"]) >= minimum
                          if not good:
                              failures.append((view["metadata"]["name"], panel_name, text, status, body[:300]))
                  return failures


              def emit_fleet(host):
                  """OTLP gauges for every series the host-health, object-storage and omnigraph views read, written as collector."""
                  now = int(machine.succeed("date +%s").strip())
                  times = [now - 840 + 30 * i for i in range(29)]

                  def attrs(pairs):
                      return [{"key": k, "value": {"stringValue": v}} for k, v in pairs.items()]

                  def metric(name, points):
                      return {"name": name, "gauge": {"dataPoints": points}}

                  def series(value, labels=None):
                      return [
                          {"asDouble": float(value(i)), "timeUnixNano": str(t * 1_000_000_000), "attributes": attrs(labels or {})}
                          for i, t in enumerate(times)
                      ]

                  def resource(extra, metrics):
                      return {
                          "resource": {"attributes": attrs({"host.name": host, **extra})},
                          "scopeMetrics": [{"scope": {"name": "perses-greptimedb"}, "metrics": metrics}],
                      }

                  host_metrics = [
                      metric("system_memory_usage_bytes", series(lambda i: 4e9, {"state": "used"}) + series(lambda i: 2e9, {"state": "free"})),
                      metric("system_linux_memory_available_bytes", series(lambda i: 8e9)),
                      metric("system_paging_usage_bytes", series(lambda i: 1e8, {"state": "used"}) + series(lambda i: 9e8, {"state": "free"})),
                      metric("node_vmstat_oom_kill", series(lambda i: i)),
                      metric(
                          "system_filesystem_usage_bytes",
                          series(lambda i: 5e9, {"mountpoint": "/", "state": "used"})
                          + series(lambda i: 5e9, {"mountpoint": "/", "state": "free"}),
                      ),
                      metric(
                          "node_zfs_zpool_state",
                          series(lambda i: 1, {"zpool": "zroot", "state": "online"})
                          + series(lambda i: 0, {"zpool": "zroot", "state": "degraded"}),
                      ),
                      metric("node_zfs_arc_size", series(lambda i: 3e9)),
                      metric("node_zfs_arc_c_min", series(lambda i: 1e9)),
                      metric("node_zfs_arc_c_max", series(lambda i: 8e9)),
                      metric("node_zfs_arc_hits", series(lambda i: 1000 * i)),
                      metric("node_zfs_arc_misses", series(lambda i: 10 * i)),
                      metric("up", series(lambda i: 1, {"job": "node"}) + series(lambda i: 1, {"job": "smartctl"})),
                      metric("smartctl_device_critical_warning_total", series(lambda i: 0, {"device": "nvme0"})),
                      metric("smartctl_device_percentage_used_total", series(lambda i: 3, {"device": "nvme0"})),
                      # The evaluation host's memory budget.
                      metric(
                          "vanixiets_unit_memory_current_bytes",
                          series(lambda i: 3e8, {"unit": "nixbot.service"})
                          + series(lambda i: 6e8, {"unit": "system.slice"}),
                      ),
                      metric("vanixiets_unit_memory_peak_bytes", series(lambda i: 9e8, {"unit": "nixbot.service"})),
                      metric("vanixiets_zram_orig_data_bytes", series(lambda i: 5e9)),
                      metric("vanixiets_zram_compr_data_bytes", series(lambda i: 5e8)),
                      metric("vanixiets_zram_mem_used_bytes", series(lambda i: 6e8)),
                  ]
                  # zpool-probe's series, which the view's pool, pool error
                  # and dataset quota panels read, go in a request of their
                  # own, as omnigraph-probe's below, under the driver's
                  # 128 KiB cap.
                  zfs_metrics = [
                      metric("vanixiets_zpool_capacity_ratio", series(lambda i: 0.54, {"zpool": "zroot"})),
                      metric("vanixiets_zpool_fragmentation_ratio", series(lambda i: 0.7, {"zpool": "zroot"})),
                      metric("vanixiets_zpool_data_errors", series(lambda i: 1, {"zpool": "zroot"})),
                      metric("vanixiets_zpool_device_errors", series(lambda i: 0, {"zpool": "zroot"})),
                      metric("vanixiets_zpool_scrub_end_timestamp_seconds", series(lambda i: times[0] - 3600, {"zpool": "zroot"})),
                      metric("vanixiets_zpool_scrub_errors", series(lambda i: 0, {"zpool": "zroot"})),
                      metric("vanixiets_zfs_dataset_used_bytes", series(lambda i: 1.5e11, {"dataset": "zroot/root/nix"})),
                      metric("vanixiets_zfs_dataset_quota_bytes", series(lambda i: 2.5e11, {"dataset": "zroot/root/nix"})),
                      metric("vanixiets_zfs_dataset_snapshots_used_bytes", series(lambda i: 3e9, {"dataset": "zroot/root/nix"})),
                  ]
                  # What the omnigraph view reads goes in a request of its own:
                  # the driver passes each command as one argument, which Linux
                  # caps at 128 KiB, and one payload of every series exceeds it.
                  # This request holds omnigraph-probe's series,
                  # omnigraph-server's memory and the graph backup's stamp.
                  omnigraph_metrics = [
                      metric("vanixiets_unit_memory_current_bytes", series(lambda i: 2e8, {"unit": "omnigraph-server.service"})),
                      metric("vanixiets_unit_memory_peak_bytes", series(lambda i: 3e8, {"unit": "omnigraph-server.service"})),
                      metric("vanixiets_omnigraph_ready", series(lambda i: 1)),
                      metric(
                          "vanixiets_omnigraph_graphs",
                          series(lambda i: 2, {"state": "served"})
                          + series(lambda i: 2, {"state": "ready"})
                          + series(lambda i: 0, {"state": "loading"})
                          + series(lambda i: 0, {"state": "blocked"}),
                      ),
                      metric("vanixiets_omnigraph_start_to_ready_seconds", series(lambda i: 3.5)),
                      metric("vanixiets_omnigraph_graph_reads_ok", series(lambda i: 1)),
                      metric("vanixiets_omnigraph_graph_entities", series(lambda i: 120, {"graph": "cookbook-a"})),
                      metric("vanixiets_omnigraph_graph_manifest_version", series(lambda i: 4, {"graph": "cookbook-a"})),
                      metric("vanixiets_omnigraph_graph_storage_format", series(lambda i: 17, {"graph": "cookbook-a"})),
                      metric("vanixiets_omnigraph_dataset_used_bytes", series(lambda i: 5e6)),
                      metric("vanixiets_omnigraph_dataset_quota_bytes", series(lambda i: 2e10)),
                      metric("vanixiets_omnigraph_dataset_snapshots", series(lambda i: 8)),
                      metric("vanixiets_omnigraph_lock_recoveries_total", series(lambda i: 0)),
                      metric("vanixiets_omnigraph_backup_last_success_timestamp_seconds", series(lambda i: now - 7200)),
                  ]

                  def post(payload):
                      machine.succeed(f"cat > /tmp/fleet.json <<'EOF'\n{json.dumps(payload)}\nEOF")
                      machine.succeed(
                          "otlp-json-to-pb metrics < /tmp/fleet.json > /tmp/fleet.pb && "
                          f"curl -sS --fail-with-body --netrc-file {VARS}/collector.netrc "
                          "-H 'Content-Type: application/x-protobuf' -H 'x-greptime-db-name: fleet' "
                          f"-H {shlex.quote('x-greptime-otlp-metric-promote-resource-attrs: ' + PROMOTE)} "
                          "--data-binary @/tmp/fleet.pb http://127.0.0.1:4000/v1/otlp/v1/metrics"
                      )

                  post(
                      {
                          "resourceMetrics": [
                              resource({}, host_metrics),
                              resource({"process.executable.name": "greptime"}, [metric("process_memory_usage_bytes", series(lambda i: 2e8))]),
                              resource({"process.executable.name": "perses"}, [metric("process_memory_usage_bytes", series(lambda i: 7e7))]),
                              resource(
                                  {"systemd.unit.name": "demo-failed.service"},
                                  [
                                      metric(
                                          "systemd_unit_state",
                                          series(lambda i: 1, {"systemd_unit_active_state": "failed"})
                                          + series(lambda i: 0, {"systemd_unit_active_state": "active"}),
                                      )
                                  ],
                              ),
                              resource({"systemd.unit.name": "demo.service"}, [metric("systemd_service_restarts_total", series(lambda i: i))]),
                          ]
                      }
                  )
                  post({"resourceMetrics": [resource({}, omnigraph_metrics)]})
                  post({"resourceMetrics": [resource({}, zfs_metrics)]})
                  # comin's exporter, which no host of this test runs.
                  comin_metrics = [
                      metric(f"comin_last_{step}_failed", series(lambda i: 0)) for step in ("fetch", "eval", "build", "deployment")
                  ] + [metric("up", series(lambda i: 1, {"job": "comin"}))]
                  post({"resourceMetrics": [resource({}, comin_metrics)]})
                  # A release that this host does not take, as the gate reports it.
                  waiting = metric("${self.lib.fleetConvergence.waitingSeries}", series(lambda i: now - 1800, {"code": "hold"}))
                  post({"resourceMetrics": [resource({}, [waiting])]})
                  # nix-grpc-daemon's in-flight calls, which the remote builds
                  # panel reads by kind.
                  post(
                      {
                          "resourceMetrics": [
                              resource(
                                  {},
                                  [
                                      metric(
                                          "nix_grpc_inflight",
                                          series(lambda i: 1, {"kind": "BuildDerivation"}) + series(lambda i: 0, {"kind": "FetchNars"}),
                                      )
                                  ],
                              )
                          ]
                      }
                  )
                  # r2-usage-poller's series each hour of eight days, since
                  # the object-storage view looks a week back. One request
                  # for each name stays under the driver's cap. nix-cache
                  # holds 190 GB, 197 GB from six days ago, 200 GB for the
                  # last two days, and 0.4 GB of metadata; the last poll
                  # found nothing and stored 0. Its class A operations come to
                  # 2.5 million, 4000 more each hour and 8000 in the last two
                  # days. archive keeps 10 GB and 5 million class B operations.
                  # The billing period ends in ten days.
                  def cache_bytes(ago):
                      return 0 if ago == 0 else 200e9 if ago <= 48 else 197e9 if ago <= 144 else 190e9

                  def hourly(value, labels):
                      return [
                          {"asDouble": float(value(ago)), "timeUnixNano": str((now - 3600 * ago) * 1_000_000_000), "attributes": attrs(labels)}
                          for ago in range(196, -1, -1)
                      ]

                  cache, archive = {"bucket": "nix-cache"}, {"bucket": "archive"}
                  for metrics in (
                      [metric("vanixiets_r2_bucket_payload_bytes", hourly(cache_bytes, cache) + hourly(lambda ago: 10e9, archive))],
                      [metric("vanixiets_r2_bucket_metadata_bytes", hourly(lambda ago: 4e8 if ago else 0, cache) + hourly(lambda ago: 0, archive))],
                      [
                          metric(
                              "vanixiets_r2_operations",
                              hourly(lambda ago: 2.5e6 - 4000 * ago - 4000 * min(ago, 48), {**cache, "class": "A"})
                              + hourly(lambda ago: 5e6, {**archive, "class": "B"}),
                          )
                      ],
                      [
                          metric("vanixiets_r2_bucket_objects", series(lambda i: 1000, cache) + series(lambda i: 20, archive)),
                          metric("vanixiets_r2_bucket_pending_uploads", series(lambda i: 0, cache) + series(lambda i: 0, archive)),
                          metric("vanixiets_r2_billing_period_start_timestamp_seconds", series(lambda i: now - 20 * 86400)),
                          metric("vanixiets_r2_billing_period_end_timestamp_seconds", series(lambda i: now + 10 * 86400)),
                      ],
                  ):
                      post({"resourceMetrics": [resource({}, metrics)]})


              ${builtins.readFile ./perses-greptimedb-fixture/delivery.py}


              ${builtins.readFile ./perses-greptimedb-fixture/two_repositories.py}


              ${builtins.readFile ./perses-greptimedb-fixture/host_deployments.py}


              ${builtins.readFile ./perses-greptimedb-fixture/ironstar.py}


              ${builtins.readFile ./perses-greptimedb-fixture/requests.py}


              def emit_ironstar(now):
                  """The ironstar fixture into app, as the ingress collector writes it."""
                  for payload in ironstar_payloads(now):
                      machine.succeed(f"cat > /tmp/fleet.json <<'EOF'\n{json.dumps(payload)}\nEOF")
                      machine.succeed(
                          "otlp-json-to-pb metrics < /tmp/fleet.json > /tmp/fleet.pb && "
                          f"curl -sS --fail-with-body --netrc-file {VARS}/collector.netrc "
                          "-H 'Content-Type: application/x-protobuf' -H 'x-greptime-db-name: app' "
                          f"-H {shlex.quote('x-greptime-otlp-metric-promote-resource-attrs: ' + PROMOTE)} "
                          "--data-binary @/tmp/fleet.pb http://127.0.0.1:4000/v1/otlp/v1/metrics"
                      )


              def emit_requests(now):
                  """The requests fixture into app, as the ingress collector writes it."""
                  machine.succeed(f"cat > /tmp/spans.json <<'EOF'\n{json.dumps(requests_payload(now))}\nEOF")
                  machine.succeed(
                      "otlp-json-to-pb traces < /tmp/spans.json > /tmp/spans.pb && "
                      f"curl -sS --fail-with-body --netrc-file {VARS}/collector.netrc "
                      "-H 'Content-Type: application/x-protobuf' -H 'x-greptime-db-name: app' "
                      "-H 'x-greptime-trace-table-name: span' -H 'x-greptime-pipeline-name: greptime_trace_v1' "
                      "-H 'x-greptime-hints: trace_table_partitions=1' "
                      "--data-binary @/tmp/spans.pb http://127.0.0.1:4000/v1/otlp/v1/traces"
                  )


              def emit_devloop():
                  """The delivery fixture into devloop, written as collector."""
                  for statement in delivery_fixture(BASE):
                      store_sql(statement, "devloop", netrc="collector")


              def over(text, first, last):
                  """A query over the range from `first` to `last`, in hours after BASE."""
                  return text.replace("$__from", str(BASE * 1000 + round(first * 3600000))).replace("$__to", str(BASE * 1000 + round(last * 3600000)))


              def delivery_rows(key, text, first=0.0, last=72.0):
                  """One delivery query's rows through greptimedb-sql."""
                  status, body = sql(over(text, first, last))
                  assert status == 200, (key, status, body[:300])
                  return json.loads(body)["output"][0]["records"]["rows"]


              def queries_of(view, dashboards=DASHBOARDS):
                  """The view's SQL queries by <panel>/<index>."""
                  return {
                      f"{panel_name}/{index}": query["spec"]["plugin"]["spec"]["query"]
                      for panel_name, panel in dashboards[view]["spec"]["panels"].items()
                      for index, query in enumerate(panel["spec"]["queries"])
                      if query["spec"]["plugin"]["kind"] == "GreptimeDBTimeSeriesQuery"
                  }


              start_all()
              machine.wait_for_unit("greptimedb.service")
              machine.wait_until_succeeds(
                  "curl -sf http://127.0.0.1:4000/health", timeout=dt.timedelta(minutes=2)
              )
              machine.wait_for_unit("greptimedb-schema.service")
              machine.wait_for_unit("perses.service")
              machine.wait_for_unit("nginx.service")
              machine.wait_until_succeeds(
                  f"[ \"$(curl -s -o /dev/null -w '%{{http_code}}' {DIRECT}/api/v1/projects)\" = 401 ]",
                  timeout=dt.timedelta(minutes=3),
              )
              host = machine.succeed("hostname").strip()
              # The UTC midnight three days back; the fixture's hours count from
              # it and the expectation cases read [BASE, BASE + 3 d).
              BASE = (int(machine.succeed("date +%s").strip()) // DAY - 3) * DAY
              emit_fleet(host)

              with subtest("0: over empty tables the delivery and host-deployments views say that nothing is known"):
                  end_ms = (BASE + 3 * DAY) * 1000
                  want = {key: [] for key in queries_of("delivery")}
                  want |= delivery_without_rows(end_ms, -1.0, "unknown", -1.0, "unknown")
                  want["build-repositories/0"] = [[0, "unknown", 0, end_ms]]
                  for key, text in queries_of("delivery").items():
                      got = store_sql(over(text, 0, 72), "devloop", netrc="perses")["records"]["rows"]
                      assert rows_equal(got, want[key]), (key, got, want[key])
                  want = deployments_without_rows(end_ms)
                  for key, text in deployment_queries().items():
                      got = store_sql(over(text, 0, 72), "devloop", netrc="perses")["records"]["rows"]
                      assert rows_equal(got, want[key]), (key, got, want[key])
                  ok("no chart has a day, and each table and tile says unknown or has no row")

              emit_devloop()
              NOW = int(machine.succeed("date +%s").strip())
              for statement in deployments_fixture(NOW):
                  store_sql(statement, "devloop", netrc="collector")
              emit_ironstar(NOW)
              emit_requests(NOW)
              machine.wait_until_succeeds(
                  f"curl -sf --netrc-file {VARS}/perses.netrc -H 'x-greptime-db-name: fleet' "
                  "--data-urlencode 'query=system_memory_usage_bytes' "
                  "http://127.0.0.1:4000/v1/prometheus/api/v1/query | jq -e '.data.result | length > 0'",
                  timeout=dt.timedelta(minutes=2),
              )

              with subtest("1: a request without a session is refused"):
                  status, _ = curl("/api/v1/projects", auth=False)
                  assert status == 401, status
                  ok("GET /api/v1/projects without a session answers 401")

              with subtest("2: the provisioned user logs in"):
                  login()
                  ok("native login as the provisioned user answers 200")

              with subtest("3: the provisioned set is exactly the committed views"):
                  ok(f"fleet lists {assert_provisioned('before the restart')}")

              with subtest("4: after a restart a planted view is gone and a sign-in record is kept"):
                  # A small view, since Linux caps an argument at 128 KiB.
                  planted = copy.deepcopy(DASHBOARDS["omnigraph"])
                  planted["metadata"]["name"] = "planted"
                  machine.succeed(
                      "install -d /var/lib/perses/db/dashboards/fleet && "
                      f"cat > /var/lib/perses/db/dashboards/fleet/planted.json <<'EOF'\n{json.dumps(planted)}\nEOF"
                  )
                  machine.succeed("chown -R --reference=/var/lib/perses/db /var/lib/perses/db/dashboards")
                  assert "planted" in dashboards(), dashboards()
                  ok("the planted view is listed before the restart")
                  # A user record that no provisioning folder holds, written to
                  # users/ as sign-in writes one, with the tester's stored hash.
                  machine.succeed(
                      "cd /var/lib/perses/db/users && "
                      f"jq '.metadata.name = \"{SIGNED_IN}\"' {LOGIN}.json > {SIGNED_IN}.json && "
                      f"chown --reference={LOGIN}.json {SIGNED_IN}.json"
                  )
                  signed_in = session(SIGNED_IN)
                  machine.succeed("systemctl restart perses.service")
                  machine.wait_for_unit("perses.service")
                  machine.wait_until_succeeds(
                      f"[ \"$(curl -s -o /dev/null -w '%{{http_code}}' {DIRECT}/api/v1/projects)\" = 401 ]",
                      timeout=dt.timedelta(minutes=3),
                  )
                  status, body = curl("/api/v1/user/whoami", "-H", f"Cookie: {signed_in}", auth=False)
                  assert status == 200 and json.loads(body)["metadata"]["name"] == SIGNED_IN, (status, body)
                  ok(f"the session {SIGNED_IN} opened before the restart answers whoami 200 after it")
                  login()
                  ok(f"after the restart fleet lists {assert_provisioned('after the restart')}")

              with subtest("5: dashboard writes are refused"):
                  # The path the writes name exists: a read of it answers 200,
                  # so a refusal below is the method's, not a missing route's.
                  status, text = curl("/api/v1/projects/fleet/dashboards/host-health")
                  assert status == 200 and json.loads(text)["metadata"]["name"] == "host-health", (status, text)
                  ok("GET /api/v1/projects/fleet/dashboards/host-health answers 200")
                  body = shlex.quote(json.dumps(DASHBOARDS["host-health"]))
                  for method, path in [
                      ("POST", "/api/v1/projects/fleet/dashboards"),
                      ("PUT", "/api/v1/projects/fleet/dashboards/host-health"),
                      ("DELETE", "/api/v1/projects/fleet/dashboards/host-health"),
                  ]:
                      status, text = curl(path, "-X", method, "-H", "Content-Type: application/json", raw=f"--data {body}" if method != "DELETE" else "")
                      # Perses under security.readonly answers 405 to every write.
                      assert status == 405, (method, status, text)
                      ok(f"{method} {path} answers {status}")
                  assert dashboards() == PROVISIONED, dashboards()
                  ok("the provisioned set is unchanged")

              with subtest("6: PromQL reads through greptimedb-promql"):
                  status, body = promql("/api/v1/query_range", "system_memory_usage_bytes")
                  result = json.loads(body)["data"]["result"]
                  assert status == 200 and result and all(s["metric"].get("host_name") == host for s in result), (status, body)
                  ok(f"query_range returns {len(result)} series with host_name {host}")
                  # GreptimeDB answers label values only with match[], which the
                  # view's variable sends from its matchers.
                  status, body = curl(
                      "/proxy/globaldatasources/greptimedb-promql/api/v1/label/host_name/values",
                      "--get",
                      "--data-urlencode", "match[]=system_memory_usage_bytes",
                  )
                  assert status == 200 and host in json.loads(body)["data"], (status, body)
                  ok(f"label values of host_name over system_memory_usage_bytes include {host}")
                  status, body = curl("/proxy/globaldatasources/greptimedb-promql/api/v1/metadata")
                  assert status == 200, (status, body)
                  kinds = [entry["type"] for entry in json.loads(body)["data"].get("system_memory_usage_bytes", [])]
                  assert kinds == ["gauge"], (kinds, body)
                  ok("metadata names system_memory_usage_bytes a gauge")

              with subtest("7: a caller's database header is overwritten"):
                  status, body = promql("/api/v1/query_range", "system_memory_usage_bytes", extra=("-H", "x-greptime-db-name: devloop"))
                  result = json.loads(body)["data"]["result"]
                  assert status == 200 and result, (status, body)
                  ok("with x-greptime-db-name: devloop the query still returns the fleet series")

              with subtest("8: SQL reads through greptimedb-sql, and the store refuses an INSERT"):
                  count = 'SELECT count(*) FROM "devloop"."ci_build"'
                  status, body = sql(count)
                  assert status == 200 and json.loads(body)["output"][0]["records"]["rows"][0][0] == 21, (status, body)
                  ok("a qualified devloop count returns the 21 rows written")
                  insert = 'INSERT INTO "devloop"."ci_build" ("build_id", "finished_at") VALUES (99, now())'
                  refused, body = sql(insert)
                  assert refused == 403 and NOT_AUTHORIZED in body, (refused, body)
                  print(f"INSERT through greptimedb-sql: {refused} {body.strip()}")
                  status, body = sql(count)
                  assert json.loads(body)["output"][0]["records"]["rows"][0][0] == 21, body
                  ok(f"the store refuses the INSERT with {refused} and the count is unchanged")

              with subtest("9: routes outside the anchored patterns are refused by Perses"):
                  for path in [
                      "/api/v1/admin/tsdb/delete_series",
                      "/api/v1/query/../../../../v1/sql",
                      "/x/api/v1/query",
                      "/api/v1/admin/tsdb/delete_series/api/v1/series",
                      "/api/v1/metadata",
                  ]:
                      status, body = curl(
                          f"/proxy/globaldatasources/greptimedb-promql{path}",
                          "--data-urlencode", "match[]=system_memory_usage_bytes",
                          "--data-urlencode", "sql=SELECT 1",
                      )
                      assert status == 403 and REFUSED in body, (path, status, body)
                      ok(f"POST {path} answers 403 from Perses' endpoint check, before any request to the store")
                  for path in ["/api/v1/status/buildinfo", "/api/v1/metadata/x", "/x/api/v1/metadata"]:
                      status, body = curl(f"/proxy/globaldatasources/greptimedb-promql{path}")
                      assert status == 403 and REFUSED in body, (path, status, body)
                      ok(f"GET {path} answers 403 from Perses' endpoint check, before any request to the store")
                  status, body = promql("/api/v1/query", "system_memory_usage_bytes")
                  assert status == 200 and json.loads(body)["data"]["result"], body
                  ok("the fleet series are still stored")

              with subtest("10, 11: a caller's x-greptime-auth reaches the store as perses"):
                  assert store_user("greptimedb-sql", NGINX) == "perses"
                  for base, where in [(NGINX, "through nginx"), (DIRECT, "sent directly to Perses")]:
                      user = store_user("greptimedb-sql", base, ADMIN_AUTH)
                      assert user == "perses", (where, user)
                      ok(f"with the admin x-greptime-auth {where}, greptimedb-sql reaches the store as {user}")
                      status, body = sql('INSERT INTO "devloop"."ci_build" ("build_id", "finished_at") VALUES (98, now())', base=base, raw=ADMIN_AUTH)
                      assert status == 403 and NOT_AUTHORIZED in body, (where, status, body)
                      ok(f"an INSERT with the admin x-greptime-auth {where} is refused by the store with {status}")

              with subtest("12: negative control: without allowHeaders the bypass reaches the store as admin"):
                  user = store_user("greptimedb-sql-open", DIRECT, ADMIN_AUTH)
                  assert user == "admin", user
                  ok("bypass reached the store as admin")
                  user = store_user("greptimedb-sql-open", NGINX, ADMIN_AUTH)
                  assert user == "perses", user
                  ok("through nginx the same request reaches the store as perses: the strip works on its own")

              with subtest("13: /metrics is hidden at the vhost"):
                  status, _ = curl("/metrics", auth=False)
                  assert status == 404, status
                  status, _ = curl("/metrics", auth=False, base=DIRECT)
                  assert status == 200, status
                  ok("/metrics answers 404 through nginx and 200 directly")

              with subtest("14: every query-checked view's query succeeds"):
                  failures = views_failures(DASHBOARDS)
                  assert failures == [], json.dumps(failures, indent=1)
                  count = sum(len(p["spec"]["queries"]) for v in DASHBOARDS.values() for p in v["spec"]["panels"].values())
                  binned = sum("date_bin(" in q["spec"]["plugin"]["spec"]["query"] for v in DASHBOARDS.values() for p in v["spec"]["panels"].values() for q in p["spec"]["queries"])
                  ok(f"all {count} committed queries succeed, every PromQL query returns series, and each of the {binned} date_bin queries returns two bins")
                  for panel_name in ("memory", "tile-disks"):
                      mutant = copy.deepcopy(DASHBOARDS["host-health"])
                      first = mutant["spec"]["panels"][panel_name]["spec"]["queries"][0]["spec"]["plugin"]["spec"]
                      first["query"] = first["query"].replace("system_linux_memory_available_bytes", "nope").replace("system_filesystem_usage_bytes", "nope")
                      failures = views_failures({"host-health": mutant})
                      assert [f[1] for f in failures] == [panel_name], failures
                  ok("views case rejects a view with one absent series, in a chart and in a tile")

              with subtest("15: the home page carries the configured information"):
                  rendered = json.loads(machine.succeed("cat /run/perses/config.yaml"))["frontend"]
                  status, body = curl("/api/config")
                  served = json.loads(body)["frontend"]
                  assert status == 200 and rendered["information"] and served["information"] == rendered["information"], (status, body)
                  assert served["important_dashboards"] == rendered["important_dashboards"] and served["explorer"]["enable"], body
                  ok("/api/config serves the home page's text and views and the page for one's own queries")

              with subtest("16: every delivery query returns its expected rows, and each mutant changes them"):
                  end = BASE + 3 * DAY
                  expected = delivery_expected(DELIVERY_EXPECTED, BASE, end)
                  queries = queries_of("delivery")
                  broken = attribute_bound_broken(queries)
                  assert broken == [], f"queries reading ci_attribute beyond {ATTRIBUTE_READER} within $__from and $__to: {broken}"
                  ok(f"only {ATTRIBUTE_READER} reads ci_attribute, and only between $__from and $__to")
                  unbounded = dict(queries, **{ATTRIBUTE_READER: queries[ATTRIBUTE_READER].replace(ATTRIBUTE_BOUND, '"finished_at" >= to_timestamp_millis($__from)', 1)})
                  assert attribute_bound_broken(unbounded) == [ATTRIBUTE_READER], "mutant unboundedAttributeScan accepted"
                  reader = dict(queries, **{"queue-wait/1": queries["queue-wait/1"].replace('"devloop"."mq_event"', '"devloop"."ci_attribute"')})
                  assert attribute_bound_broken(reader) == ["queue-wait/1"], "mutant laneReadsAttributes accepted"
                  print("mutants unboundedAttributeScan and laneReadsAttributes rejected by the ci_attribute bound")
                  # The classification not yet run: two builds without a
                  # repository, and the ironstar one among them not counted
                  # as ironstar's; build 102 without its number and 108
                  # without its commit, so both fall in the main lane.
                  skipped = delivery_rows("build-repositories/0", queries["build-repositories/0"])
                  assert not rows_equal(skipped, expected["build-repositories/0"]), skipped
                  print(f"mutant skipClassification rejected: build-repositories/0 returns {skipped}")
                  skipped = delivery_rows("ci-failure-ratio/1", queries["ci-failure-ratio/1"])
                  assert not rows_equal(skipped, expected["ci-failure-ratio/1"]), skipped
                  print(f"mutant skipLaneClassification rejected: ci-failure-ratio/1 returns {skipped}")
                  print(machine.succeed(f"devloop-classify-builds --password-file {VARS}/admin-password"))
                  differing = {}
                  for key, text in queries.items():
                      got = delivery_rows(key, text)
                      if not rows_equal(got, expected[key]):
                          differing[key] = {"got": got, "expected": expected[key]}
                  assert differing == {}, json.dumps(differing, indent=1)
                  ok(f"all {len(queries)} delivery queries return their expected rows")
                  for name, (key, old, new) in DELIVERY_MUTANTS.items():
                      assert old in queries[key], f"mutant {name} finds nothing to replace in {key}"
                      got = delivery_rows(key, queries[key].replace(old, new))
                      assert not rows_equal(got, expected[key]), f"mutant {name} accepted: {key} returns {got}"
                      print(f"mutant {name} rejected: {key} returns {got}")
                  first, last = QUIET_HOURS
                  quiet = delivery_without_rows(BASE * 1000 + round(last * 3600000), -2.0, "none merged", -2.0, "none")
                  for key, want in quiet.items():
                      got = delivery_rows(key, queries[key], first, last)
                      assert rows_equal(got, want), (key, got, want)
                  ok("over hours without a merge or a build of this repository the tables and tiles say so")
                  for statement in two_repositories_fixture(BASE):
                      store_sql(statement, "devloop", netrc="collector")
                  # The view of vanixiets' builds alone gives orbifold's merge
                  # no first build.
                  key = "tile-build/0"
                  only = " WHERE b.\"project\" = 'cameronraysmith/vanixiets') AS k"
                  assert only in queries[key], queries[key]
                  got = delivery_rows(key, queries[key], *UNLINKED_HOURS)
                  assert got[0][1] == -2.0, got
                  got = delivery_rows(key, queries[key].replace(only, ") AS k"), *UNLINKED_HOURS)
                  assert got[0][1] != -2.0, f"mutant firstBuildAnyProject accepted: {got}"
                  queries = queries_of("delivery", {"delivery": DELIVERY_OF_TWO})
                  both = {}
                  for key, ((first, last), encoded) in TWO_REPOSITORIES_EXPECTED.items():
                      both[key] = delivery_expected({key: encoded}, BASE, BASE + last * 3600)[key]
                      got = delivery_rows(key, queries[key], first, last)
                      assert rows_equal(got, both[key]), (key, got, both[key])
                  for name, (key, old, new) in TWO_REPOSITORIES_MUTANTS.items():
                      assert old in queries[key], f"mutant {name} finds nothing to replace in {key}"
                      got = delivery_rows(key, queries[key].replace(old, new), *TWO_REPOSITORIES_EXPECTED[key][0])
                      assert not rows_equal(got, both[key]), f"mutant {name} accepted: {key} returns {got}"
                      print(f"mutant {name} rejected: {key} returns {got}")
                  key = "tile-deploy/0"
                  got = delivery_rows(key, queries[key], *UNLINKED_HOURS)
                  assert got[0][1] == -1.0, f"a merge whose deployment nothing records reads as {got}"
                  got = delivery_rows(key, queries[key], *UNDEPLOYED_HOURS)
                  assert got[0][1] == -2.0, f"a merge that no server runs reads as {got}"
                  got = delivery_rows("recent-changes/0", queries["recent-changes/0"], *UNDEPLOYED_HOURS)
                  assert [row[2:3] + row[7:10] for row in got] == [["vanixiets #5012", "not yet", "not yet", 0]], got
                  for statement in exports_fixture(BASE):
                      store_sql(statement, "devloop", netrc="collector")
                  changes = "recent-changes/0"
                  span = TWO_REPOSITORIES_EXPECTED[changes][0]
                  text = queries[changes]

                  def orbifold_changes(text):
                      return [row[2:3] + row[7:10] for row in delivery_rows(changes, text, *span) if row[2].startswith("orbifold")]

                  want = delivery_expected({changes: EXPORTS_CHANGES}, BASE, 0)[changes]
                  assert orbifold_changes(text) == want, (orbifold_changes(text), want)
                  others = [row for row in delivery_rows(changes, text, *span) if not row[2].startswith("orbifold")]
                  assert others == both[changes][:4], others
                  for name, old, new in [
                      ("exportedByAnyMerge", ' AND l."exported" = (p."changed" IS NOT NULL)', ""),
                      ("unchangedNotRecorded", "WHEN NOT p.\"changed\" THEN 'servers unchanged' ", ""),
                  ]:
                      assert old in text and orbifold_changes(text.replace(old, new)) != want, f"mutant {name} accepted"
                      print(f"mutant {name} rejected: {changes}")
                  exported = {}
                  for key, ((first, last), encoded) in EXPORTS_EXPECTED.items():
                      exported[key] = delivery_expected({key: encoded}, BASE, BASE + last * 3600)[key]
                      got = delivery_rows(key, queries[key], first, last)
                      assert rows_equal(got, exported[key]), (key, got, exported[key])
                  for name, (key, old, new) in EXPORTS_MUTANTS.items():
                      assert old in queries[key], f"mutant {name} finds nothing to replace in {key}"
                      got = delivery_rows(key, queries[key].replace(old, new), *EXPORTS_EXPECTED[key][0])
                      assert not rows_equal(got, exported[key]), f"mutant {name} accepted: {key} returns {got}"
                      print(f"mutant {name} rejected: {key} returns {got}")
                  key = "tile-deploy/0"
                  got = delivery_rows(key, queries[key], *EXPORTED_HOURS)
                  assert got[0][1] == -2.0, f"an exported merge that no server runs reads as {got}"
                  got = delivery_rows(key, queries[key].replace(' AND count(p."changed") = 0', ""), *EXPORTED_HOURS)
                  assert got[0][1] == -1.0, f"mutant exportedUnknown accepted: {got}"
                  got = delivery_rows(changes, text, *EXPORTED_HOURS)
                  assert [row[2:3] + row[7:10] for row in got] == [["orbifold #5015", "not yet", "not yet", 0]], got
                  ok("a merge in orbifold is deployed when a server takes its public commit or a later one, and a merge that changes no server is not counted")
                  ok("two repositories with the same pull request numbers and check names stay apart")

              with subtest("17: the old address of each renamed view redirects to its new one"):
                  for old, new in MOVED_VIEWS.items():
                      answer = machine.succeed(
                          f"curl -sS -o /dev/null -w '%{{http_code}} %{{redirect_url}}' -H 'Host: {DOMAIN}' "
                          f"'{NGINX}/projects/fleet/dashboards/{old}?start=7d'"
                      ).strip()
                      assert answer == f"301 http://{DOMAIN}/projects/fleet/dashboards/{new}?start=7d", answer
                      ok(f"/projects/fleet/dashboards/{old} answers {answer}")

              with subtest("18: the host-health view counts what the series say"):
                  panels = DASHBOARDS["host-health"]["spec"]["panels"]

                  def number(text):
                      status, body = promql("/api/v1/query", text)
                      assert status == 200, (status, body)
                      (series,) = json.loads(body)["data"]["result"]
                      return float(series["value"][1])

                  # The host has 83 % of its memory available, its disk, pool
                  # and quota are at most 60 % full, and one unit has failed.
                  tiles = {"tile-memory": 0, "tile-disks": 0, "tile-services": 1, "tile-silent": 0}
                  texts = {name: panels[name]["spec"]["queries"][0]["spec"]["plugin"]["spec"]["query"] for name in tiles}
                  got_tiles = {name: number(text) for name, text in texts.items()}
                  assert got_tiles == tiles, got_tiles
                  for name, old, new in (
                      ("tile-memory", "< 0.10", "< 0.90"),
                      ("tile-disks", "> 0.75", "> 0.50"),
                      ("tile-services", '"failed"', '"active"'),
                  ):
                      assert old in texts[name], f"{name} holds no {old}"
                      assert number(texts[name].replace(old, new)) != tiles[name], f"mutant of {name} accepted"
                  now_ms = int(machine.succeed("date +%s").strip()) * 1000
                  services = queries_of("host-health")["units-failed/0"].replace("$__to", str(now_ms))
                  status, body = sql(services)
                  assert status == 200, (status, body[:300])
                  shown = [row[1:3] for row in json.loads(body)["output"][0]["records"]["rows"]]
                  assert shown == [["demo-failed.service", host]], shown
                  ok(f"the tiles read {got_tiles}, and the failed service is named")

              with subtest("19: the object-storage view's costs are those worked out from the usage"):
                  panels = DASHBOARDS["object-storage"]["spec"]["panels"]
                  texts = {
                      name: [q["spec"]["plugin"]["spec"]["query"] for q in panels[name]["spec"]["queries"]]
                      for name in ("cost", "total", "parts", "expected", "growth")
                  }
                  # Stored now: 200.4 + 10 GB, so 201 GB are paid, at 0.015
                  # dollars each. Class A: 2.5 million, so 2 million are paid,
                  # at 4.50 dollars each. Class B stays below its free amount.
                  # Within a week the buckets grew from 200.4 to 210.4 GB.
                  #
                  # By the end of the period, low: 0.96 million more
                  # operations at the median day's 96 000, so 3 million are
                  # paid. High: 1.6 million more at the last three days'
                  # 160 000 a day, so 4 million are paid; and 5 GB more, half
                  # of what 3 GB in three days come to, so 206 GB are paid.
                  costs = {
                      "cost": [9.0, 0.0, 3.015],
                      "total": [12.015],
                      "parts": [3.015, 9.0],
                      "expected": [16.515, 21.09],
                      "growth": [10e9],
                  }
                  got_costs = {name: [round(number(text), 3) for text in queries] for name, queries in texts.items()}
                  assert got_costs == costs, got_costs
                  # The failed poll taken as an empty bucket.
                  (total,) = texts["total"]
                  assert "[3h:5m]" in total, total
                  assert round(number(total.replace("[3h:5m]", "[5m:5m]")), 3) == 9.0, "mutant of total accepted"
                  ok(f"the costs are {got_costs}")

              with subtest("20: every host-deployments query returns its expected rows, and each mutant changes them"):
                  store_sql(deployments_heard(NOW), "fleet", netrc="collector")
                  queries = deployment_queries()
                  expected = deployments_expected(NOW)
                  assert queries.keys() == expected.keys(), queries.keys() ^ expected.keys()

                  def deployment_rows(text, first=HD_DAYS * 24, last=0):
                      """The rows over the range from `first` to `last`, in hours before NOW."""
                      ends = {"$__from": first, "$__to": last}
                      for name, ago in ends.items():
                          text = text.replace(name, str((NOW - round(ago * 3600)) * 1000))
                      status, body = sql(text)
                      assert status == 200, (status, body[:600])
                      return json.loads(body)["output"][0]["records"]["rows"]

                  got = {key: deployment_rows(text) for key, text in queries.items()}
                  differing = {key: (got[key], want) for key, want in expected.items() if not rows_equal(got[key], want)}
                  assert differing == {}, json.dumps(differing, indent=1)
                  ok(f"all {len(queries)} SQL queries return their expected rows")
                  for name, (key, old, new) in DEPLOYMENT_MUTANTS.items():
                      assert old in queries[key], f"mutant {name} finds nothing to replace"
                      assert not rows_equal(deployment_rows(queries[key].replace(old, new)), expected[key]), f"mutant {name} accepted"
                      print(f"mutant {name} rejected")
                  # Hours in which nothing failed, beside hours before.
                  assert deployment_rows(queries["bad/0"], 29, 9)[0][1] == 0
                  assert deployment_rows(queries["deploys_bad/0"], 29, 9)[0][2] == "none"
                  # The first day with a row is that of the first deployment.
                  assert len(deployment_rows(queries["per_day/0"], 14 * 24)) == 10
                  store_sql(
                      'INSERT INTO "deploy_head" ("head", "unreleased", "ts") VALUES '
                      f"('{'ee' * 20}', 0, to_timestamp({NOW - 60}))",
                      "devloop",
                      netrc="collector",
                  )
                  (state,) = deployment_rows(queries["release/0"])
                  assert state[3:5] == ["none", f"not a signed release: {'ee' * 6}"], state
                  assert deployment_rows(queries["merges/0"])[0][1] == 0
                  ok("hours without a failure read 0 and none, and a head of deploy that no release names is called so")

              with subtest("21: the ironstar view says what each environment's reports say, and each mutant changes it"):
                  queries = queries_of("ironstar")
                  for statement in build_records(NOW):
                      store_sql(statement, "devloop", netrc="collector")
                  assert set(queries) == {"tile-sign/0", "tile-requests/0", "tile-errors/0", "answers/0", "answers/1", "answers/2", "builds/0"}, set(queries)

                  def ironstar_rows(text):
                      """The types of the columns and the rows, through greptimedb-sql."""
                      status, body = sql(text)
                      assert status == 200, (status, body[:600])
                      records = json.loads(body)["output"][0]["records"]
                      return [c["data_type"] for c in records["schema"]["column_schemas"]], records["rows"]

                  for environment in IRONSTAR_EXPECTED:
                      got, want = ironstar_seen(ironstar_rows, queries, environment, NOW), ironstar_expected(environment, NOW)
                      assert ironstar_same(got, want), (environment, got, want)
                      ok(f"{environment} shows {got}")
                  got, want = ironstar_seen(ironstar_rows, queries_of("totum"), "staging", NOW), ironstar_expected("staging", NOW, TOTUM_EXPECTED)
                  assert ironstar_same(got, want), ("totum", got, want)
                  ok(f"totum's page shows totum's reports: {got}")
                  for name, (environment, old, new) in IRONSTAR_MUTANTS.items():
                      assert any(old in text for text in queries.values()), f"mutant {name} finds nothing to replace"
                      changed = {key: text.replace(old, new) for key, text in queries.items()}
                      got = ironstar_seen(ironstar_rows, changed, environment, NOW)
                      assert not ironstar_same(got, ironstar_expected(environment, NOW)), f"mutant {name} accepted: {got}"
                      print(f"mutant {name} rejected: {environment} shows {got}")
                  (choice,) = DASHBOARDS["ironstar"]["spec"]["variables"]
                  (matcher,) = choice["spec"]["plugin"]["spec"]["matchers"]
                  status, body = curl(
                      "/proxy/globaldatasources/greptimedb-promql/api/v1/label/deployment_environment_name/values",
                      "--get",
                      "--data-urlencode", f"match[]={matcher}",
                      "--data-urlencode", f"start={NOW - 3600}",
                      "--data-urlencode", f"end={NOW + 20}",
                  )
                  assert status == 200 and sorted(json.loads(body)["data"]) == sorted(set(IRONSTAR_EXPECTED) - {"absent"}), (status, body)
                  ok("the choice of environment offers every environment that reported")

              with subtest("22: the requests views list the requests of one app and environment, and each mutant changes them"):

                  def request_rows(text):
                      status, body = sql(text)
                      assert status == 200, (status, body[:600])
                      records = json.loads(body)["output"][0]["records"]
                      return [dict(zip([c["name"] for c in records["schema"]["column_schemas"]], row)) for row in records["rows"]]

                  texts = {
                      panel: spec["spec"]["queries"][0]["spec"]["plugin"]["spec"]["query"]
                      for view in ("requests", "request-steps")
                      for panel, spec in DASHBOARDS[view]["spec"]["panels"].items()
                  }
                  got = requests_seen(request_rows, texts, NOW)
                  assert got == REQUESTS_EXPECTED, got
                  ok(f"the requests views show {got}")
                  for name, (panel, old, new) in REQUESTS_MUTANTS.items():
                      assert old in texts[panel], f"mutant {name} finds nothing to replace"
                      changed = requests_seen(request_rows, {**texts, panel: texts[panel].replace(old, new)}, NOW)
                      assert changed != REQUESTS_EXPECTED, f"mutant {name} accepted"
                      print(f"mutant {name} rejected: {panel} shows {changed[panel]}")
            '';
          };
      };
    };
}
