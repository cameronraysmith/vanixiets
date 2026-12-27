# The last push to main of a repository the merge queue serves that the queue
# did not make, for MainMovedOutsideQueue (./fleet-alert/rules.nix). GitHub
# reports each push to nixbot, whose journal names the commit, and gitea-mq's
# journal names each commit it landed. nixbot's builds would not do: a second
# pull request with the content of a closed one takes over that one's build,
# which then reads as a build of a push to main. QueueJournalUnread reports
# lines of either journal the probe cannot read, and HostProbeStale a probe
# that writes nothing. The same journal of nixbot names each pushed tag, which
# the probe writes for TagPushed.
{ config, lib, ... }:
let
  schema = config.flake.lib.otelCollectorSchema;
  seriesName = "vanixiets_queue_outside_push_timestamp_seconds";
  unreadSeriesName = "vanixiets_queue_bypass_unread_lines";
  tagSeriesName = "vanixiets_tag_push_timestamp_seconds";
  writer = "queue-bypass";
  # nixbot runs a tagged commit's effects, and in this repository nobody
  # pushes tags in the ordinary course.
  tagReported = [ "sciexp/orbifold" ];
  # GitHub's repository id, which nixbot's journal gives, to owner/name.
  repositories = {
    "807284872" = "cameronraysmith/vanixiets";
    "1509024564" = "sciexp/orbifold";
  };
in
{
  flake.lib.queueBypassProbe = {
    inherit
      seriesName
      unreadSeriesName
      tagSeriesName
      repositories
      ;
  };

  flake.modules.nixos.queue-bypass-probe =
    { config, pkgs, ... }:
    let
      node = config.services.prometheus.exporters.node;
      directory = config.vanixiets.nodeExporter.textfileDirectory;
      repositoriesFile = pkgs.writeText "queue-bypass-repositories.json" (builtins.toJSON repositories);
    in
    {
      assertions = [
        {
          assertion = lib.all (name: lib.elem name schema.nodeExporterKeep) [
            seriesName
            unreadSeriesName
            tagSeriesName
          ];
          message = "queue-bypass-probe: nodeExporterKeep must keep ${seriesName}, ${unreadSeriesName} and ${tagSeriesName}, or their alerts never see them.";
        }
        {
          assertion =
            lib.sort lib.lessThan (lib.attrValues repositories)
            == lib.sort lib.lessThan config.services.gitea-mq.github.repos;
          message = "queue-bypass-probe: its repositories must be those of services.gitea-mq.github.repos, or a push past the queue goes unseen in one.";
        }
      ];

      vanixiets.nodeExporter.textfileWriters = [ writer ];

      systemd.services.queue-bypass-probe = {
        description = "The last push to main past the merge queue, for node_exporter's textfile collector";
        path = [ config.systemd.package ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${lib.getExe pkgs.queue-bypass-probe} ${repositoriesFile} \${STATE_DIRECTORY}/state.json ${directory}/${writer}.prom ${lib.escapeShellArgs tagReported}";
          StateDirectory = "queue-bypass-probe";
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

      systemd.timers.queue-bypass-probe = {
        description = "Every minute: the last push to main past the merge queue";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "1min";
          OnUnitActiveSec = "60s";
          AccuracySec = "5s";
        };
      };
    };
}
