# When nginx on magnetite last answered one of GitHub's deliveries to the merge
# queue with 200, for MergeQueueDeaf (./fleet-alert/rules.nix).
{ config, lib, ... }:
let
  inherit (config.flake.lib) webServices;
  schema = config.flake.lib.otelCollectorSchema;
  request = lib.head webServices."mq.scientistexperience.net".publicRequests;
  seriesName = "vanixiets_queue_delivery_last_timestamp_seconds";
  writer = "queue-delivery";
  # The repositories the queue serves, whose builds MergeQueueDeaf counts.
  repositories = [
    "cameronraysmith/vanixiets"
    "sciexp/orbifold"
  ];
in
{
  flake.lib.queueDeliveryProbe = {
    inherit seriesName repositories;
  };

  flake.modules.nixos.queue-delivery-probe =
    { config, pkgs, ... }:
    let
      node = config.services.prometheus.exporters.node;
      directory = config.vanixiets.nodeExporter.textfileDirectory;
    in
    {
      assertions = [
        {
          assertion = lib.elem seriesName schema.nodeExporterKeep;
          message = "queue-delivery-probe: nodeExporterKeep must keep ${seriesName}, or MergeQueueDeaf never sees a delivery.";
        }
        {
          assertion =
            lib.sort lib.lessThan repositories == lib.sort lib.lessThan config.services.gitea-mq.github.repos;
          message = "queue-delivery-probe: its repositories must be those of services.gitea-mq.github.repos, or MergeQueueDeaf misses one's builds.";
        }
      ];

      vanixiets.nodeExporter.textfileWriters = [ writer ];

      systemd.services.queue-delivery-probe = {
        description = "When GitHub's last delivery to the merge queue was accepted, for node_exporter's textfile collector";
        path = [ config.systemd.package ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${lib.getExe pkgs.queue-delivery-probe} ${lib.escapeShellArg request} ${directory}/${writer}.prom";
          # Reading seven days without a match took 39 s.
          TimeoutStartSec = "3min";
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
        };
      };

      systemd.timers.queue-delivery-probe = {
        description = "Every minute: when GitHub's last delivery to the merge queue was accepted";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "1min";
          OnUnitActiveSec = "60s";
          AccuracySec = "5s";
        };
      };
    };
}
