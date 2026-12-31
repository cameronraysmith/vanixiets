# Nightly off-host backups of a host's PostgreSQL databases (openspec change
# back-up-postgresql-off-host, design D2-D11, D15).
#
# Where vanixiets.postgresqlBackup.enable is set on a host running
# PostgreSQL:
# - services.postgresqlBackup dumps each database of the backup set,
#   `ensureDatabases` minus vanixiets.postgresqlCollation.parkedDatabases
#   (D2), as uncompressed `pg_dump -C` SQL into
#   flake.lib.postgresqlBackup.location, with no timer of its own (D3);
#   postgresql-dump-globals.service writes the roles beside them.
# - restic-backups-postgresql, nightly at 02:30 UTC, starts every dump in its
#   prepare step and fails if any fails. It then uploads the dump files, and
#   the services' own copies described below, to its repository in R2 bucket
#   sciexp-postgresql-backup under the host's name. Last, it prunes to 7 daily,
#   4 weekly and 6 monthly copies and reads back a tenth of the repository.
#   `restic-postgresql` is the job's wrapper for listing and restoring.
# - The key and the repository password are the `vanixiets.secrets` entries
#   postgresql-backup-r2 (prompted, hidden) and postgresql-backup-restic
#   (generated) (D8). Never regenerate postgresql-backup-restic: the
#   repository is readable only with the password it was created under.
# - The run also uploads the newest copy of each service that writes its own,
#   `ownCopiesOf` below, encrypted with age for the root and recovery keys
#   alone before restic sees it, so magnetite cannot open it again. One found
#   wanting by <service>-backup-check fails the run after everything else is
#   uploaded, pruned and checked. A restore selects its snapshot by the
#   version file's path, so that path stays fixed.
# - Each part, `postgresql`, every such service and the files that
#   ./service-files-backup.nix uploads, has the time of its last
#   complete copy in metricsDirectory. The job and, every minute,
#   postgresql-backup-metric publish them all to the textfile directory; a
#   part without a time gets the present one, so one never copied ages too.
#   fleet-alert's PostgresqlBackupStale fires for a part after 36 h.
#
# The option is off by default: declaring the generators makes
# `clan machines update` run them for the host before any deploy, and an
# unattended deploy would prompt for the key or generate the restic password
# outside the repository. A host turns it on in the commit that adds its
# generated vars, and leaves flake.lib.postgresqlBackup.awaitingSecrets in
# that commit.
#
# flake.lib.postgresqlBackupObligations.failures, asserted on every machine
# check by modules/checks/machines.nix, fails a PostgreSQL host that neither
# backs up nor awaits its secrets, one that backs up while still listed as
# awaiting them, and one that backs up without its vars in the repository. It
# also fails every drift of the backup set, the dumps' timers, the uploaded
# paths, the prepare step and the notified units from each other, and a
# compressed dump. It fails a service that should write its own copies when it
# writes none, and when its host runs no PostgreSQL. It fails a copy that is
# not uploaded, is uploaded unencrypted, or is encrypted for anything but the
# root and recovery keys. checks.x86_64-linux.postgresql-backup-obligations
# judges the judge over literal fixtures.
#
# Imported by the host that enables it (machines/nixos/magnetite); the judge
# reads every other host's vanixiets.postgresqlBackup.enable with `or false`.
# vmTests.x86_64-linux.postgresql-backup-restore drops and restores two
# databases from the job's own snapshot, and kanidm-backup-restore and
# rauthy-backup-restore restore those services from it; rerun all three on
# every change to this module.
{ config, lib, ... }:
let
  inherit (config.flake) modules;
  schema = config.flake.lib.otelCollectorSchema;
  inherit (config.flake.lib) vars;
  inherit (config.flake.lib.nodeExporterTextfile) flag;

  location = "/var/backup/postgresql-nightly";
  jobName = "postgresql";
  metricsDirectory = "/var/lib/postgresql-backup-metrics";
  seriesName = "vanixiets_postgresql_backup_last_success_timestamp_seconds";
  writer = "postgresql-backup";
  bucket = "sciexp-postgresql-backup";
  endpoint = "https://1ece4a9a8f092f8cbdd679d22b9ecb1f.r2.cloudflarestorage.com";
  generators = {
    r2 = "postgresql-backup-r2";
    restic = "postgresql-backup-restic";
  };
  # PostgreSQL hosts whose vars the operator has not yet generated; such a
  # host runs with the backup off and the obligation accepts it.
  awaitingSecrets = [ ];

  # The services of a host that write their own copies.
  # - file: extended regular expression of a copy's name; the names sort by
  #   age and hold neither a space nor a slash;
  # - also: files and folders beside the copy that go into the encrypted file with it;
  #   without one, or with an old one, the copy is uploaded all the same, and
  #   the run fails;
  # - after: the unit that makes the copy, so that the check waits for it;
  # - disabled: why the service writes none; without it, it writes them;
  # - check: shell text over `$newest`, the newest copy; it calls
  #   `refuse <reason>` or sets `version`.
  ownCopiesOf =
    hostConfig:
    let
      kanidm = hostConfig.services.kanidm or { };
    in
    lib.optional (kanidm.server.enable or false) (
      {
        name = "kanidm";
        title = "Kanidm";
        directory = kanidm.server.settings.online_backup.path;
        file = "backup-[0-9TZ:.-]+[.]json[.]gz";
        # Kanidm keeps no list of deleted accounts, so nothing names those that
        # a restore brings back.
        also = [ ];
        tools = pkgs: [
          pkgs.gzip
          pkgs.jq
        ];
        check = ''
          # Kanidm writes under the final name, so a file cut short looks finished.
          series=$(gzip -dc "$newest" 2>/dev/null | jq -er .version 2>/dev/null) ||
            refuse "$newest is incomplete"
          # kanidmd restores only a backup of its own release series.
          [ "$series" = ${lib.versions.majorMinor kanidm.package.version} ] ||
            refuse "$newest was written by Kanidm $series, and this host runs ${kanidm.package.version}"
          version=${kanidm.package.version}
        '';
      }
      // lib.optionalAttrs (kanidm.server.settings.online_backup.versions == 0) {
        disabled = "services.kanidm.server.settings.online_backup.versions is 0";
      }
    )
    ++ lib.mapAttrsToList (instance: rauthy: {
      name = "rauthy-${instance}";
      title = "Rauthy ${instance}";
      directory = rauthy.backupDirectory;
      file = "backup_node_1_[0-9]+[.]sqlite";
      # rauthy-<name>-deletions.service writes it every night at 02:15 UTC,
      # also when no account was deleted, so an old one means that the unit
      # did not run. An account copied without the list can be deleted again
      # after a restore; one that was never copied is lost.
      also = [ "deletions.txt" ];
      tools = pkgs: [ pkgs.sqlite ];
      check = ''
        ask() { sqlite3 -readonly "file:$newest?immutable=1" "$1" 2>/dev/null || true; }
        [ "$(ask 'PRAGMA integrity_check')" = ok ] || refuse "$newest is incomplete"
        # Eight bytes of length, then the version's text.
        version=$(ask "SELECT CAST(substr(data, 9) AS TEXT) FROM config WHERE id = 'db_version'")
        [[ $version =~ ^[0-9]+[.][0-9]+[.][0-9]+$ ]] || refuse "$newest names no version of Rauthy"
        # Rauthy brings an older database up to date, never a newer one back.
        [ "$(printf '%s\n' "$version" ${rauthy.package.version} | sort -V | tail -n 1)" = ${rauthy.package.version} ] ||
          refuse "$newest was written by Rauthy $version, and this host runs ${rauthy.package.version}"
      '';
    }) (hostConfig.vanixiets.rauthy or { })
    # One with made-up data loses nothing that anybody needs.
    ++ lib.mapAttrsToList (instance: ironstar: {
      name = "ironstar-${instance}";
      title = "ironstar ${instance}";
      directory = ironstar.backupDirectory;
      file = "ironstar_[0-9]+[.]db";
      # The tables, without which the database is not whole.
      also = map (lib.removePrefix "${ironstar.backupDirectory}/") (
        lib.remove ironstar.backupDirectory ironstar.backupPaths
      );
      after = "ironstar-${instance}-copy.service";
      tools = pkgs: [ pkgs.sqlite ];
      check = ''
        [ "$(sqlite3 -readonly "file:$newest?immutable=1" 'PRAGMA integrity_check' 2>/dev/null || true)" = ok ] ||
          refuse "$newest is incomplete"
        version=${lib.getVersion ironstar.package}
      '';
    }) (lib.filterAttrs (_: ironstar: !ironstar.madeUpData) (hostConfig.vanixiets.ironstar or { }))
    ++ lib.mapAttrsToList (unit: totum: {
      name = unit;
      title = unit;
      inherit (totum) directory;
      file = "totum_[0-9]+[.]db";
      # The files beside questions, whose names are in the database.
      also = [ "scores" ];
      after = "${unit}-copy.service";
      tools = pkgs: [
        pkgs.chosen-build
        pkgs.sqlite
      ];
      check = ''
        [ "$(sqlite3 -readonly "file:$newest?immutable=1" 'PRAGMA integrity_check' 2>/dev/null || true)" = ok ] ||
          refuse "$newest is incomplete"
        # An older build would refuse the copy, so a restore begins with this one.
        version=$(chosen-build name ${totum.program}) || refuse "it is not known which build wrote $newest"
      '';
    }) (lib.filterAttrs (_: totum: totum.upload) (hostConfig.vanixiets.totumCopies or { }));
  ownCopyMaxAgeSeconds = 24 * 60 * 60;
  checkUnit = name: "${name}-backup-check";
  versionFile = name: "/var/lib/${name}-backup/version";
  encryptedCopy = name: "/var/lib/${name}-backup/copy.tar.age";

  # Relative to /etc: who can open the encrypted copies.
  recipientsFile = "postgresql-backup/own-copy-recipients";
  keysOf = file: map (key: key.publickey) (lib.importJSON file);
  custodianKeys = lib.concatMap (user: keysOf ../../sops/users/${user}/key.json) [
    "root"
    "recovery"
  ];
  machineKeys = lib.concatMap (machine: keysOf ../../sops/machines/${machine}/key.json) (
    lib.attrNames (builtins.readDir ../../sops/machines)
  );

  dumpUnit = db: "postgresqlBackup-${db}";
  globalsUnit = "postgresql-dump-globals";
  jobUnit = "restic-backups-${jobName}";

  # The pure judge (design D15). `facts`:
  # - postgresql: { enable; ensureDatabases; };
  # - enable: vanixiets.postgresqlBackup.enable;
  # - awaiting: the host is in awaitingSecrets;
  # - secretsGenerated: both generators' deployed files are in the repository;
  # - parked: vanixiets.postgresqlCollation.parkedDatabases;
  # - postgresqlBackup: { databases; compression; location; };
  # - ownCopies: ownCopiesOf the host; name, title, directory and disabled are
  #   read;
  # - recipients: the age recipients of the encrypted copies;
  # - custodianKeys: the keys that must open them, and no other;
  # - machineKeys: the machines' keys;
  # - services: systemd.services;
  # - restic: services.restic.backups.postgresql, or null;
  # - notifiedUnits: the host's row in flake.lib.observabilityHosts.
  problems =
    {
      postgresql,
      enable,
      awaiting,
      secretsGenerated,
      parked,
      postgresqlBackup,
      ownCopies,
      recipients,
      custodianKeys,
      machineKeys,
      services,
      restic,
      notifiedUnits,
    }:
    let
      backupSet = lib.subtractLists parked postgresql.ensureDatabases;
      dumped = postgresqlBackup.databases;
      paths = if restic == null then [ ] else restic.paths or [ ];
      prepare = if restic == null then "" else toString (restic.backupPrepareCommand or "");
      units = map dumpUnit dumped ++ [ globalsUnit ] ++ map (copy: checkUnit copy.name) ownCopies;
      dynamicPaths = if restic == null then "" else toString (restic.dynamicFilesFrom or "");
    in
    if !postgresql.enable then
      map (
        copy:
        "${copy.title} runs without PostgreSQL, whose backup job is what carries its copy off the host (D18)"
      ) ownCopies
    else if !enable then
      lib.optional (!awaiting)
        "PostgreSQL runs without vanixiets.postgresqlBackup.enable, and the host is not in flake.lib.postgresqlBackup.awaitingSecrets"
    else
      lib.optional awaiting "vanixiets.postgresqlBackup.enable is set but the host is still in flake.lib.postgresqlBackup.awaitingSecrets"
      ++
        lib.optional (!secretsGenerated)
          "vanixiets.postgresqlBackup.enable is set but the vars of ${generators.r2} and ${generators.restic} are not in the repository; run `clan vars generate` for both first, or a deploy would generate the repository password outside the repository"
      ++ map (db: "database ${db} is not in services.postgresqlBackup.databases") (
        lib.subtractLists dumped backupSet
      )
      ++ map (db: "${dumpUnit db} has a timer of its own; the backup job starts the dumps (D4)") (
        lib.filter (db: lib.toList (services.${dumpUnit db}.startAt or [ ]) != [ ]) dumped
      )
      ++ lib.optional (
        postgresqlBackup.compression != "none"
      ) "services.postgresqlBackup.compression is ${postgresqlBackup.compression}, not none (D3)"
      ++ map (file: "${file} is not in the backup job's paths") (
        lib.filter (file: !lib.elem file paths) (
          map (db: "${postgresqlBackup.location}/${db}.sql") dumped
          ++ [ "${postgresqlBackup.location}/globals.sql" ]
        )
      )
      ++
        map
          (
            copy:
            "the backup job's dynamicFilesFrom does not name ${copy.title}'s copy through ${versionFile copy.name} (D18)"
          )
          (
            lib.filter (
              copy: !(copy ? disabled) && !lib.hasInfix (versionFile copy.name) dynamicPaths
            ) ownCopies
          )
      ++ map (copy: "${copy.disabled}, so ${copy.title} writes no copy to upload (D17)") (
        lib.filter (copy: copy ? disabled) ownCopies
      )
      ++ map (copy: "the backup job uploads ${copy.title}'s copies unencrypted, from ${copy.directory}") (
        lib.filter (
          copy:
          lib.hasInfix copy.directory dynamicPaths || lib.any (path: lib.hasPrefix copy.directory path) paths
        ) ownCopies
      )
      ++
        lib.optional (lib.subtractLists recipients custodianKeys != [ ])
          "/etc/${recipientsFile} lacks a root key or the recovery key, so its holder could not restore a copy"
      ++ lib.optional (
        lib.subtractLists custodianKeys recipients != [ ]
      ) "/etc/${recipientsFile} names a key that is neither a root key nor the recovery key"
      ++
        lib.optional (lib.intersectLists machineKeys recipients != [ ])
          "/etc/${recipientsFile} names a machine's key, so whoever is root there could open every copy in the bucket"
      ++ map (unit: "${unit}.service is not started by the backup job's backupPrepareCommand") (
        lib.filter (unit: !lib.hasInfix "${unit}.service" prepare) units
      )
      ++ map (unit: "${unit} is not in the host's notifiedUnits") (
        lib.filter (unit: !lib.elem unit notifiedUnits) ([ jobUnit ] ++ units)
      );

  factsOf = name: hostConfig: {
    postgresql = {
      enable = hostConfig.services.postgresql.enable or false;
      ensureDatabases = hostConfig.services.postgresql.ensureDatabases or [ ];
    };
    enable = hostConfig.vanixiets.postgresqlBackup.enable or false;
    awaiting = lib.elem name awaitingSecrets;
    secretsGenerated =
      vars.exists {
        machine = name;
        generator = generators.r2;
        file = "env";
      }
      && vars.exists {
        machine = name;
        generator = generators.restic;
        file = "password";
      };
    parked = hostConfig.vanixiets.postgresqlCollation.parkedDatabases or [ ];
    postgresqlBackup = {
      inherit (hostConfig.services.postgresqlBackup) databases compression location;
    };
    ownCopies = ownCopiesOf hostConfig;
    recipients = lib.filter (line: line != "") (
      lib.splitString "\n" (
        toString (hostConfig.environment.etc.${recipientsFile} or { text = ""; }).text
      )
    );
    inherit custodianKeys machineKeys;
    services = hostConfig.systemd.services;
    restic = hostConfig.services.restic.backups.${jobName} or null;
    notifiedUnits = config.flake.lib.observabilityHosts.${name}.notifiedUnits or [ ];
  };

  module =
    {
      config,
      pkgs,
      ...
    }:
    let
      cfg = config.vanixiets.postgresqlBackup;
      node = config.services.prometheus.exporters.node;
      directory = config.vanixiets.nodeExporter.textfileDirectory;
      published = "${directory}/${writer}.prom";
      backupSet = lib.subtractLists config.vanixiets.postgresqlCollation.parkedDatabases config.services.postgresql.ensureDatabases;
      units = map (db: "${dumpUnit db}.service") backupSet ++ [ "${globalsUnit}.service" ];
      gens = config.vanixiets.secrets;
      ownCopies = lib.filter (copy: !(copy ? disabled)) (ownCopiesOf config);
      parts = [ "postgresql" ] ++ map (copy: copy.name) ownCopies ++ cfg.otherParts;

      # Writes the times of the given parts, then publishes all parts', each
      # by write-then-rename, so node_exporter never reads a partial file.
      stamp = pkgs.writeShellScript "postgresql-backup-stamp" ''
        set -eu
        PATH=${pkgs.coreutils}/bin
        write() {
          date +%s > "${metricsDirectory}/$1.tmp"
          mv -f "${metricsDirectory}/$1.tmp" "${metricsDirectory}/$1"
        }
        for part; do write "$part"; done
        {
          echo "# HELP ${seriesName} Unix time of the last backup run that uploaded a complete copy of the part and whose prune and check succeeded."
          echo "# TYPE ${seriesName} gauge"
          for part in ${lib.escapeShellArgs parts}; do
            [ -e "${metricsDirectory}/$part" ] || write "$part"
            echo "${seriesName}{part=\"$part\"} $(cat "${metricsDirectory}/$part")"
          done
        } > ${published}.tmp
        chmod 0644 ${published}.tmp
        mv -f ${published}.tmp ${published}
      '';
      # The job's last command: everything else is uploaded, pruned and
      # checked by now, whatever this finds.
      conclude = pkgs.writeShellScript "postgresql-backup-conclude" ''
        set -eu
        failed=0
        complete=(postgresql)
        ${lib.concatMapStrings (copy: ''
          if [ ! -e ${versionFile copy.name} ]; then
            echo "PostgreSQL's copy is uploaded; ${copy.title}'s is not in it. The journal of ${checkUnit copy.name}.service says why." >&2
            failed=1
          elif ${config.systemd.package}/bin/systemctl is-failed --quiet ${checkUnit copy.name}.service; then
            echo "PostgreSQL's copy and ${copy.title}'s are uploaded, but ${copy.title}'s is not complete. The journal of ${checkUnit copy.name}.service says what is missing." >&2
            failed=1
          else
            complete+=(${copy.name})
          fi
        '') ownCopies}
        ${stamp} "''${complete[@]}"
        exit "$failed"
      '';
      resticCommand =
        let
          job = config.services.restic.backups.${jobName};
        in
        "${lib.getExe job.package}${lib.concatMapStrings (option: " -o ${option}") job.extraOptions}";
    in
    {
      # vanixiets.secrets, which the module system requires on hosts
      # without the NixOS base too.
      imports = [ modules.nixos.secrets ];

      options.vanixiets.postgresqlBackup = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Back up this host's PostgreSQL databases to R2 nightly. Set it in the commit that adds the host's generated postgresql-backup-r2 and postgresql-backup-restic vars.";
        };
        otherParts = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          internal = true;
          description = "Parts that a job of their own uploads. Their success times are published with this job's, and that job records them with `stamp`.";
        };
        stamp = lib.mkOption {
          type = lib.types.package;
          internal = true;
          readOnly = true;
          description = "Program that records the present time as the last success of the parts named in its arguments.";
        };
      };

      config = lib.mkIf (cfg.enable && config.services.postgresql.enable) (
        lib.mkMerge [
          {
            assertions = [
              {
                assertion =
                  node.enable
                  && lib.elem seriesName schema.nodeExporterKeep
                  && lib.elem "${flag}=${directory}" node.extraFlags;
                message = "postgresql-backup: node_exporter must run its textfile collector on ${directory} and nodeExporterKeep must keep ${seriesName}, or PostgresqlBackupStale never sees a backup.";
              }
            ];

            vanixiets.postgresqlBackup = { inherit stamp; };

            environment.etc.${recipientsFile}.text = lib.concatLines custodianKeys;

            services.postgresqlBackup = {
              enable = true;
              databases = backupSet;
              compression = "none";
              startAt = [ ];
              inherit location;
            };

            systemd.services.${globalsUnit} = {
              description = "Dump of PostgreSQL's roles and tablespaces";
              requires = [ "postgresql.target" ];
              after = [ "postgresql.target" ];
              path = [
                pkgs.coreutils
                config.services.postgresql.package
              ];
              script = ''
                set -e -o pipefail
                umask 0077
                pg_dumpall --globals-only > ${location}/globals.sql.in-progress
                mv ${location}/globals.sql.in-progress ${location}/globals.sql
              '';
              serviceConfig = {
                Type = "oneshot";
                User = "postgres";
              };
            };

            services.restic.backups.${jobName} = {
              repository = "s3:${endpoint}/${bucket}/${config.networking.hostName}";
              extraOptions = [
                "s3.bucket-lookup=path"
                "s3.region=auto"
              ];
              initialize = true;
              createWrapper = true;
              paths = map (db: "${location}/${db}.sql") backupSet ++ [ "${location}/globals.sql" ];
              # Sequentially, so one dump at a time holds memory; every dump
              # is attempted, and any failure fails the job before upload.
              backupPrepareCommand = ''
                #!${pkgs.runtimeShell}
                failed=0
                for unit in ${lib.escapeShellArgs units}; do
                  ${config.systemd.package}/bin/systemctl start --wait "$unit" || {
                    echo "$unit failed" >&2
                    failed=1
                  }
                done
                ${lib.concatMapStrings (copy: ''
                  ${pkgs.coreutils}/bin/rm -f ${versionFile copy.name} ${encryptedCopy copy.name}
                  ${config.systemd.package}/bin/systemctl start --wait ${checkUnit copy.name}.service ||
                    echo "${checkUnit copy.name}.service failed; this run will fail at its end" >&2
                '') ownCopies}
                exit "$failed"
              '';
              dynamicFilesFrom = lib.mkIf (ownCopies != [ ]) ''
                #!${pkgs.runtimeShell}
                set -eu
                ${lib.concatMapStrings (copy: ''
                  if [ -e ${versionFile copy.name} ]; then
                    printf '%s\n' ${versionFile copy.name} ${encryptedCopy copy.name}
                  fi
                '') ownCopies}
              '';
              # The timer of a notified unit names its zone, as
              # modules/nixos/observability-notify.nix asserts.
              timerConfig = {
                OnCalendar = "*-*-* 02:30:00 UTC";
                RandomizedDelaySec = "15m";
                Persistent = true;
              };
              pruneOpts = [
                "--keep-daily 7"
                "--keep-weekly 4"
                "--keep-monthly 6"
                "--group-by host"
              ];
              checkOpts = [ "--read-data-subset=10%" ];
            };

            systemd.services.${jobUnit}.serviceConfig = {
              # restic refuses the backup's lock while any exclusive lock
              # is in the repository, stale or not, and nixpkgs runs
              # `unlock` only after the backup, so a run interrupted in its
              # prune or check would fail every later run. `unlock` removes
              # only stale locks: one older than 30 minutes, which a running
              # restic refreshes every 5, or one taken on this host by a
              # process that is gone (restic 0.20.0,
              # internal/repository/lock_file.go).
              ExecStart = lib.mkMerge [
                (lib.mkBefore [ "${resticCommand} unlock" ])
                # Before ExecStartPost, whose hook posts RESOLVED.
                (lib.mkAfter [ "${conclude}" ])
              ];
            };

            vanixiets.nodeExporter.textfileWriters = [ writer ];

            systemd.tmpfiles.settings."10-postgresql-backup-metrics".${metricsDirectory}.d = {
              user = "root";
              group = "root";
              mode = "0755";
            };

            systemd.services.postgresql-backup-metric = {
              restartIfChanged = false;
              description = "Seed and publish the last successful PostgreSQL backup time";
              wantedBy = [ "multi-user.target" ];
              script = "${stamp}";
              serviceConfig = {
                Type = "oneshot";
                MemoryMax = "32M";
              };
            };

            systemd.timers.postgresql-backup-metric = {
              description = "Every minute: publish the last successful PostgreSQL backup time";
              wantedBy = [ "timers.target" ];
              timerConfig = {
                OnBootSec = "1min";
                OnUnitActiveSec = "60s";
                AccuracySec = "5s";
              };
            };
          }
          {
            services.restic.backups.${jobName} = {
              passwordFile = lib.mkDefault gens.${generators.restic}.files.password.path;
              environmentFile = lib.mkDefault gens.${generators.r2}.files.env.path;
            };
          }
          {
            vanixiets.secrets.${generators.r2} = {
              prompts.access-key = {
                description = ''
                  Cloudflare R2 S3 access key ID of an Account API token with
                  Object Read & Write on bucket ${bucket} only. Minted in the
                  Cloudflare dashboard; used by no other service.
                '';
                type = "hidden";
                persist = true;
                display = {
                  group = "postgresql-backup";
                  label = "AWS_ACCESS_KEY_ID";
                };
              };
              prompts.secret-key = {
                description = "Cloudflare R2 S3 secret access key paired with the access key ID above.";
                type = "hidden";
                persist = true;
                display = {
                  group = "postgresql-backup";
                  label = "AWS_SECRET_ACCESS_KEY";
                };
              };
              files.access-key.deploy = false;
              files.secret-key.deploy = false;
              files.env = { };
              script = ''
                {
                  printf 'AWS_ACCESS_KEY_ID=%s\n' "$(cat "$prompts/access-key")"
                  printf 'AWS_SECRET_ACCESS_KEY=%s\n' "$(cat "$prompts/secret-key")"
                } > "$out/env"
              '';
            };

            vanixiets.secrets.${generators.restic} = {
              files.password = { };
              runtimeInputs = [
                pkgs.openssl
                pkgs.coreutils
              ];
              script = ''
                openssl rand -base64 32 | tr -d '\n' > "$out/password"
              '';
            };
          }
          (lib.mkIf (ownCopies != [ ]) {
            systemd.services = lib.listToAttrs (
              map (
                copy:
                lib.nameValuePair (checkUnit copy.name) {
                  description = "Check that ${copy.title}'s newest copy of itself is recent, complete and restorable by this host's version, and encrypt it for the backup";
                  path = [
                    pkgs.age
                    pkgs.coreutils
                    pkgs.gnutar
                  ]
                  ++ copy.tools pkgs;
                  after = lib.optional (copy ? after) copy.after;
                  script = ''
                    set -o pipefail
                    refuse() {
                      echo "${copy.title}'s backup is left out of this run: $1" >&2
                      exit 1
                    }
                    fault() { # <file or folder>: what is wrong with it, if anything
                      # A link could name a file its owner may not read.
                      if [ -L "$1" ] || { [ ! -f "$1" ] && [ ! -d "$1" ]; }; then
                        echo "$1 is missing"
                        return
                      fi
                      age=$(($(date +%s) - $(stat -c %Y "$1")))
                      if [ "$age" -gt ${toString ownCopyMaxAgeSeconds} ]; then echo "$1 is $age s old"; fi
                    }
                    newest=$(find ${copy.directory} -maxdepth 1 -type f -regextype posix-extended \
                      -regex '.*/${copy.file}' 2>/dev/null | sort | tail -n 1) || true
                    [ -n "$newest" ] || refuse "${copy.directory} holds none"
                    found=$(fault "$newest")
                    [ -z "$found" ] || refuse "the newest, $found"
                    ${copy.check}
                    files=("''${newest##*/}")
                    for also in ${lib.escapeShellArgs copy.also}; do
                      found=$(fault ${copy.directory}/"$also")
                      if [ -n "$found" ]; then
                        echo "${copy.title}'s backup is not complete: $found" >&2
                        failed=1
                      fi
                      if [ -e ${copy.directory}/"$also" ] && [ ! -L ${copy.directory}/"$also" ]; then files+=("$also"); fi
                    done
                    # A pipe, so that no second plain copy reaches the disk.
                    tar -C ${copy.directory} -cf - -- "''${files[@]}" |
                      age -R /etc/${recipientsFile} > ${encryptedCopy copy.name} ||
                      refuse "the newest could not be encrypted"
                    [ "$(head -c 21 ${encryptedCopy copy.name})" = age-encryption.org/v1 ] ||
                      refuse "encrypting the newest left no encrypted file"
                    printf '%s %s\n' "$version" "''${newest##*/}" > ${versionFile copy.name}.tmp
                    mv ${versionFile copy.name}.tmp ${versionFile copy.name}
                    exit "''${failed:-0}"
                  '';
                  serviceConfig = {
                    Type = "oneshot";
                    StateDirectory = "${copy.name}-backup";
                    StateDirectoryMode = "0700";
                  };
                }
              ) ownCopies
            );
          })
        ]
      );
    };
in
{
  flake.lib.postgresqlBackup = {
    inherit
      location
      jobName
      metricsDirectory
      seriesName
      bucket
      awaitingSecrets
      versionFile
      encryptedCopy
      recipientsFile
      custodianKeys
      ;
  };

  flake.lib.postgresqlBackupObligations = {
    inherit problems factsOf;
    failures = name: hostConfig: problems (factsOf name hostConfig);
  };

  fleetObligations.postgresqlBackupObligations.failures =
    config.flake.lib.postgresqlBackupObligations.failures;

  flake.modules.nixos.postgresql-backup = module;

  flake.secretRotation.secrets = {
    "vars:${generators.r2}" = {
      origin = "issued";
      place = "cloudflare";
      procedure = "reissue-prompt";
      class = "cloud-admin";
      ends = "unknown";
      overlap = true;
    };
    "vars:${generators.restic}" = {
      origin = "generated";
      place = "clan";
      procedure = "event-only";
      class = "data-key";
    };
  };
}
