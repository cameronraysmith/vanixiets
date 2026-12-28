# Garbage collection via harmonia-gc, replacing the nixpkgs/nix-darwin gc module on every host.
# The nixpkgs/nix-darwin automatic gc must stay disabled: the upstream module warns when it and harmonia-gc both run.
#
# harmonia-gc, like Nix's own auto-GC, waits for /nix/var/nix/gc.lock with no
# time limit (acquire_gc_lock in harmonia-store-gc/src/gc.rs). A run that
# waits keeps its unit or job busy, so the next scheduled run does not start
# either. Every run is therefore bounded (bound-fleet-garbage-collection D1):
# NixOS by the oneshot unit's TimeoutStartSec, darwin, where launchd has no
# run time limit, by running upstream's argv under coreutils' `timeout`.
# darwin also keeps the run's output and errors in one log (D2).
#
# Both platforms also raise the soft limit on open files, 256 under launchd
# and 1024 under systemd by default. Out of descriptors, harmonia-gc refuses
# the connections through which builds protect their paths, which fails those
# builds, and its delete_store_path sets the store directory to 0755 when it
# cannot open a directory directly below it.
#
# flake.lib.harmoniaGcObligations.failures, asserted by
# modules/checks/machines.nix on every nixos-<host> and darwin-<host> check,
# judges each host's evaluated unit or job, so a later override that drops the
# bound, the log or the file limit fails before deploy;
# checks.x86_64-linux.harmonia-gc-obligations runs the judge over fixtures.
{
  config,
  inputs,
  lib,
  ...
}:
let
  bound = "2h";
  logPath = "/var/log/harmonia-gc.log";
  # Deleting opens up to 10 directories per CPU (walkdir's max_open), 180 on
  # stibnite's 18, and each protected build holds 3 descriptors, so this
  # leaves room for over 2,600 builds.
  openFiles = 8192;

  gcSettings = {
    enable = true;
    automatic = true;
    keepRecent = lib.mkDefault "1d";
  };

  fileLimitProblems =
    key: limit:
    lib.optional (
      !(builtins.isInt limit && limit >= openFiles)
    ) "harmonia-gc's ${key} is ${builtins.toJSON limit}, not ${toString openFiles} or more";

  # One message per way `service` fails the bound, the file limit or, on
  # darwin, the log.
  # `service` is the unit's serviceConfig on NixOS, the job's on darwin;
  # `argv` is services.harmonia-dev.gc.argv, which the darwin wrapper must
  # end with exactly.
  problems =
    {
      platform,
      service,
      argv ? null,
    }:
    if platform == "nixos" then
      lib.optional ((service.TimeoutStartSec or null) != bound)
        "harmonia-gc's TimeoutStartSec is ${
          builtins.toJSON (service.TimeoutStartSec or null)
        }, not \"${bound}\""
      ++ fileLimitProblems "LimitNOFILE" (service.LimitNOFILE or null)
    else
      let
        args = service.ProgramArguments or [ ];
        wrapper = lib.take 2 args;
        wrapped =
          builtins.length wrapper == 2
          && lib.hasSuffix "/bin/timeout" (builtins.head wrapper)
          && builtins.elemAt wrapper 1 == bound;
      in
      (
        if !wrapped then
          [ "harmonia-gc's ProgramArguments do not start with timeout ${bound}" ]
        else
          lib.optional (lib.drop 2 args != argv) "harmonia-gc's timeout wraps a list other than its argv"
      )
      ++
        lib.concatMap
          (
            key:
            lib.optional ((service.${key} or null) != logPath)
              "harmonia-gc's ${key} is ${builtins.toJSON (service.${key} or null)}, not ${logPath}"
          )
          [
            "StandardOutPath"
            "StandardErrorPath"
          ]
      ++ fileLimitProblems "SoftResourceLimits.NumberOfFiles" (
        lib.attrByPath [ "SoftResourceLimits" "NumberOfFiles" ] null service
      );

  harmoniaGcObligations = {
    inherit
      bound
      logPath
      openFiles
      problems
      ;
    failures =
      name: hostConfig:
      if config.flake.lib.hosts.${name}.class == "darwin" then
        problems {
          platform = "darwin";
          service = hostConfig.launchd.daemons.harmonia-gc.serviceConfig;
          inherit (hostConfig.services.harmonia-dev.gc) argv;
        }
      else
        problems {
          platform = "nixos";
          service = hostConfig.systemd.services.harmonia-gc.serviceConfig;
        };
  };

  # The module builds harmonia with the host's pkgs, so the patch goes on that
  # package.
  patched =
    options:
    options.services.harmonia-dev.package.default.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ config.flake.lib.harmoniaPatches;
    });
in
{
  flake.lib = {
    inherit harmoniaGcObligations;

    # delete_store_path answers a failed deletion by setting the failed
    # path's parent to 0755. For a store path that parent is the store
    # directory, which then refuses build users until nix-daemon next opens
    # the store. The patch keeps that chmod inside the path being deleted;
    # checks.x86_64-linux.harmonia-gc-store-mode holds it. Drop both once the
    # locked harmonia's delete_store_path (harmonia-store-gc/src/gc.rs) limits
    # both its set_permissions calls to directories inside real_path.
    harmoniaPatches = [ ./harmonia-gc-keep-store-mode.patch ];
  };

  fleetObligations.harmoniaGcObligations.failures = harmoniaGcObligations.failures;

  flake.modules.darwin.base-harmonia-gc =
    {
      config,
      options,
      pkgs,
      ...
    }:
    {
      imports = [ inputs.harmonia.darwinModules.harmonia ];

      services.harmonia-dev.package = patched options;

      # launchd runs a missed calendar interval on the next wake, so a sleeping laptop still collects once per day.
      # Laptops keep 7 days of generations, servers 10 (D4), magnetite 3.
      services.harmonia-dev.gc = gcSettings // {
        deleteOlderThan = "7d";
        startCalendarInterval = [
          {
            Hour = 3;
            Minute = 15;
          }
        ];
      };

      launchd.daemons.harmonia-gc.serviceConfig = {
        ProgramArguments = lib.mkForce (
          [
            "${pkgs.coreutils}/bin/timeout"
            bound
          ]
          ++ config.services.harmonia-dev.gc.argv
        );
        StandardOutPath = logPath;
        StandardErrorPath = logPath;
        SoftResourceLimits.NumberOfFiles = openFiles;
      };
    };

  flake.modules.nixos.base-harmonia-gc =
    { options, ... }:
    {
      imports = [ inputs.harmonia.nixosModules.harmonia ];

      services.harmonia-dev.package = patched options;

      # Jitter keeps fleet hosts from collecting in lockstep. A host may set
      # its own schedule and retention; magnetite does.
      services.harmonia-dev.gc = gcSettings // {
        deleteOlderThan = lib.mkDefault "10d";
        dates = lib.mkDefault "*-*-* 04:00:00 America/New_York";
        randomizedDelaySec = "5min";
      };

      # The unit is Type=oneshot, so the start timeout bounds the whole run.
      # Batch CPU and idle I/O scheduling, as srvos gives nix-gc.service, so a
      # collection yields to builds and services.
      systemd.services.harmonia-gc.serviceConfig = {
        TimeoutStartSec = bound;
        LimitNOFILE = openFiles;
        CPUSchedulingPolicy = "batch";
        IOSchedulingClass = "idle";
        IOSchedulingPriority = 7;
      };
    };
}
