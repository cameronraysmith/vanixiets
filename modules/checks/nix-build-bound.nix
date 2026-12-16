# checks.x86_64-linux.nix-build-bound: the judge of the build bound,
# flake.lib.nixBuildBound.problems (modules/system/nix-build-bound.nix),
# accepts a bound whose slots x cores is within its percent of the threads,
# the boundary included, and finds exactly one problem, saying what it is, in
# each mutant: a product above the percent, an unknown thread count, more
# dispatched jobs than slots, max-jobs, cores or id-count not the bound's, and
# a NixOS host without each of the uid pool's three prerequisites. A darwin
# bound needs neither id-count nor the pool.
#
# Each builder's real bound is judged by its module's assertions in its
# machine check; the fixtures here are literals, so the check runs on
# x86_64-linux only.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      inherit (self.lib.nixBuildBound) problems idsPerSlot;

      nixos = {
        class = "nixos";
        slots = 4;
        cores = 6;
        threads = 16;
        threadDemandPercent = 150;
        dispatchedJobs = 4;
        settings = {
          max-jobs = 4;
          cores = 6;
          id-count = 4 * idsPerSlot;
          auto-allocate-uids = true;
          experimental-features = [
            "nix-command"
            "auto-allocate-uids"
          ];
          extra-system-features = [ "uid-range" ];
        };
      };
      withSettings = settings: nixos // { settings = nixos.settings // settings; };

      darwin = {
        class = "darwin";
        slots = 2;
        cores = 4;
        threads = 8;
        threadDemandPercent = 100;
        dispatchedJobs = null;
        settings = {
          max-jobs = 2;
          cores = 4;
        };
      };

      cases = {
        accepted = nixos // {
          problems = 0;
        };
        atTheBoundary = darwin // {
          problems = 0;
        };
        overThreads = withSettings { cores = 7; } // {
          cores = 7;
          problems = 1;
          says = "above 150 % of the host's 16 threads";
        };
        unknownThreads = darwin // {
          threads = "unknown";
          problems = 1;
          says = "cannot be judged";
        };
        dispatchedOverSlots = nixos // {
          dispatchedJobs = 5;
          problems = 1;
          says = "more than the 4 slots";
        };
        maxJobsOverridden = withSettings { max-jobs = 8; } // {
          problems = 1;
          says = "max-jobs is 8";
        };
        coresOverridden = darwin // {
          settings = darwin.settings // {
            cores = 0;
          };
          problems = 1;
          says = "cores is 0";
        };
        idCountWrong = withSettings { id-count = 128 * idsPerSlot; } // {
          problems = 1;
          says = "id-count is 8388608";
        };
        noAutoAllocate = withSettings { auto-allocate-uids = false; } // {
          problems = 1;
          says = "auto-allocated uid pool";
        };
        noExperimentalFeature = withSettings { experimental-features = [ "nix-command" ]; } // {
          problems = 1;
          says = "auto-allocated uid pool";
        };
        noUidRange = withSettings { extra-system-features = [ ]; } // {
          problems = 1;
          says = "auto-allocated uid pool";
        };
      };

      judge =
        case:
        problems (
          removeAttrs case [
            "problems"
            "says"
          ]
        );
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        nix-build-bound = {
          class = "medium";
          measured = false;
        };
      };
      checks.nix-build-bound = self.lib.mkJudgeCheck pkgs {
        name = "nix-build-bound";
        inherit judge cases;
        assertions = lib.mapAttrsToList (name: case: {
          assertion = lib.any (lib.hasInfix case.says) (judge case);
          message = "${name}: no message says \"${case.says}\": ${builtins.toJSON (judge case)}";
        }) (lib.filterAttrs (_: case: case ? says) cases);
      };
    };
}
