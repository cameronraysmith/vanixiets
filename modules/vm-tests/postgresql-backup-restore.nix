# On-demand restore test of flake.modules.nixos.postgresql-backup. Rerun it
# on every change to the module.
#
# One systemd-nspawn container on a builder advertising uid-range runs
# PostgreSQL with magnetite's package and the module. PostgreSQL has two
# databases from `ensureDatabases`, one owned by a role of its own. The
# module's restic repository is overridden to the local path
# /var/lib/restic-test and a fixed password. The script dumps every database
# by hand, so an older dump exists, inserts a sentinel row, starts
# restic-backups-postgresql.service alone and records the row counts. It then
# drops both databases and the role, restores the latest snapshot with the
# job's wrapper `restic-postgresql`, loads globals.sql and then each dump, and
# compares.
#
# What it establishes:
#   - the job's prepare step dumps every database before restic reads the
#     files, so the snapshot holds the sentinel written after the older dump;
#   - the snapshot holds exactly the dump files and globals.sql;
#   - globals.sql loads with one error, the postgres role that exists;
#   - a `pg_dump -C` dump restores its database and its rows after the roles
#     are loaded;
#   - a successful run writes the last-success series to its record under
#     /var/lib and into node_exporter's textfile directory.
#
# postgresql-backup-restore-prepare-starts-no-dumps runs the same script on
# the job with no prepare step, so restic reads the older dumps: it passes
# only when the sentinel check first fails, in the subtest comparing the
# restored data with the recorded data.
#
# What it does not establish: R2 (path-style addressing, the token's scope,
# egress), the real vars or their generators, the nightly timer, prune and
# check over many nights, memory on magnetite, or the dumps' dataset.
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
    let
      reference = self.nixosConfigurations.magnetite.config;
      inherit (self.lib.postgresqlBackup) location metricsDirectory seriesName;
      sentinel = "sentinel-written-after-the-older-dump";

      job = ''
        import json

        def sql(query, database="postgres"):
            return db.succeed(
                f"runuser -u postgres -- psql -X -q -A -t -v ON_ERROR_STOP=1 -d {database} -c \"{query}\""
            ).strip()

        db.wait_for_unit("multi-user.target")
        db.wait_for_unit("postgresql.target")
        start = int(db.succeed("date +%s").strip())

        with subtest("seed two databases, a role and an older dump"):
            sql("CREATE ROLE app LOGIN PASSWORD 'app-password'")
            sql("ALTER DATABASE alpha OWNER TO app")
            sql("SET ROLE app; CREATE TABLE t (id int PRIMARY KEY, note text); INSERT INTO t SELECT g, md5(g::text) FROM generate_series(1, 500) g", "alpha")
            sql("CREATE TABLE u (id int); INSERT INTO u SELECT generate_series(1, 300)", "beta")
            db.succeed("systemctl start postgresqlBackup-alpha.service postgresqlBackup-beta.service postgresql-dump-globals.service")
            sql("SET ROLE app; INSERT INTO t VALUES (100000, '${sentinel}')", "alpha")

        with subtest("the backup job alone takes the snapshot"):
            db.succeed("systemctl start restic-backups-postgresql.service")
            recorded = {"alpha": sql("SELECT count(*) FROM t", "alpha"), "beta": sql("SELECT count(*) FROM u", "beta")}
            print(f"recorded row counts: {recorded}")

        with subtest("drop both databases and the role, then restore"):
            sql("DROP DATABASE alpha")
            sql("DROP DATABASE beta")
            sql("DROP ROLE app")
            db.succeed("restic-postgresql restore latest --target /restore")
            # globals.sql recreates the postgres role too, which exists, so
            # it loads without ON_ERROR_STOP and that is its only error.
            out = db.succeed("runuser -u postgres -- psql -X -q -d postgres < /restore${location}/globals.sql 2>&1")
            errors = [line for line in out.splitlines() if "ERROR:" in line]
            assert len(errors) == 1 and errors[0].endswith('ERROR:  role "postgres" already exists'), out
            for name in ("alpha", "beta"):
                db.succeed(f"runuser -u postgres -- psql -X -q -v ON_ERROR_STOP=1 -d postgres < /restore${location}/{name}.sql")

        with subtest("the restored data equals the recorded data"):
            assert sql("SELECT count(*) FROM pg_roles WHERE rolname = 'app'") == "1", "role app was not restored"
            assert sql("SELECT pg_get_userbyid(datdba) FROM pg_database WHERE datname = 'alpha'") == "app", "alpha is not owned by app"
            restored = {"alpha": sql("SELECT count(*) FROM t", "alpha"), "beta": sql("SELECT count(*) FROM u", "beta")}
            print(f"restored row counts: {restored}")
            assert sql("SELECT count(*) FROM t WHERE note = '${sentinel}'", "alpha") == "1", "sentinel missing: the snapshot holds a dump older than the backup run"
            assert restored == recorded, f"restored {restored} != recorded {recorded}"

        with subtest("the snapshot holds exactly the dump files"):
            snapshots = json.loads(db.succeed("restic-postgresql snapshots --json"))
            assert len(snapshots) == 1, f"expected one snapshot, got {len(snapshots)}"
            paths = sorted(snapshots[0]["paths"])
            print(f"snapshot paths: {paths}")
            assert paths == ["${location}/alpha.sql", "${location}/beta.sql", "${location}/globals.sql"], paths

        with subtest("the run's time is recorded and published"):
            record = "cat ${metricsDirectory}/postgresql"
            published = "awk '$1 == \"${seriesName}{part=\\\"postgresql\\\"}\" { print $2 }' $TEXTFILE/postgresql-backup.prom"
            for read in (record, published):
                value = db.succeed(read).strip()
                print(f"{read}: {value}")
                assert int(value) >= start, f"{read} answers {value}, before the test's start {start}"
      '';

      restoreTest =
        {
          name,
          testScript,
          mutant ? { },
        }:
        pkgs.testers.runNixOSTest {
          inherit name testScript;
          requiredFeatures = {
            nixos-test = true;
            uid-range = true;
          };
          node.pkgs = lib.mkForce fleetPkgs;
          containers.db =
            { config, ... }:
            {
              imports = [
                self.modules.nixos.node-exporter-textfile
                self.modules.nixos.postgresql-collation
                self.modules.nixos.postgresql-backup
                mutant
              ];
              system.stateVersion = lib.trivial.release;
              vanixiets.postgresqlBackup.enable = true;
              services.postgresql = {
                enable = true;
                inherit (reference.services.postgresql) package;
                ensureDatabases = [
                  "alpha"
                  "beta"
                ];
              };
              services.prometheus.exporters.node.enable = true;
              environment.etc."restic-test-password".text = "restic-test-password";
              services.restic.backups.postgresql = {
                repository = lib.mkForce "/var/lib/restic-test";
                # The module's options are S3 settings, which a local
                # repository does not take.
                extraOptions = lib.mkForce [ ];
                passwordFile = "/etc/restic-test-password";
                environmentFile = null;
              };
              environment.variables.TEXTFILE = config.vanixiets.nodeExporter.textfileDirectory;
            };
        };
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        postgresql-backup-restore = {
          class = "small";
          reason = "one container: two small databases dumped, backed up once by restic and restored";
        };
        postgresql-backup-restore-prepare-starts-no-dumps = {
          class = "small";
          reason = "the same container and script as postgresql-backup-restore, failing after the restore";
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        postgresql-backup-restore = restoreTest {
          name = "postgresql-backup-restore";
          testScript = job;
        };
        postgresql-backup-restore-prepare-starts-no-dumps = restoreTest {
          name = "postgresql-backup-restore-prepare-starts-no-dumps";
          testScript = self.lib.vmTestMutantScript {
            subtest = "the restored data equals the recorded data";
            failure = "sentinel missing";
          } job;
          mutant.services.restic.backups.postgresql.backupPrepareCommand = lib.mkForce null;
        };
      };
    };
}
