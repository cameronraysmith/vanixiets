# Held back: on Darwin debugpy takes LLDB from nixpkgs' default LLVM, 23. LLDB
# 23 always signs its driver there through `xcrun codesign`, which the build
# sandbox lacks, so it fails to build, and with it debugpy, celery and dvc.
# LLDB 22 does not sign and is in cache.nixos.org.
# Open: when nixpkgs' LLDB 23 builds on Darwin (NixOS/nixpkgs#567008).
# Next (CAM-170): once it does, delete this file and its overlayOrder entry.
{ ... }:
{
  nixpkgsOverlaysByName.debugpy = [
    (
      final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        pythonPackagesExtensions = prev.pythonPackagesExtensions ++ [
          (_pyfinal: pyprev: {
            debugpy = pyprev.debugpy.override { inherit (final.llvmPackages_22) lldb; };
          })
        ];
      }
    )
  ];
}
