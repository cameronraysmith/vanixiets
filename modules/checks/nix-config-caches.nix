# checks.x86_64-linux.nix-config-caches: flake.nix's nixConfig lists the same
# substituters and public keys as lib/caches.nix, which the machines use.
# nixConfig is read before evaluation, so it stays literal and this check
# compares the two copies. They are compared as sets: Nix orders substituters
# by their priority, not by list position, and key order has no effect.
# Each entry found on one side only is named; an absent or empty list also
# fails, so the comparison cannot pass on nothing. The values are literals,
# so the check is on one system.
{ self, lib, ... }:
let
  caches = import ../../lib/caches.nix;
  nixConfig = (import ../../flake.nix).nixConfig or { };
  compare =
    what: flakeName: flakeList: cachesList:
    lib.filterAttrs (_: v: v != [ ]) {
      "${what} only in flake.nix nixConfig" = lib.subtractLists cachesList flakeList;
      "${what} only in lib/caches.nix" = lib.subtractLists flakeList cachesList;
      "${what} list empty or absent" =
        lib.optional (flakeList == [ ]) "flake.nix nixConfig.${flakeName}"
        ++ lib.optional (cachesList == [ ]) "lib/caches.nix";
    };
  differences =
    compare "substituters" "extra-substituters" (nixConfig.extra-substituters or [ ]
    ) caches.substituters
    // compare "public keys" "extra-trusted-public-keys" (nixConfig.extra-trusted-public-keys or [ ]
    ) caches.publicKeys;
in
{
  perSystem =
    { pkgs, system, ... }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.nix-config-caches = {
        class = "medium";
        measured = false;
      };
      checks.nix-config-caches = self.lib.mkStructuralCheck pkgs {
        name = "nix-config-caches";
        actual = differences;
        expected = { };
      };
    };
}
