# What a stranger gets from each `mesh` web service, asked every minute by a
# host that is a mesh member and has public addresses of its own, for
# MeshServiceOpen and MeshServiceUnproven (./fleet-alert/rules.nix). With no
# `mesh` service the module, its series in nodeExporterKeep and the rules are
# all absent.
{ config, lib, ... }:
let
  inherit (config.flake.lib) hosts meshWebServices webReach;

  probeConfig =
    {
      resolver ? "9.9.9.9",
      services,
    }:
    {
      inherit resolver services;
      inherit (webReach) refusal;
    };

  services = lib.mapAttrsToList (name: service: {
    inherit name;
    publicName = lib.head hosts.${service.host}.endpoints;
    publicIPv6 =
      if hosts.${service.host}.publicIPv6 != null then
        hosts.${service.host}.publicIPv6
      else
        throw "flake.fleet.hosts.${service.host}.publicIPv6 is unset, so the web-reach probe cannot try `${name}` over it";
    meshAddress = hosts.${service.host}.address;
  }) meshWebServices;

  writer = "web-reach";
in
{
  flake.lib.webReachProbe = {
    config = probeConfig;
    seriesNames = [
      "vanixiets_web_reach"
      "vanixiets_web_reach_record"
    ];
  };

  flake.modules.nixos.web-reach-probe =
    { config, pkgs, ... }:
    let
      node = config.services.prometheus.exporters.node;
      directory = config.vanixiets.nodeExporter.textfileDirectory;
      configFile = pkgs.writeText "web-reach-probe.json" (
        builtins.toJSON (probeConfig {
          inherit services;
        })
      );
    in
    {
      config = lib.mkIf (meshWebServices != { }) {
        assertions = [
          {
            assertion = lib.all (service: service.host != config.networking.hostName) (
              lib.attrValues meshWebServices
            );
            message = "web-reach-probe: ${config.networking.hostName} serves a mesh web service itself, so its connections are not a stranger's; import the probe on another host.";
          }
        ];

        vanixiets.nodeExporter.textfileWriters = [ writer ];

        systemd.services.web-reach-probe = {
          description = "What a stranger gets from each mesh-only web service";
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${lib.getExe pkgs.web-reach-probe} ${configFile} ${directory}/${writer}.prom";
            TimeoutStartSec = "5min";
            User = node.user;
            Group = node.group;
            ReadWritePaths = [ directory ];
            UMask = "0022";
            MemoryMax = "64M";
            NoNewPrivileges = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            PrivateTmp = true;
          };
        };

        systemd.timers.web-reach-probe = {
          description = "Every minute: what a stranger gets from each mesh-only web service";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "1min";
            OnUnitActiveSec = "60s";
            AccuracySec = "5s";
          };
        };
      };
    };
}
