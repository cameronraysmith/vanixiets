# Held back: geos 3.14.1 built by clang 23 on Darwin raises the floating-point
# exception FE_INVALID where its unit test for Envelope requires that none is
# raised. clang 22 compiles it correctly, so geos takes that compiler there,
# and its tests keep running.
# Open: when nixpkgs' geos builds on Darwin (NixOS/nixpkgs#607735).
# Next (CAM-170): once it does, delete this file and its overlayOrder entry.
{ ... }:
{
  nixpkgsOverlaysByName.geos = [
    (
      final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        geos = prev.geos.override { inherit (final.llvmPackages_22) stdenv; };
      }
    )
  ];
}
