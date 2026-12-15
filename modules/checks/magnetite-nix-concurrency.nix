{
  config,
  lib,
  ...
}:
let
  # The oracle is the invariant the numbers were chosen to satisfy, held
  # against a CPU count from the machine's own hardware report, not a restated
  # copy of the declaration (see pyrite-nix-concurrency.nix for the same
  # shape). machines/magnetite/facter.json is generated on the host by
  # nixos-facter, independently of nix.settings: one package with 16 siblings
  # (the Hetzner CX53's 16 vCPUs). `siblings` is the logical count nix
  # schedules against. It is per package, so the total is a sum, and the
  # package count is asserted so that a facter emitting one entry per logical
  # CPU fails loudly instead of loosening the bound.
  facter = builtins.fromJSON (builtins.readFile ../../machines/magnetite/facter.json);
  packages = facter.hardware.cpu;
  threads = lib.foldl' (total: cpu: total + cpu.siblings) 0 packages;

  # nix's per-build slot of auto-allocated ids on Linux (maxIdsPerBuild).
  idsPerSlot = 65536;
in
{
  perSystem =
    { system, ... }:
    lib.mkIf (system == "x86_64-linux") {
      testSizes.checks = {
        magnetite-nix-concurrency = {
          class = "small";
          measured = false;
        };
      };
      checks.magnetite-nix-concurrency =
        let
          machine = config.flake.nixosConfigurations.magnetite;
          settings = machine.config.nix.settings;
          pkgs = machine.pkgs;
          idCount = settings.id-count or null;
          maxJobs = settings.max-jobs;
          cores = settings.cores;

          # Local builds are bounded host-wide only by the auto-allocated uid
          # pool: each holds one slot, so id-count / 65536 run at once whatever
          # max-jobs says, because max-jobs counts per client connection and
          # nixbot runs many clients. Without auto-allocate-uids there is no
          # pool, and id-count bounds nothing.
          pooled =
            (settings.auto-allocate-uids or false)
            && builtins.isInt idCount
            && idCount >= idsPerSlot
            && lib.mod idCount idsPerSlot == 0;
          slots = idCount / idsPerSlot;

          declared = builtins.isInt maxJobs && builtins.isInt cores;

          # `cores = 0` means every thread, so a literal 0 would make the
          # product trivially small.
          effectiveCores = if cores == 0 then threads else cores;

          # The bound is on the builds that can run at once: the slots, or
          # max-jobs if it were ever higher (it cannot run more than the
          # slots, but the product should not hide a max-jobs above them).
          concurrent = lib.max slots maxJobs;
          demand = concurrent * effectiveCores;

          # 1.5 x threads: builds spend part of their time in I/O and
          # single-threaded phases, so a modest oversubscription keeps the
          # CPUs busy, while anything above it is the oversubscription that
          # drove the host into reclaim. Integer arithmetic: 2 x demand
          # against 3 x threads.
          withinBound = 2 * demand <= 3 * threads;
        in
        assert lib.assertMsg (threads > 0 && builtins.length packages == 1)
          "magnetite nix concurrency: machines/magnetite/facter.json must report exactly one CPU package with a positive siblings count; any other shape means hardware.cpu no longer means what this check reads it to mean. Re-run nixos-facter and re-derive the thread count before trusting the bound";
        assert lib.assertMsg pooled
          "magnetite nix concurrency: auto-allocate-uids must be on and id-count a positive multiple of ${toString idsPerSlot}; without the uid pool nothing bounds local builds host-wide (id-count = ${builtins.toJSON idCount})";
        assert lib.assertMsg (declared && maxJobs >= 1 && cores >= 0)
          "magnetite nix concurrency: nix.settings.max-jobs and nix.settings.cores must be explicit integers, max-jobs at least 1 and cores not negative (max-jobs = ${builtins.toJSON maxJobs}, cores = ${builtins.toJSON cores})";
        assert lib.assertMsg withinBound ''
          magnetite nix concurrency: concurrent local builds x cores = ${toString concurrent} x ${toString effectiveCores} = ${toString demand},
          above 1.5 x the ${toString threads} logical CPUs machines/magnetite/facter.json reports.
          Concurrent builds are the larger of id-count / ${toString idsPerSlot} = ${toString slots} slots and max-jobs = ${toString maxJobs}.
          If the hardware changed, regenerate machines/magnetite/facter.json; otherwise lower the slots or cores.
        '';
        pkgs.runCommand "magnetite-nix-concurrency"
          {
            passthru.meta.description = "magnetite's host-wide local build slots times cores per build stay within 1.5 times the thread count its hardware report states";
          }
          ''
            mkdir -p "$out"
            cat > "$out/concurrency" <<EOF
            facter-threads=${toString threads}
            id-count=${toString idCount}
            slots=${toString slots}
            max-jobs=${toString maxJobs}
            cores=${toString cores}
            effective-cores=${toString effectiveCores}
            demand=${toString demand}
            EOF
            cat "$out/concurrency"
          '';
    };
}
