# Held back: Zig 0.15.2 bootstraps from C it generates, which passes `unsigned
# long *` for `unsigned long long *`. On Darwin both are 64 bits wide, but
# clang 23 made the mismatch an error where clang 22 only warned, so the build
# fails. The flag makes it a warning again. Only bun2nix's cache-entry program
# takes this Zig here (pkgs/by-name/vanixiets-docs-deps).
# Open: when nixpkgs' zig_0_15 builds on Darwin, or bun2nix takes a later Zig.
# Next (CAM-170): once either is so, delete this file and its overlayOrder entry.
{ ... }:
{
  nixpkgsOverlaysByName.zig_0_15 = [
    (
      _final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        zig_0_15 = prev.zig_0_15.overrideAttrs (old: {
          env = (old.env or { }) // {
            NIX_CFLAGS_COMPILE = toString [
              (old.env.NIX_CFLAGS_COMPILE or "")
              "-Wno-error=incompatible-pointer-types"
            ];
          };
        });
      }
    )
  ];
}
