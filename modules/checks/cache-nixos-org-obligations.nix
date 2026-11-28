# Judges flake.lib.cacheNixosOrgObligations (modules/lib/cache-nixos-org.nix):
# lib/caches.nix's own lists pass, with or without upstream's second
# `https://cache.nixos.org/`, and each mutant (substituters forced to a list
# without the cache; keys without its key) yields exactly one failure.
# Real hosts are judged in modules/checks/machines.nix; the fixtures here
# are literals, so the check runs on x86_64-linux only.
{ self, lib, ... }:
let
  caches = import ../../lib/caches.nix;
in
{
  perSystem =
    { pkgs, system, ... }:
    let
      o = self.lib.cacheNixosOrgObligations;
      fleet = {
        inherit (caches) substituters;
        trustedPublicKeys = caches.publicKeys;
      };
      cases = {
        accepted = fleet // {
          problems = 0;
        };
        upstreamRepeat = fleet // {
          substituters = fleet.substituters ++ [ "https://cache.nixos.org/" ];
          trustedPublicKeys = fleet.trustedPublicKeys ++ [ (lib.head caches.publicKeys) ];
          problems = 0;
        };
        substitutersForcedWithoutCache = fleet // {
          substituters = [ "https://nix-community.cachix.org" ];
          problems = 1;
        };
        keyMissing = fleet // {
          trustedPublicKeys = lib.filter (k: !lib.hasPrefix "cache.nixos.org-1:" k) caches.publicKeys;
          problems = 1;
        };
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        cache-nixos-org-obligations = {
          class = "medium";
          measured = false;
        };
      };
      checks.cache-nixos-org-obligations = self.lib.mkJudgeCheck pkgs {
        name = "cache-nixos-org-obligations";
        judge = case: o.problems { inherit (case) substituters trustedPublicKeys; };
        inherit cases;
      };
    };
}
