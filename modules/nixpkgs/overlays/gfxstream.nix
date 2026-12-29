# gfxstream 0.1.2 passes a pointer to an IOSurfaceRef where Apple's functions
# take the IOSurfaceRef itself. Newer clang releases, LLVM 23 among them,
# refuse that, so gfxstream and what needs it (libkrun-efi, krunkit, colima)
# fail to build on Darwin.
#
# The substitution is the one of NixOS/nixpkgs#607718. It fails the build once
# nixpkgs or gfxstream has the repair; then delete this file and its
# overlayOrder entry.
{ ... }:
{
  nixpkgsOverlaysByName.gfxstream = [
    (
      _final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        gfxstream = prev.gfxstream.overrideAttrs (old: {
          postPatch = (old.postPatch or "") + ''
            substituteInPlace host/gl/glestranslator/EGL/MacNative.m \
              --replace-fail 'IOSurfaceRef* surface = (IOSurfaceRef*)iosurface;' \
                'IOSurfaceRef surface = (IOSurfaceRef)iosurface;'
          '';
        });
      }
    )
  ];
}
