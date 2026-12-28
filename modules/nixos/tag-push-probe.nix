# The tags pushed to a repository whose tags are reported, for TagPushed
# (./fleet-alert/rules.nix). GitHub reports each push to nixbot, whose journal
# names the tag and its commit. TagJournalUnread reports lines the probe cannot
# read, and HostProbeStale a probe that writes nothing.
{ config, lib, ... }:
let
  schema = config.flake.lib.otelCollectorSchema;
  seriesName = "vanixiets_tag_push_timestamp_seconds";
  unreadSeriesName = "vanixiets_tag_push_unread_lines";
  writer = "tag-push";
  # GitHub's repository id, which nixbot's journal gives, to owner/name.
  # nixbot runs a tagged commit's effects, and in these repositories nobody
  # pushes tags in the ordinary course.
  repositories."1509024564" = "sciexp/orbifold";
in
{
  flake.lib.tagPushProbe = {
    inherit seriesName unreadSeriesName;
  };

  flake.modules.nixos.tag-push-probe =
    { config, pkgs, ... }:
    let
      node = config.services.prometheus.exporters.node;
      directory = config.vanixiets.nodeExporter.textfileDirectory;
      repositoriesFile = pkgs.writeText "tag-push-repositories.json" (builtins.toJSON repositories);
    in
    {
      assertions = [
        {
          assertion = lib.all (name: lib.elem name schema.nodeExporterKeep) [
            seriesName
            unreadSeriesName
          ];
          message = "tag-push-probe: nodeExporterKeep must keep ${seriesName} and ${unreadSeriesName}, or their alerts never see them.";
        }
      ];

      vanixiets.nodeExporter.textfileWriters = [ writer ];

      systemd.services.tag-push-probe = {
        description = "The tags pushed lately, for node_exporter's textfile collector";
        path = [ config.systemd.package ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${lib.getExe pkgs.tag-push-probe} ${repositoriesFile} \${STATE_DIRECTORY}/state.json ${directory}/${writer}.prom";
          StateDirectory = "tag-push-probe";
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

      systemd.timers.tag-push-probe = {
        description = "Every minute: the tags pushed lately";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "1min";
          OnUnitActiveSec = "60s";
          AccuracySec = "5s";
        };
      };
    };
}
