# Every minute, how many sign-ins this host's sign-in servers let through and
# refused on their pages within the last hour, from their journals
# (pkgs/by-name/sign-in-refusals). SignInRefusesEverybody
# (./fleet-alert/rules.nix) reads it: a page that opens and then refuses
# everybody looks healthy to web-reach-probe, which has no account.
{ config, lib, ... }:
let
  inherit (config.flake.lib) otelCollectorSchema signInRefusals;
  writer = "sign-in-refusals";
in
{
  flake.lib.signInRefusals.seriesNames = [ "vanixiets_sign_in_last_hour" ];

  flake.modules.nixos.sign-in-refusals =
    { config, pkgs, ... }:
    let
      node = config.services.prometheus.exporters.node;
      directory = config.vanixiets.nodeExporter.textfileDirectory;
      servers =
        lib.optional config.services.kanidm.server.enable "${config.services.kanidm.server.settings.domain}=kanidm:kanidm.service"
        ++ lib.mapAttrsToList (name: instance: "${instance.domain}=rauthy:rauthy-${name}.service") (
          config.vanixiets.rauthy or { }
        );
    in
    {
      assertions = [
        {
          assertion = servers != [ ];
          message = "sign-in-refusals: ${config.networking.hostName} runs no sign-in server.";
        }
        {
          assertion = lib.all (
            name: lib.elem name otelCollectorSchema.nodeExporterKeep
          ) signInRefusals.seriesNames;
          message = "sign-in-refusals: nodeExporterKeep must keep ${lib.concatStringsSep ", " signInRefusals.seriesNames}.";
        }
      ];

      vanixiets.nodeExporter.textfileWriters = [ writer ];

      systemd.services.sign-in-refusals = {
        description = "Count the sign-ins let through and refused in the last hour";
        serviceConfig = {
          Type = "oneshot";
          TimeoutStartSec = "45s";
          ExecStart = lib.escapeShellArgs (
            [
              (lib.getExe pkgs.sign-in-refusals)
              "${directory}/${writer}.prom"
              "-1h"
            ]
            ++ servers
          );
          User = node.user;
          Group = node.group;
          SupplementaryGroups = [ "systemd-journal" ];
          ReadWritePaths = [ directory ];
          UMask = "0022";
          MemoryMax = "256M";
          NoNewPrivileges = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          PrivateTmp = true;
          PrivateNetwork = true;
        };
      };

      systemd.timers.sign-in-refusals = {
        description = "Every minute: count the sign-ins let through and refused";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "1min";
          OnUnitActiveSec = "60s";
          AccuracySec = "5s";
        };
      };
    };
}
