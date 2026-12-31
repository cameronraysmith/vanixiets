# Nightly off-host backup of what services keep in files beside their
# PostgreSQL databases (openspec change back-up-postgresql-off-host, design
# D20). `filesOf` below lists the files, each service's as soon as it is
# enabled.
#
# Where vanixiets.postgresqlBackup.enable is set and the host runs one of
# these services, restic-backups-service-files uploads their files at 05:00
# UTC, after PostgreSQL's dumps and apart from the other backups:
# - It takes the ZFS snapshot <dataset>@service-files and reads that, so all
#   files are of one instant while the services go on writing. It mounts the
#   snapshot itself, in a mount namespace of its own. ZFS's automatic mount
#   under .zfs/snapshot would stand in the host's namespace for minutes, where
#   any process with a namespace copied from it keeps the snapshot busy and
#   so undeletable.
# - Keys go into one tar file, encrypted with age for the root and recovery
#   keys alone, through a pipe. No plain copy of a key is uploaded or written.
# - A directory or key that is missing, or an encryption that fails, fails the
#   run after everything else is uploaded.
# - The repository is one of its own, `<host>-service-files`, in the bucket
#   of ./postgresql-backup.nix and with its key and password. Retention keeps
#   the last snapshot of each day whatever it holds, so in PostgreSQL's
#   repository this job's would replace the databases'.
# - A run that uploaded, pruned and checked everything records its time as
#   the part `service-files` of PostgreSQL's series, which PostgresqlBackupStale
#   watches.
#
# flake.lib.serviceFilesBackupObligations, asserted on every machine check,
# fails a host that runs one of the services without the job, whose job is no
# notified unit or shares PostgreSQL's repository, whose files are not all on
# one ZFS dataset, or that would upload a key with the plain files.
# checks.x86_64-linux.service-files-backup-obligations judges the judge.
# vmTests.x86_64-linux.service-files-backup-restore loses and restores the
# files of all three services; rerun it on every change here.
{ config, lib, ... }:
let
  inherit (config.flake.lib) postgresqlBackup;

  part = "service-files";
  jobUnit = "restic-backups-${part}";
  snapshotOf = dataset: "${dataset}@${part}";

  # The enabled services of a host and their files:
  # - plain: directories uploaded as they are;
  # - excluded: what lies in them and stays on the host;
  # - keys: files uploaded only encrypted.
  filesOf =
    hostConfig:
    let
      gitea = hostConfig.services.gitea or { };
      synapse = hostConfig.services.matrix-synapse or { };
      omnigent = hostConfig.services.omnigent or { };
    in
    lib.optional (gitea.enable or false) {
      title = "Gitea";
      plain = [
        gitea.repositoryRoot
        "${gitea.stateDir}/data"
      ];
      # The key that signs tokens for apps signing in through Gitea. Gitea
      # makes a new one when it is missing, and the apps' users sign in again.
      excluded = [ "${gitea.stateDir}/data/jwt" ];
      # Encrypts values in Gitea's database, such as the secrets of one-time
      # codes. Gitea's module generates the other secrets beside it anew, and
      # app.ini from the configuration.
      keys = [ "${gitea.customDir}/conf/secret_key" ];
    }
    ++ lib.optional (synapse.enable or false) {
      title = "Synapse";
      plain = [ synapse.settings.media_store_path ];
      excluded = [ ];
      keys = [ synapse.settings.signing_key_path ];
    }
    ++ lib.optional (omnigent.enable or false) {
      title = "Omnigent";
      plain = [ omnigent.artifactDirectory ];
      excluded = [ ];
      keys = [ ];
    };

  within =
    directory: path: directory == "/" || path == directory || lib.hasPrefix "${directory}/" path;

  # The mount points of the file systems that hold the services' files.
  mountPointsOf =
    fileSystems: services:
    let
      mountPointOf =
        path:
        lib.foldl' (
          best: mountPoint:
          if within mountPoint path && lib.stringLength mountPoint > lib.stringLength best then
            mountPoint
          else
            best
        ) "/" (lib.attrNames fileSystems);
    in
    lib.unique (map mountPointOf (lib.concatMap (service: service.plain ++ service.keys) services));

  # The pure judge. `facts`:
  # - services: filesOf the host;
  # - awaiting: the host is in flake.lib.postgresqlBackup.awaitingSecrets;
  # - job, postgresqlJob: the two entries of services.restic.backups, or null;
  # - fileSystems: the host's, of which device and fsType are read;
  # - notifiedUnits: the host's row in flake.lib.observabilityHosts.
  problems =
    {
      services,
      awaiting,
      job,
      postgresqlJob,
      fileSystems,
      notifiedUnits,
    }:
    let
      plain = lib.concatMap (service: service.plain) services;
      excluded = lib.concatMap (service: service.excluded) services;
      keys = lib.concatMap (service: service.keys) services;
      mountPoints = mountPointsOf fileSystems services;
      covered = paths: path: lib.any (directory: within directory path) paths;
    in
    if services == [ ] then
      [ ]
    else if job == null then
      lib.optional (!awaiting)
        "${
          lib.concatMapStringsSep ", " (service: service.title) services
        } keep files that no backup holds: import service-files-backup and set vanixiets.postgresqlBackup.enable"
    else
      lib.optional
        (lib.length mountPoints != 1 || fileSystems.${lib.head mountPoints}.fsType or null != "zfs")
        "the files of ${jobUnit} lie on ${lib.concatStringsSep ", " mountPoints}, not on one ZFS dataset, so no one snapshot holds them"
      ++ lib.optional (
        postgresqlJob != null && job.repository == postgresqlJob.repository
      ) "${jobUnit} shares PostgreSQL's repository, where its snapshots would replace the databases'"
      ++ map (key: "${jobUnit} would upload the key ${key} unencrypted") (
        lib.filter (key: covered plain key && !covered excluded key) keys
      )
      ++ lib.optional (!lib.elem jobUnit notifiedUnits) "${jobUnit} is not in the host's notifiedUnits";

  factsOf = name: hostConfig: {
    services = filesOf hostConfig;
    awaiting = lib.elem name postgresqlBackup.awaitingSecrets;
    job = hostConfig.services.restic.backups.${part} or null;
    postgresqlJob = hostConfig.services.restic.backups.${postgresqlBackup.jobName} or null;
    fileSystems = hostConfig.fileSystems or { };
    notifiedUnits = config.flake.lib.observabilityHosts.${name}.notifiedUnits or [ ];
  };

  module =
    { config, pkgs, ... }:
    let
      cfg = config.vanixiets.postgresqlBackup;
      job = config.services.restic.backups.${part};
      databases = config.services.restic.backups.${postgresqlBackup.jobName};
      services = filesOf config;
      mountPoint = lib.head (mountPointsOf config.fileSystems services);
      snapshot = snapshotOf config.fileSystems.${mountPoint}.device;
      resticCommand = "${lib.getExe job.package}${
        lib.concatMapStrings (option: " -o ${option}") job.extraOptions
      }";
      # Relative to the directory under which the snapshot is mounted, so that
      # restic and tar record each file under its path on the host.
      relative = map (lib.removePrefix "/");
      argumentsOf =
        attribute: lib.escapeShellArgs (relative (lib.concatMap (service: service.${attribute}) services));

      backup = pkgs.writeShellApplication {
        name = "service-files-backup";
        runtimeInputs = [
          config.boot.zfs.package
          pkgs.age
          pkgs.coreutils
          pkgs.gnutar
          pkgs.util-linux
        ];
        text = ''
          umask 077
          files=/run/${jobUnit}/files
          mounted=$files${lib.removeSuffix "/" mountPoint}
          encrypted=${postgresqlBackup.encryptedCopy part}

          # Left by a run that was killed or could not destroy it.
          if zfs list -H -t snapshot ${snapshot} >/dev/null 2>&1; then
            zfs destroy ${snapshot}
          fi
          zfs snapshot ${snapshot}
          # shellcheck disable=SC2329 # called by the trap
          release() {
            cd /
            umount "$mounted" || true
            zfs destroy ${snapshot} || echo "${snapshot} stays until the next run, which begins by destroying it" >&2
          }
          trap release EXIT
          mkdir -p "$mounted"
          mount -t zfs -o ro ${snapshot} "$mounted"
          cd "$files"

          failed=0
          found=()
          find_all() { # <path>...: leaves in `found` those that the snapshot holds
            found=()
            for path; do
              # Of a link only the link would be uploaded.
              if [ -s "$path" ] && [ ! -L "$path" ]; then
                found+=("$path")
              else
                echo "/$path is missing or empty, or a link" >&2
                failed=1
              fi
            done
          }

          find_all ${argumentsOf "keys"}
          keys=("''${found[@]}")
          find_all ${argumentsOf "plain"}
          upload=("''${found[@]}")

          rm -f "$encrypted"
          if [ "''${#keys[@]}" -gt 0 ]; then
            if tar -cf - -- "''${keys[@]}" | age -R /etc/${postgresqlBackup.recipientsFile} > "$encrypted"; then
              upload+=("$encrypted")
            else
              echo "the keys could not be encrypted and are left out" >&2
              failed=1
            fi
          fi

          excluded=(${argumentsOf "excluded"})
          ${resticCommand} backup "''${excluded[@]/#/--exclude=}" -- "''${upload[@]}"
          exit "$failed"
        '';
      };
    in
    {
      config = lib.mkIf (cfg.enable && config.services.postgresql.enable && services != [ ]) {
        services.restic.backups.${part} = {
          repository = "${databases.repository}-${part}";
          inherit (databases)
            environmentFile
            extraOptions
            passwordFile
            pruneOpts
            checkOpts
            ;
          initialize = true;
          createWrapper = true;
          # The timer of a notified unit names its zone, as
          # ./observability-notify.nix asserts.
          timerConfig = {
            OnCalendar = "*-*-* 05:00:00 UTC";
            RandomizedDelaySec = "15m";
            Persistent = true;
          };
        };

        # nixpkgs' job has no paths here, so it only prunes and checks, between
        # the commands below.
        systemd.services.${jobUnit} = {
          # When a boot catches up both, files newer than their database lose
          # nothing, while a database newer than its files names files that no
          # copy holds.
          after = [ "restic-backups-${postgresqlBackup.jobName}.service" ];
          serviceConfig = {
            PrivateMounts = true;
            StateDirectory = "${part}-backup";
            StateDirectoryMode = "0700";
            ExecStart = lib.mkMerge [
              (lib.mkBefore [
                # As in ./postgresql-backup.nix: a stale lock would stop the backup.
                "${resticCommand} unlock"
                (lib.getExe backup)
              ])
              (lib.mkAfter [ "${cfg.stamp} ${part}" ])
            ];
          };
        };

        vanixiets.postgresqlBackup.otherParts = [ part ];
      };
    };
in
{
  flake.lib.serviceFilesBackupObligations = {
    inherit problems factsOf;
    failures = name: hostConfig: problems (factsOf name hostConfig);
  };

  fleetObligations.serviceFilesBackupObligations = {
    classes = [ "nixos" ];
    inherit (config.flake.lib.serviceFilesBackupObligations) failures;
  };

  flake.modules.nixos.service-files-backup = module;
}
