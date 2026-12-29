# nix-daemon-probe: every 60 s as node_exporter's user, the NixOS
# counterpart of the darwin probe's nix-daemon.prom. It reads the daemon's
# MainPID with `systemctl show`, lists processes with ps and writes
# nix_daemon_busy_worker_age_seconds (flake.lib.nixDaemonWorkers) into the
# host's one textfile directory by write-then-rename. The assertions keep
# the keep-list, the collector and the writer in step with the probe, and
# every collecting NixOS row on a host that runs it. otel-collector-darwin
# runs it with systemctl and ps stubbed.
{ config, lib, ... }:
let
  schema = config.flake.lib.otelCollectorSchema;
  hosts = config.flake.lib.observabilityHosts;
  workers = config.flake.lib.nixDaemonWorkers;
  inherit (config.flake.lib.nodeExporterTextfile) flag;

  writer = "nix-daemon";

  # `out` is the file to write; `systemctl` and `ps` are paths, which the
  # check replaces with stubs.
  probe =
    pkgs:
    {
      out,
      systemctl,
      ps ? "${pkgs.procps}/bin/ps",
    }:
    pkgs.writeShellApplication {
      name = "nix-daemon-probe";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.gawk
      ];
      text = ''
        out=${lib.escapeShellArg out}
        daemon=$(${systemctl} show --property=MainPID --value nix-daemon.service || true)
        if ! ${ps} ${workers.psArgs} | awk -v daemon="$daemon" ${lib.escapeShellArg workers.awk} > "$out.tmp"; then
          : > "$out.tmp"
        fi
        mv -f -- "$out.tmp" "$out"
      '';
    };

  module =
    { config, pkgs, ... }:
    let
      node = config.services.prometheus.exporters.node;
      directory = config.vanixiets.nodeExporter.textfileDirectory;
      active = config.nix.enable && node.enable;
      row = hosts.${config.networking.hostName} or null;
      program = probe pkgs {
        out = "${directory}/${writer}.prom";
        systemctl = "${config.systemd.package}/bin/systemctl";
      };
    in
    {
      assertions = [
        {
          assertion = row == null || !row.collect || row.platform != "nixos" || active;
          message = "nix-daemon-probe: ${config.networking.hostName} collects on NixOS in flake.lib.observabilityHosts, so NixDaemonWorkerStuck expects its ${workers.seriesName}, but it ${
            if node.enable then "runs no nix-daemon" else "runs no node_exporter"
          }.";
        }
      ]
      ++ lib.optional active {
        assertion =
          lib.elem workers.seriesName schema.nodeExporterKeep
          && lib.elem writer config.vanixiets.nodeExporter.textfileWriters
          && lib.elem "${flag}=${directory}" node.extraFlags;
        message = "nix-daemon-probe: node_exporter must run its textfile collector on ${directory} with ${writer} among vanixiets.nodeExporter.textfileWriters, and nodeExporterKeep must keep ${workers.seriesName}, or NixDaemonWorkerStuck never sees a worker.";
      };

      vanixiets.nodeExporter.textfileWriters = lib.mkIf active [ writer ];

      # node_exporter's own user writes into the directory node_exporter
      # reads, as ./zpool-probe.nix's does.
      systemd.services.nix-daemon-probe = lib.mkIf active {
        restartIfChanged = false;
        description = "The age of the oldest busy nix-daemon worker for node_exporter's textfile collector";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe program;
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

      systemd.timers.nix-daemon-probe = lib.mkIf active {
        description = "Every minute: the age of the oldest busy nix-daemon worker";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "1min";
          OnUnitActiveSec = "60s";
          AccuracySec = "5s";
        };
      };
    };
in
{
  flake.lib.nixDaemonProbe = {
    inherit writer probe;
  };

  flake.modules.nixos.nix-daemon-probe = module;
}
