# How many builds a builder runs at once (its slots) and how many threads
# each build is told it may use (its cores), set from the builder's entry in
# the nix-builders role, which imports this for each class.
#
# On NixOS the slots are the auto-allocated uid pool: every local build,
# dispatched or not, holds one 65536-id slot of it and waits when none is
# free, so id-count bounds the host's builds whatever max-jobs says, while
# max-jobs counts per client connection. The pool exists only with
# auto-allocate-uids, its experimental feature and the uid-range system
# feature; those are list-valued and set by the host, so they are judged
# here rather than set. On darwin there is no pool, and the slots are
# max-jobs alone.
#
# flake.lib.nixBuildBound.problems is the judge: its messages are the
# module's assertions, and checks.x86_64-linux.nix-build-bound runs it over
# fixtures.
{ lib, ... }:
let
  # nix's per-build share of the auto-allocated ids on Linux (maxIdsPerBuild).
  idsPerSlot = 65536;

  problems =
    {
      class,
      slots,
      cores,
      threads,
      threadDemandPercent,
      dispatchedJobs,
      settings,
    }:
    let
      demand = slots * cores;
      listed = name: value: builtins.elem value (settings.${name} or [ ]);
      json = builtins.toJSON;
    in
    lib.optional (!builtins.isInt threads)
      "the host's thread count is ${json threads}, so slots x cores cannot be judged; declare it in the host registry"
    ++
      lib.optional (builtins.isInt threads && 100 * demand > threadDemandPercent * threads)
        "slots x cores = ${toString slots} x ${toString cores} = ${toString demand}, above ${toString threadDemandPercent} % of the host's ${toString threads} threads; lower the slots or the cores"
    ++
      lib.optional (dispatchedJobs != null && dispatchedJobs > slots)
        "dispatchers send up to ${toString dispatchedJobs} jobs at once, more than the ${toString slots} slots, so the rest only wait for a slot"
    ++
      lib.optional ((settings.max-jobs or null) != slots)
        "nix.settings.max-jobs is ${json (settings.max-jobs or null)}, not the ${toString slots} slots"
    ++ lib.optional (
      (settings.cores or null) != cores
    ) "nix.settings.cores is ${json (settings.cores or null)}, not the bound's ${toString cores}"
    ++ lib.optionals (class == "nixos") (
      lib.optional ((settings.id-count or null) != slots * idsPerSlot)
        "nix.settings.id-count is ${
          json (settings.id-count or null)
        }, not ${toString slots} slots of ${toString idsPerSlot}"
      ++
        lib.optional
          (
            !(settings.auto-allocate-uids or false)
            || !listed "experimental-features" "auto-allocate-uids"
            || !listed "extra-system-features" "uid-range"
          )
          "the slots are the auto-allocated uid pool, which needs auto-allocate-uids = true, the auto-allocate-uids experimental feature and the uid-range system feature; it has auto-allocate-uids = ${
            json (settings.auto-allocate-uids or null)
          }, experimental-features = ${
            json (settings.experimental-features or null)
          }, extra-system-features = ${json (settings.extra-system-features or null)}"
    );

  options = {
    slots = lib.mkOption {
      type = lib.types.ints.positive;
      description = "Builds the host runs at once: the auto-allocated uid pool's slots on NixOS, max-jobs on darwin.";
    };
    cores = lib.mkOption {
      type = lib.types.ints.positive;
      description = "Threads each build is told it may use (nix.settings.cores).";
    };
    threads = lib.mkOption {
      type = lib.types.either lib.types.ints.positive (lib.types.enum [ "unknown" ]);
      description = "The host's logical CPUs, from the host registry.";
    };
    threadDemandPercent = lib.mkOption {
      type = lib.types.ints.positive;
      default = 100;
      description = "How large slots x cores may be, in percent of the threads.";
    };
    dispatchedJobs = lib.mkOption {
      type = lib.types.nullOr lib.types.ints.positive;
      default = null;
      description = "The most jobs a dispatcher sends to this host at once, or null when none does.";
    };
  };

  mkModule =
    class:
    { config, ... }:
    let
      cfg = config.services.nixBuildBound;
    in
    {
      options.services.nixBuildBound = options;
      config = {
        nix.settings = {
          max-jobs = cfg.slots;
          inherit (cfg) cores;
        }
        // lib.optionalAttrs (class == "nixos") {
          id-count = cfg.slots * idsPerSlot;
        };
        assertions =
          map
            (message: {
              assertion = false;
              message = "nix build bound: ${message}";
            })
            (problems {
              inherit class;
              inherit (cfg)
                slots
                cores
                threads
                threadDemandPercent
                dispatchedJobs
                ;
              inherit (config.nix) settings;
            });
      };
    };
in
{
  flake.lib.nixBuildBound = { inherit problems idsPerSlot; };
  flake.modules.nixos.nix-build-bound = mkModule "nixos";
  flake.modules.darwin.nix-build-bound = mkModule "darwin";
}
