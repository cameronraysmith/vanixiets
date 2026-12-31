# vmTests.x86_64-linux.greptimedb-rollback: upgrades the telemetry store from
# the previous GreptimeDB version to the packaged one and rolls it back, in one
# QEMU VM with forced KVM.
#
# The node runs greptimedb.service with magnetite's databases, tables,
# pipelines and storage settings. RustFS stands in for R2, and the dataset
# zroot/root/greptimedb lies on a second disk. A systemd generator gives the
# service the previous version's ExecStart while /var/lib/rollback/former exists.
#
# What this establishes:
#   1. the packaged version reads data written by the previous one, and
#      switch-to-configuration starts the stopped store;
#   2. after a SIGKILL of the packaged version, the previous version reads and
#      extends the same files, and the packaged version then reads all data;
#   3. greptimedb-store-copy restores the data from before the upgrade, also
#      after an interrupted restore and after one during which
#      greptimedb-schema.service started the store. It refuses a running store,
#      an empty root, a newer snapshot and an incomplete backup without changing
#      anything, and deletes a backup without modifying the store;
#   4. negative control: after the write-ahead log is deleted, the comparison
#      reports the affected tables.
#
# Each step compares the number and a checksum of the rows of every table: the
# metrics on their physical tables, spans, logs through their pipelines, and
# tables with their own TTL. Each version writes rows that are flushed, rows
# that are compacted and rows that exist only in the write-ahead log, and
# overwrites some rows written by the other version.
#
# Not covered: R2 itself, the duration of an upgrade, and the deployment hold
# and release on magnetite.
{ self, ... }:
{
  perSystem =
    {
      lib,
      pkgs,
      system,
      fleetPkgs,
      ...
    }:
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        greptimedb-rollback = {
          class = "large";
          reason = "one VM with ZFS and RustFS starts the store eight times, rate-limits two restores, and reads every row in each step";
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        greptimedb-rollback =
          let
            nodePkgs = fleetPkgs;
            reference = self.nixosConfigurations.magnetite.config;
            store = reference.services.greptimedb;
            inherit (store.settings.storage) bucket;
            usersGenerator = reference.clan.core.vars.generators.greptimedb-users;
            # The previous version and the settings in which it differs from the
            # packaged one. Update this with every GreptimeDB version update.
            former = {
              version = "1.2.1";
              hash = "sha256-Bi1b6xPeSZHE/sIBsuUHFRi/TKjw1SlH66dXp0wqVCA=";
              settings = {
                max_concurrent_queries = lib.mkForce 8;
                http = lib.mkForce {
                  addr = "127.0.0.1:4000";
                  enable_api_server = false;
                };
                query = lib.mkForce { memory_pool_size = "512MB"; };
              };
            };
            formerStore = nodePkgs.greptimedb-bin.overrideAttrs {
              inherit (former) version;
              src = nodePkgs.fetchurl {
                inherit
                  ((nodePkgs.greptimedb-bin.pinPlan former.version).artifacts.binaries.platformBinaries.x86_64-linux)
                  url
                  ;
                inherit (former) hash;
              };
            };
            passwords = "/var/lib/rollback/passwords";
            s3Endpoint = "http://127.0.0.1:9000";
            s3User = "rollback";
            s3Secret = "rollback-secret";
            exporters = lib.mapAttrs (_: exporter: exporter.headers) (
              lib.filterAttrs (
                name: _: lib.hasPrefix "otlp_http/" name
              ) reference.services.opentelemetry-collector.settings.exporters
            );
          in
          assert lib.assertMsg (
            nodePkgs.greptimedb-bin.version != former.version
          ) "greptimedb-rollback: former.version equals the packaged version; set it to the previous version";
          pkgs.testers.runNixOSTest {
            name = "greptimedb-rollback";
            requiredFeatures = {
              kvm = true;
              nixos-test = true;
            };
            qemu.forceAccel = true;
            node.pkgs = lib.mkForce nodePkgs;
            nodes.machine =
              {
                config,
                extendModules,
                ...
              }:
              let
                zfs = config.boot.zfs.package;
                formerCommand =
                  (extendModules {
                    modules = [
                      {
                        services.greptimedb = {
                          package = lib.mkForce formerStore;
                          inherit (former) settings;
                        };
                      }
                    ];
                  }).config.systemd.services.greptimedb.serviceConfig.ExecStart;
                formerDropIn = nodePkgs.writeText "former-store.conf" ''
                  [Service]
                  ExecStart=
                  ExecStart=${formerCommand}
                '';
                probe = nodePkgs.writeShellApplication {
                  name = "rollback-probe";
                  runtimeInputs = [ (nodePkgs.python3.withPackages (python: [ python.opentelemetry-proto ])) ];
                  runtimeEnv = {
                    STORE_URL = "http://${config.services.greptimedb.settings.http.addr}";
                    STORE_PASSWORDS = passwords;
                    STORE_EXPORTERS = nodePkgs.writeText "exporters.json" (builtins.toJSON exporters);
                  };
                  text = ''exec python3 ${./greptimedb-rollback/probe.py} "$@"'';
                };
              in
              {
                imports = [ self.modules.nixos.greptimedb ];
                system.stateVersion = lib.trivial.release;
                # Machine tests leave switch-to-configuration out by default.
                system.switch.enable = true;
                virtualisation.memorySize = 4096;
                virtualisation.cores = 4;
                virtualisation.diskSize = 4096;
                virtualisation.emptyDiskImages = [ 4096 ];
                boot.supportedFilesystems = [ "zfs" ];
                networking.hostId = "8425e34a";
                environment.systemPackages = [ probe ];
                environment.etc = {
                  "rollback/rustfs".text = ''
                    RUSTFS_ACCESS_KEY=${s3User}
                    RUSTFS_SECRET_KEY=${s3Secret}
                  '';
                  "rollback/storage".text = ''
                    GREPTIMEDB_STANDALONE__STORAGE__ACCESS_KEY_ID=${s3User}
                    GREPTIMEDB_STANDALONE__STORAGE__SECRET_ACCESS_KEY=${s3Secret}
                  '';
                };

                services.greptimedb = {
                  inherit (store)
                    databases
                    dataset
                    pipelines
                    tableTtls
                    tables
                    ;
                  settings.storage = store.settings.storage // {
                    endpoint = s3Endpoint;
                  };
                };

                services.rustfs = {
                  enable = true;
                  environmentFile = "/etc/rollback/rustfs";
                  settings = {
                    RUSTFS_ADDRESS = "127.0.0.1:9000";
                    RUSTFS_CONSOLE_ENABLE = "false";
                    RUSTFS_REGION = store.settings.storage.region;
                  };
                };

                systemd = {
                  generators.rollback-former-store = nodePkgs.writeShellScript "former-store" ''
                    if [ -e /var/lib/rollback/former ]; then
                      ${nodePkgs.coreutils}/bin/mkdir -p "$1/greptimedb.service.d"
                      ${nodePkgs.coreutils}/bin/ln -s ${formerDropIn} "$1/greptimedb.service.d/former.conf"
                    fi
                  '';
                  # Do not start the store until the test script has selected a version.
                  services.greptimedb = {
                    requires = [ "rollback-prepare.service" ];
                    after = [ "rollback-prepare.service" ];
                    unitConfig.ConditionPathExists = passwords;
                    serviceConfig = {
                      LoadCredential = [ "users:${passwords}/users" ];
                      EnvironmentFile = "/etc/rollback/storage";
                    };
                  };
                  services.greptimedb-schema = {
                    unitConfig.ConditionPathExists = passwords;
                    serviceConfig.LoadCredential = [ "admin-password:${passwords}/admin-password" ];
                  };
                  timers.greptimedb-envelope.wantedBy = lib.mkForce [ ];

                  # The pool with the store's dataset, and the bucket.
                  services.rollback-prepare = {
                    requires = [ "rustfs.service" ];
                    after = [ "rustfs.service" ];
                    path = [
                      nodePkgs.curl
                      zfs
                    ];
                    serviceConfig = {
                      Type = "oneshot";
                      RemainAfterExit = true;
                    };
                    script = ''
                      zpool create -f -o cachefile=none -O mountpoint=none zroot /dev/vdb
                      zfs create -o mountpoint=none zroot/root
                      zfs create -o mountpoint=/var/lib/greptimedb ${store.dataset}
                      status=$(curl -s -o /dev/null -w '%{http_code}' --retry 60 --retry-delay 1 --retry-connrefused \
                        --aws-sigv4 aws:amz:${store.settings.storage.region}:s3 --user ${s3User}:${s3Secret} \
                        -X PUT ${s3Endpoint}/${bucket})
                      [ "$status" = 200 ] || { echo "creating the bucket failed with HTTP status $status" >&2; exit 1; }
                    '';
                  };
                };
              };
            testScript = ''
              import datetime as dt
              import json

              FORMER, PACKAGED = "${former.version}", "${nodePkgs.greptimedb-bin.version}"
              PASSWORDS = "${passwords}"
              DATASET = "${store.dataset}"
              COPY = "greptimedb-store-copy"
              # Rows that one batch adds to each table, counted by hand from
              # probe.py: 150 points of 20 series, 600 spans, 900 records.
              ADDED = {
                  "fleet.rollback_level": 3000,
                  "fleet.rollback_requests_total": 150,
                  "fleet.rollback_duration_seconds_bucket": 450,
                  "app.rollback_level": 3000,
                  "agent.rollback_level": 3000,
                  "app.span": 600,
                  "agent.agent_span": 600,
                  "agent.session_event": 900,
                  "devloop.login_event": 900,
                  "fleet.rollback_days": 900,
                  "fleet.rollback_append": 900,
              }


              def start(version):
                  """Start the given version of the store, which must be stopped."""
                  machine.succeed(
                      "touch /var/lib/rollback/former" if version == FORMER else "rm -f /var/lib/rollback/former",
                      "systemctl daemon-reload",
                      "systemctl start greptimedb.service greptimedb-schema.service",
                  )
                  runs(version)


              def runs(version):
                  machine.wait_for_unit("greptimedb-schema.service")
                  answer = machine.succeed(
                      f"curl -sSf -u admin:$(cat {PASSWORDS}/admin-password) "
                      "--data-urlencode 'sql=SELECT version()' http://127.0.0.1:4000/v1/sql"
                  )
                  [[running]] = json.loads(answer)["output"][0]["records"]["rows"]
                  assert version in running, f"{running} runs, not {version}"


              def write(batch):
                  machine.succeed(f"rollback-probe write {START} {batch}")


              def read(step):
                  found = json.loads(machine.succeed(f"rollback-probe read {START}"))
                  print(f"{step}: {json.dumps(found, sort_keys=True)}", flush=True)
                  return found


              def added(batches):
                  """Assert the row count of every table after the given number of batches."""
                  held = read(f"after batch {batches}")
                  got = {name: held.get(name, [0])[0] for name in ADDED}
                  want = {name: rows * batches for name, rows in ADDED.items()}
                  assert got == want, f"after {batches} batches the tables hold {got}, not {want}"
                  assert held["PromQL"] == [3000.0 * batches], held["PromQL"]
                  texts = dict(held["full text"])
                  assert sorted(texts) == sorted({250, 899, 900 * batches - 1}), texts
                  assert texts[899].startswith("first text" if batches == 1 else "text of batch 2"), texts
                  return held


              def differing(before, after):
                  return sorted(name for name in before.keys() | after.keys() if before.get(name) != after.get(name))


              def same(what, before, after):
                  tables = differing(before, after)
                  assert tables == [], f"{what}: these differ: {tables}"


              def stop():
                  machine.succeed("systemctl stop greptimedb.service")


              def kill():
                  """Kill the store with SIGKILL, without a clean shutdown."""
                  machine.succeed("systemctl kill --signal=KILL greptimedb.service")
                  stop()


              def copy(command):
                  status, said = machine.execute(f"{COPY} {command} 2>&1", timeout=300)
                  print(f"{COPY} {command}: {status}\n{said}", flush=True)
                  return status, said


              def copied(command):
                  status, said = copy(command)
                  assert status == 0, said
                  return said


              def refused(command, reason):
                  status, said = copy(command)
                  assert status != 0 and reason in said, (status, said)


              start_all()
              machine.wait_for_unit("multi-user.target")
              START = int(machine.succeed("date +%s")) * 10**9 - 2 * 86400 * 10**9
              machine.succeed(
                  f"install -d -m 0700 {PASSWORDS}",
                  f"out={PASSWORDS} bash ${usersGenerator.finalScript}",
              )

              with subtest("the previous version writes data"):
                  start(FORMER)
                  write(1)
                  first = added(1)

              with subtest("back up the stopped store"):
                  refused("make", "stop it first")
                  stop()
                  refused("restore", "does not exist")
                  copied("make")
                  refused("make", "belongs to a complete backup")

              with subtest("switch-to-configuration starts the stopped store, which reads data of the previous version"):
                  machine.succeed("rm /var/lib/rollback/former", "systemctl daemon-reload")
                  machine.succeed("/run/booted-system/bin/switch-to-configuration test >&2")
                  runs(PACKAGED)
                  same(f"{PACKAGED} reads what {FORMER} wrote", first, read("first read"))

              with subtest("the new version writes data, also to the bucket"):
                  write(2)
                  second = added(2)

              with subtest("the previous version reads all data and accepts writes"):
                  kill()
                  start(FORMER)
                  same(f"{FORMER} reads what {PACKAGED} wrote", second, read("rollback"))
                  write(3)
                  third = added(3)

              with subtest("the new version reads the data of both versions and accepts writes"):
                  kill()
                  start(PACKAGED)
                  same(f"{PACKAGED} reads what {FORMER} left", third, read("second upgrade"))
                  write(4)
                  fourth = added(4)

              with subtest("the comparison detects a lost write-ahead log"):
                  kill()
                  machine.succeed("rm -r /var/lib/greptimedb/wal")
                  start(PACKAGED)
                  lost = differing(fourth, read("without the log"))
                  assert set(ADDED) <= set(lost), f"only these differ without the log: {lost}"
                  stop()

              def places():
                  """Object count, size and newest object of the store and of its copy in the bucket."""
                  return copied("status").splitlines()[:2]


              def on_disk():
                  return machine.succeed("find /var/lib/greptimedb -type f -printf '%P %s %T@\n' | sort | sha256sum")


              def restore_slowly():
                  """Start a restore limited to 25 requests per second and return once it has changed the bucket."""
                  before = places()
                  machine.succeed(
                      "systemctl reset-failed slow-restore.service 2>/dev/null || true",
                      f"systemd-run --unit=slow-restore -E RCLONE_TPSLIMIT=25 $(command -v {COPY}) restore",
                  )
                  retry(lambda _last: places()[0] != before[0], timeout=dt.timedelta(minutes=1))
                  assert machine.succeed("systemctl show -P ActiveState slow-restore.service").strip() == "active", "the restore ended before it could be interrupted"


              with subtest("rejected commands change neither the bucket nor the dataset"):
                  held, disk = places(), on_disk()
                  machine.succeed(f"zfs snapshot {DATASET}@by-hand")
                  refused("restore", f"{DATASET}@by-hand is newer than {DATASET}@store-copy")
                  machine.succeed(f"zfs destroy {DATASET}@by-hand")
                  machine.succeed(f"sed 's/^root=.*/root=/' $(command -v {COPY}) > /root/without-root")
                  machine.succeed("grep -qx root= /root/without-root")
                  status, said = machine.execute("bash /root/without-root restore 2>&1")
                  assert status != 0 and "would be the whole bucket" in said, (status, said)
                  assert (places(), on_disk()) == (held, disk), "a rejected command changed something"

              with subtest("an interrupted restore does not modify the dataset"):
                  restore_slowly()
                  machine.succeed("systemctl kill --signal=KILL slow-restore.service")
                  machine.wait_until_fails("systemctl is-active slow-restore.service")
                  half = places()
                  print(f"after the interruption: {half}", flush=True)
                  assert half[0].split(": ")[1].split(",")[:2] != half[1].split(": ")[1].split(",")[:2], "the restore had already completed"
                  assert on_disk() == disk, "the dataset changed"

              with subtest("a restore detects that greptimedb-schema.service started the store"):
                  restore_slowly()
                  machine.succeed("systemctl start --no-block greptimedb-schema.service")
                  machine.wait_until_succeeds("test $(systemctl show -P ActiveState greptimedb.service) != inactive")
                  stop()
                  machine.wait_until_fails("systemctl is-active slow-restore.service")
                  machine.succeed("journalctl --sync")
                  said = machine.succeed("journalctl -o cat --no-pager -u slow-restore.service")
                  # The store may still be stopping when the restore checks it,
                  # which gives the first of its two messages.
                  assert "during the restore" in said and "keep the store stopped and run this again" in said, said

              with subtest("a repeated restore recovers the data from before the upgrade"):
                  copied("restore")
                  start(FORMER)
                  same("the restored backup", first, read("restored"))

              with subtest("restore refuses an incomplete backup, and forget does not modify the store"):
                  stop()
                  machine.succeed(f"zfs inherit vanixiets:store-copy-objects {DATASET}@store-copy")
                  refused("restore", "the backup is incomplete")
                  before = copied("status").splitlines()
                  copied("make")
                  after = copied("forget")
                  assert "store-copy: no objects" in after, after
                  machine.fail(f"zfs list {DATASET}@store-copy")
                  assert copied("status").splitlines()[0] == before[0], before
                  start(PACKAGED)
                  same("the store after the backup is deleted", first, read("last read"))
            '';
          };
      };
    };
}
