# The tables of alert episodes, deploys and rule changes, on the store's host.
# fleet-records reads the store as `regulator`, which cannot write, and appends
# the rows that the store lacks, or holds with other fields, to files. The
# collector ships them. The host sets LoadCredential=regulator-password
# (./greptimedb-server.nix) and lists the unit in its notifiedUnits.
{ config, ... }:
let
  inherit (config.flake.lib) devloopCollection fleetRecords otelCollectorSchema;
  inherit (config.flake.lib.nodeExporterTextfile) flag;
  inherit (config.flake.modules.nixos) node-exporter-textfile;
in
{
  flake.lib.fleetRecords = {
    dir = "/var/log/fleet-records";
    unit = "fleet-records";
    seriesName = "vanixiets_fleet_records_last_success_timestamp_seconds";
    tables = [
      "episode"
      "deploy"
      "rule_change"
      "look"
    ];
  };

  flake.modules.nixos.fleet-records =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.fleet-records;
      name = fleetRecords.unit;
      stamp = "/var/lib/${name}/last-success";
      node = config.services.prometheus.exporters.node;
      directory = config.vanixiets.nodeExporter.textfileDirectory;
      publish = pkgs.writeShellScript "fleet-records-publish" ''
        set -eu
        out=${directory}/${name}.prom
        {
          echo "# HELP ${fleetRecords.seriesName} Unix time of the last successful run of fleet-records."
          echo "# TYPE ${fleetRecords.seriesName} gauge"
          echo "${fleetRecords.seriesName} $(${pkgs.coreutils}/bin/stat -c %Y ${stamp})"
        } >"$out.tmp"
        ${pkgs.coreutils}/bin/mv -f "$out.tmp" "$out"
      '';
    in
    {
      imports = [ node-exporter-textfile ];

      options.services.fleet-records.rulesFile = lib.mkOption {
        type = lib.types.str;
        default = config.systemd.services.fleet-alert.environment.FLEET_ALERT_CONFIG;
        defaultText = lib.literalExpression "the configuration that fleet-alert.service runs with";
        description = "The JSON file whose field `rules` holds the alert rules that run.";
      };

      options.services.fleet-records.evaluatedFile = lib.mkOption {
        type = lib.types.str;
        default = devloopCollection.alertEvaluatedFile;
        description = "Path to the JSON file in which the alert evaluator stores the time window it last evaluated.";
      };

      config = {
        # A static user, because a dynamic user's logs directory sits under
        # /var/log/private, which the collector cannot enter.
        users.users.${name} = {
          isSystemUser = true;
          group = name;
        };
        users.groups.${name} = { };

        systemd.services.${name} = {
          description = "Make the tables of alert episodes, deploys and rule changes";
          after = [
            "greptimedb.service"
            "greptimedb-schema.service"
          ];
          serviceConfig = {
            Type = "oneshot";
            # The file sits in the state directory of a dynamic user, which only
            # root can enter. Without SetCredential, its absence before the
            # evaluator's first run would fail this unit; with it, the program
            # reports a file without a span.
            LoadCredential = [ "evaluated:${cfg.evaluatedFile}" ];
            SetCredential = "evaluated:{}";
            # The system as the link that activation makes: its age says how
            # long the host has run it.
            ExecStart = lib.escapeShellArgs [
              (lib.getExe pkgs.fleet-records-run)
              fleetRecords.dir
              stamp
              (lib.getExe pkgs.fleet-records)
              "--store"
              "http://${config.services.greptimedb.settings.http.addr}"
              "--database"
              "devloop"
              "--user"
              "regulator"
              "--password-file"
              "%d/regulator-password"
              "--rules"
              cfg.rulesFile
              "--host"
              config.networking.hostName
              "--system"
              "/run/current-system"
              "--evaluated"
              "%d/evaluated"
              "--out"
              fleetRecords.dir
            ];
            User = name;
            Group = name;
            StateDirectory = name;
            StateDirectoryMode = "0755";
            LogsDirectory = name;
            LogsDirectoryMode = "0750";
            UMask = "0027";
            MemoryMax = "256M";
            TimeoutStartSec = "4min";
            NoNewPrivileges = true;
            PrivateTmp = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            ProtectKernelTunables = true;
            ProtectKernelModules = true;
            ProtectKernelLogs = true;
            ProtectControlGroups = true;
            RestrictSUIDSGID = true;
            RestrictAddressFamilies = [
              "AF_UNIX"
              "AF_INET"
              "AF_INET6"
            ];
          };
        };
        systemd.timers.${name} = {
          description = "Make the tables of alert episodes, deploys and rule changes every 5 min";
          wantedBy = [ "timers.target" ];
          timerConfig.OnCalendar = "*:2/5 UTC";
        };

        # Made once, so the age counts from here until the first success.
        systemd.tmpfiles.rules = [
          "d /var/lib/${name} 0755 ${name} ${name} -"
          "f ${stamp} 0644 ${name} ${name} -"
        ];
        vanixiets.nodeExporter.textfileWriters = [ name ];
        # Every minute, so that HostProbeStale sees a fresh file whatever the
        # program does.
        systemd.services."${name}-publish" = {
          restartIfChanged = false;
          description = "Publish the time of fleet-records' last success";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${publish}";
            User = node.user;
            Group = node.group;
            ReadWritePaths = [ directory ];
            UMask = "0022";
            MemoryMax = "32M";
            NoNewPrivileges = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            PrivateTmp = true;
          };
        };
        systemd.timers."${name}-publish" = {
          description = "Every minute: publish the time of fleet-records' last success";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "1min";
            OnUnitActiveSec = "60s";
            AccuracySec = "5s";
          };
        };

        assertions = [
          {
            assertion = lib.all (
              table: otelCollectorSchema.devloop.tables.${table}.rewritten or false
            ) fleetRecords.tables;
            message = "fleet-records: every table of ${builtins.toJSON fleetRecords.tables} must be `rewritten` in otelCollectorSchema.devloop.tables, or an older row could replace a newer one.";
          }
          {
            assertion =
              node.enable
              && lib.elem fleetRecords.seriesName otelCollectorSchema.nodeExporterKeep
              && lib.elem "${flag}=${directory}" node.extraFlags;
            message = "fleet-records: node_exporter must run its textfile collector on ${directory} and nodeExporterKeep must keep ${fleetRecords.seriesName}, or FleetRecordsStale never sees a success.";
          }
        ];

        vanixiets.otelCollector.devloopRecordFiles = lib.listToAttrs (
          map (
            table:
            lib.nameValuePair "fleet-records-${lib.replaceStrings [ "_" ] [ "-" ] table}" {
              file = "${fleetRecords.dir}/${table}.jsonl";
              inherit table;
              group = name;
              rotated = true;
            }
          ) fleetRecords.tables
        );
      };
    };
}
