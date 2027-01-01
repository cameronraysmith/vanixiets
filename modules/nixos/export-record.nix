# Records in devloop.export which public commit each push to main became. A
# host's deploy record names the public commit, and the merge queue names the
# commit of the repository that nixbot builds.
#
# The program reads nixbot's database, the logs of its effects and its clone, so
# it runs as nixbot. The unit hides the rest of nixbot's state and nixbot's
# secrets. The file names commits of a private repository, so only the
# collector's group may read it.
{ config, ... }:
let
  inherit (config.flake.lib) fleetConvergence nixbotSecretPaths;
  name = "export-record";
  state = "/var/lib/nixbot";
  logs = "${state}/logs/effects";
  clone = "${state}/clones/github/${fleetConvergence.built.slug}/clone.git";
  file = "/var/log/${name}/exports.jsonl";
in
{
  flake.modules.nixos.export-record =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      users.groups.${name} = { };

      systemd.services.${name} = {
        description = "Record which public commit each push to main became";
        after = [
          "postgresql.service"
          "nixbot.service"
        ];
        path = [ config.services.postgresql.package ];
        environment = {
          PGHOST = "/run/postgresql";
          PGDATABASE = "nixbot";
        };
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.escapeShellArgs [
            (lib.getExe pkgs.export-record)
            "--repository"
            fleetConvergence.built.slug
            "--member"
            "vanixiets"
            "--path"
            "platform/vanixiets"
            "--logs"
            logs
            "--clone"
            clone
            "--out"
            file
          ];
          User = "nixbot";
          Group = name;
          TemporaryFileSystem = "${state}:ro";
          BindReadOnlyPaths = [
            logs
            clone
          ];
          InaccessiblePaths = nixbotSecretPaths;
          LogsDirectory = name;
          LogsDirectoryMode = "0750";
          UMask = "0027";
          MemoryMax = "256M";
          TimeoutStartSec = "4min";
          NoNewPrivileges = true;
          PrivateNetwork = true;
          PrivateTmp = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          ProtectKernelTunables = true;
          ProtectKernelModules = true;
          ProtectKernelLogs = true;
          ProtectControlGroups = true;
          RestrictSUIDSGID = true;
          RestrictAddressFamilies = [ "AF_UNIX" ];
        };
      };
      systemd.timers.${name} = {
        description = "Record the exports every 5 min";
        wantedBy = [ "timers.target" ];
        timerConfig.OnCalendar = "*:4/5 UTC";
      };

      vanixiets.otelCollector.devloopRecordFiles.export = {
        inherit file;
        table = "export";
        group = name;
      };
    };
}
