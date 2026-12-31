# checks.x86_64-linux.postgresql-backup-obligations: the judge of
# flake.lib.postgresqlBackupObligations (modules/nixos/postgresql-backup.nix,
# openspec change back-up-postgresql-off-host, design D15) accepts a host
# whose dumps, restic paths, prepare step and notified units cover its
# backup set. It also accepts a host whose parked database is left out.
#
# The judge finds exactly one problem in each mutant, each mutant changing one
# fact of the accepted host:
#   - a database without a dump (missingDatabase);
#   - a dump with a timer of its own (dumpTimer);
#   - compressed dumps (compressed);
#   - a dump file restic does not upload (pathMissing);
#   - a dump the prepare step does not start (prepareMissing);
#   - a dump unit no failure notice names (unitNotNotified);
#   - a PostgreSQL host with the backup off that is not awaiting its secrets
#     (notEnabled);
#   - a host still listed as awaiting its secrets with the backup on
#     (awaitingButEnabled);
#   - a host with the backup on whose vars are not in the repository
#     (secretsMissing);
#   - a list of recipients that lacks a custodian key, also where no service
#     writes its own copy (recipientMissing).
#
# A host awaiting its secrets with the backup off, and a host without
# PostgreSQL, give no problem.
#
# The job must also carry the copies that services write themselves
# (withOwnCopies). Each case named in brackets below is one problem; in all but
# ownWithoutPostgresql a second service is in order:
#   - a copy the job does not upload (ownNotUploaded) or uploads unencrypted
#     (ownPlainUploaded);
#   - a service that writes none (ownWritesNone);
#   - copies encrypted without one of the custodian keys (ownRecipientMissing),
#     for a stranger's (ownRecipientStranger) or for a machine's
#     (ownRecipientMachine);
#   - a check the prepare step does not start (ownCheckNotStarted) or no notice
#     names (ownCheckNotNotified);
#   - a service on a host without PostgreSQL (ownWithoutPostgresql).
#
# Per-host facts are asserted by modules/checks/machines.nix on every
# nixos-<host> and darwin-<host> check, which already evaluates the
# configuration. No host is evaluated here; the fixtures are literals, so the
# check runs on x86_64-linux only.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      o = self.lib.postgresqlBackupObligations;
      location = "/var/backup/postgresql-nightly";
      databases = [
        "gitea"
        "nixbot"
      ];
      units = map (db: "postgresqlBackup-${db}") databases ++ [ "postgresql-dump-globals" ];
      prepare = lib.concatMapStringsSep "\n" (unit: "systemctl start --wait ${unit}.service") units;
      accepted = {
        postgresql = {
          enable = true;
          ensureDatabases = databases;
        };
        enable = true;
        awaiting = false;
        secretsGenerated = true;
        parked = [ ];
        postgresqlBackup = {
          inherit databases location;
          compression = "none";
        };
        ownCopies = [ ];
        recipients = accepted.custodianKeys;
        custodianKeys = [
          "root"
          "recovery"
        ];
        machineKeys = [ "machine" ];
        services = lib.genAttrs units (_: {
          startAt = [ ];
        });
        restic = {
          paths = map (db: "${location}/${db}.sql") databases ++ [ "${location}/globals.sql" ];
          backupPrepareCommand = prepare;
        };
        notifiedUnits = [ "restic-backups-postgresql" ] ++ units;
      };
      with' = f: accepted // f accepted // { problems = 1; };
      inherit (self.lib.postgresqlBackup) versionFile;
      own = name: {
        inherit name;
        title = name;
        directory = "/var/lib/${name}/copies";
      };
      startCheck = name: "systemctl start --wait ${name}-backup-check.service";
      withOwnCopies = accepted // {
        ownCopies = [
          (own "rauthy-other")
          (own "rauthy-main")
        ];
        restic = accepted.restic // {
          backupPrepareCommand = "${prepare}\n${startCheck "rauthy-other"}\n${startCheck "rauthy-main"}";
          dynamicFilesFrom = "cat ${versionFile "rauthy-other"} ${versionFile "rauthy-main"}";
        };
        notifiedUnits = accepted.notifiedUnits ++ [
          "rauthy-other-backup-check"
          "rauthy-main-backup-check"
        ];
      };
      ownWith = f: withOwnCopies // f withOwnCopies // { problems = 1; };
      cases = {
        accepted = accepted // {
          problems = 0;
        };
        parkedLeftOut = accepted // {
          postgresql = accepted.postgresql // {
            ensureDatabases = databases ++ [ "parked" ];
          };
          parked = [ "parked" ];
          problems = 0;
        };
        awaitingSecrets = accepted // {
          enable = false;
          awaiting = true;
          secretsGenerated = false;
          problems = 0;
        };
        noPostgresql = accepted // {
          postgresql.enable = false;
          enable = false;
          problems = 0;
        };
        missingDatabase = with' (a: {
          postgresql = a.postgresql // {
            ensureDatabases = databases ++ [ "omnigent" ];
          };
        });
        dumpTimer = with' (a: {
          services = a.services // {
            postgresqlBackup-nixbot.startAt = [ "*-*-* 01:15:00" ];
          };
        });
        compressed = with' (a: {
          postgresqlBackup = a.postgresqlBackup // {
            compression = "zstd";
          };
        });
        pathMissing = with' (a: {
          restic = a.restic // {
            paths = lib.remove "${location}/globals.sql" a.restic.paths;
          };
        });
        prepareMissing = with' (a: {
          restic = a.restic // {
            backupPrepareCommand = "systemctl start --wait postgresqlBackup-gitea.service postgresql-dump-globals.service";
          };
        });
        unitNotNotified = with' (a: {
          notifiedUnits = lib.remove "postgresqlBackup-gitea" a.notifiedUnits;
        });
        notEnabled = with' (_: {
          enable = false;
        });
        awaitingButEnabled = with' (_: {
          awaiting = true;
        });
        secretsMissing = with' (_: {
          secretsGenerated = false;
        });
        recipientMissing = with' (_: {
          recipients = [ "root" ];
        });
        withOwnCopies = withOwnCopies // {
          problems = 0;
        };
        ownWritesNone = ownWith (a: {
          ownCopies = map (
            copy: copy // lib.optionalAttrs (copy.name == "rauthy-other") { disabled = "versions is 0"; }
          ) a.ownCopies;
        });
        ownNotUploaded = ownWith (a: {
          restic = a.restic // {
            dynamicFilesFrom = "cat ${versionFile "rauthy-other"}";
          };
        });
        ownPlainUploaded = ownWith (a: {
          restic = a.restic // {
            dynamicFilesFrom = "${a.restic.dynamicFilesFrom} /var/lib/rauthy-main/copies/newest";
          };
        });
        ownRecipientMissing = ownWith (_: {
          recipients = [ "root" ];
        });
        ownRecipientStranger = ownWith (a: {
          recipients = a.recipients ++ [ "stranger" ];
        });
        ownRecipientMachine = ownWith (a: {
          recipients = a.recipients ++ [ "machine" ];
          custodianKeys = a.custodianKeys ++ [ "machine" ];
        });
        ownCheckNotStarted = ownWith (a: {
          restic = a.restic // {
            backupPrepareCommand = "${prepare}\n${startCheck "rauthy-other"}";
          };
        });
        ownCheckNotNotified = ownWith (a: {
          notifiedUnits = lib.remove "rauthy-main-backup-check" a.notifiedUnits;
        });
        ownWithoutPostgresql = ownWith (_: {
          postgresql.enable = false;
          enable = false;
          ownCopies = [ (own "rauthy-main") ];
        });
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        postgresql-backup-obligations.class = "small";
      };
      checks.postgresql-backup-obligations = self.lib.mkJudgeCheck pkgs {
        name = "postgresql-backup-obligations";
        judge = case: o.problems (removeAttrs case [ "problems" ]);
        inherit cases;
      };
    };
}
