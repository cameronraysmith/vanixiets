# magnetite's memory budget (CAM-111 design D11): what competes with nixbot's
# evaluations for magnetite's memory, recorded every minute beside the
# evaluation records. ZFS ARC, swap use, available memory and OOM kills are
# already stored by the otel-collector agent (node_exporter keep-list, the
# paging scraper). The collector's systemd receiver runs with its unit memory
# off, and nothing reports the RAM zram itself holds. This module adds
# those. Every 60 s magnetite-memory-budget.service writes systemd's
# MemoryCurrent and MemoryPeak for flake.lib.otelCollectorSchema's
# memoryBudgetUnits, system.slice and user.slice, zram0's mm_stat sizes, and
# user.slice's memory.events `high` count (design D14), to node_exporter's
# textfile collector (./magnetite-memory-budget/probe.py).
# The six series names are in nodeExporterKeep; the assertion below keeps
# the keep-list and the textfile collector from drifting apart from the
# probe. checks.x86_64-linux.magnetite-memory-budget runs the probe's
# formatting against recorded systemctl output.
{ config, lib, ... }:
let
  schema = config.flake.lib.otelCollectorSchema;
  inherit (config.flake.lib.nodeExporterTextfile) flag;

  seriesNames = [
    "vanixiets_unit_memory_current_bytes"
    "vanixiets_unit_memory_peak_bytes"
    "vanixiets_zram_orig_data_bytes"
    "vanixiets_zram_compr_data_bytes"
    "vanixiets_zram_mem_used_bytes"
    # user.slice's memory.events `high` count, how often the soft guard of
    # design D14 throttled it (./magnetite-user-slice-guard.nix).
    "vanixiets_unit_memory_high_events"
  ];

  probeConfig = {
    units = schema.memoryBudgetUnits;
    aliases = schema.ownerAliases;
  };

  probe =
    pkgs:
    pkgs.writers.writePython3Bin "magnetite-memory-budget" {
      flakeIgnore = [ "E501" ];
    } (builtins.readFile ./magnetite-memory-budget/probe.py);
in
{
  flake.lib.magnetiteMemoryBudget = {
    inherit seriesNames probeConfig probe;
  };

  flake.modules.nixos.magnetite-memory-budget =
    {
      config,
      pkgs,
      ...
    }:
    let
      configFile = pkgs.writeText "magnetite-memory-budget.json" (builtins.toJSON probeConfig);
      directory = config.vanixiets.nodeExporter.textfileDirectory;
      node = config.services.prometheus.exporters.node;
      nodeUser = node.user;
      probeService = config.systemd.services.magnetite-memory-budget.serviceConfig;
    in
    {
      assertions = [
        {
          assertion =
            lib.all (name: lib.elem name schema.nodeExporterKeep) seriesNames
            && node.enable
            && lib.elem "${flag}=${directory}" node.extraFlags;
          message = "magnetite-memory-budget: node_exporter must run its textfile collector on ${directory}, and nodeExporterKeep must include ${lib.concatStringsSep ", " seriesNames}; otherwise these metrics are never stored.";
        }
        # A DynamicUser's RuntimeDirectory lives under /run/private, which
        # only root may traverse, so node_exporter could not read it; the
        # first deploy (2026-11-18) showed exactly that ("open
        # /run/magnetite-memory-budget: permission denied"). The probe runs
        # as node_exporter's own user instead.
        {
          assertion = !(probeService.DynamicUser or false) && (probeService.User or null) == nodeUser;
          message = "magnetite-memory-budget: the probe must run as node_exporter's user ${nodeUser}, not as a DynamicUser; otherwise node_exporter cannot read ${directory}.";
        }
      ];

      # The host's one textfile directory (./node-exporter-textfile.nix, F75).
      vanixiets.nodeExporter.textfileWriters = [ "magnetite-memory-budget" ];

      # node_exporter's own user reads unit properties over D-Bus and zram's
      # mm_stat, both world-readable, and writes into the directory
      # node_exporter reads, which systemd-tmpfiles creates for that user.
      systemd.services.magnetite-memory-budget = {
        restartIfChanged = false;
        description = "Export the memory use of magnetite's units, slices and zram as metrics";
        path = [ config.systemd.package ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${lib.getExe (probe pkgs)} ${configFile} ${directory}/magnetite-memory-budget.prom";
          User = nodeUser;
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

      systemd.timers.magnetite-memory-budget = {
        description = "Every minute: export the memory use of magnetite's units, slices and zram";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "1min";
          OnUnitActiveSec = "60s";
          AccuracySec = "5s";
        };
      };
    };
}
