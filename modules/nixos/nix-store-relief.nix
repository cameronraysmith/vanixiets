# nix-store-relief: a collection at once when the disk of /nix fills, between
# the hourly runs of harmonia-gc (../system/harmonia-gc.nix), whose arguments
# it takes with a shorter keepRecent. How it behaves, how to hold it and why it
# takes no build lock: README.md here. A collection that failed is a result in
# the metrics, not a failure of the unit.
{ config, lib, ... }:
let
  schema = config.flake.lib.otelCollectorSchema;
  inherit (config.flake.lib.nodeExporterTextfile) flag;

  writer = "nix-store-relief";
  seriesNames = map (name: "vanixiets_nix_store_relief_${name}") [
    "last_start_timestamp_seconds"
    "last_end_timestamp_seconds"
    "result"
    "used_bytes"
    "free_bytes"
    "full_in_seconds"
    "hold_until_timestamp_seconds"
    "helped_runs_last_day"
  ];

  # The hourly collection's argument list with another --keep-recent.
  withKeepRecent =
    keepRecent: argv:
    let
      at = lib.lists.findFirstIndex (a: a == "--keep-recent") null argv;
    in
    if at == null then
      throw "nix-store-relief: harmonia-gc runs without --keep-recent, so there is nothing to shorten"
    else
      lib.imap0 (i: a: if i == at + 1 then keepRecent else a) argv;
in
{
  flake.lib.nixStoreRelief = { inherit seriesNames writer; };

  flake.modules.nixos.nix-store-relief =
    { config, pkgs, ... }:
    let
      node = config.services.prometheus.exporters.node;
      directory = config.vanixiets.nodeExporter.textfileDirectory;
      hourly = config.systemd.services.harmonia-gc.serviceConfig;
    in
    {
      assertions = [
        {
          assertion =
            lib.all (name: lib.elem name schema.nodeExporterKeep) seriesNames
            && node.enable
            && lib.elem "${flag}=${directory}" node.extraFlags;
          message = "nix-store-relief: node_exporter must run its textfile collector on ${directory}, and nodeExporterKeep must keep ${lib.concatStringsSep ", " seriesNames}, or nobody hears of a store that stays full.";
        }
      ];

      vanixiets.nodeExporter.textfileWriters = [ writer ];
      environment.systemPackages = [ pkgs.nix-store-relief ];
      # Kept apart from the unit, whose own runtime directory would be removed,
      # with the hold in it, at the end of each run.
      systemd.tmpfiles.rules = [ "d /run/nix-store-relief 0755 root root -" ];

      systemd.services.nix-store-relief = {
        description = "Collect the Nix store at once when its disk fills";
        # A deploy does not cut a running collection short.
        restartIfChanged = false;
        path = [
          config.boot.zfs.package
          config.nix.package
        ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.escapeShellArgs (
            [
              (lib.getExe pkgs.nix-store-relief)
              "check"
              "--above"
              "85"
              "--below"
              "80"
              "--state"
              "/var/lib/nix-store-relief/state.json"
              "--metrics"
              "${directory}/${writer}.prom"
              "--"
            ]
            ++ withKeepRecent "6h" config.services.harmonia-dev.gc.argv
          );
          StateDirectory = "nix-store-relief";
          UMask = "0022";
          # The collection's own limit, 30 minutes, ends first.
          TimeoutStartSec = "40min";
          inherit (hourly)
            LimitNOFILE
            CPUSchedulingPolicy
            IOSchedulingClass
            IOSchedulingPriority
            ;
        };
      };

      systemd.timers.nix-store-relief = {
        description = "Every minute: does the Nix store's disk fill?";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "2min";
          OnUnitInactiveSec = "60s";
          AccuracySec = "5s";
        };
      };
    };
}
