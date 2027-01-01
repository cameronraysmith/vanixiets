# nix-store-relief: collects the Nix store at once when its disk fills;
# modules/nixos/nix-store-relief.nix runs it every minute. It reads a ZFS
# dataset, so this file yields null off Linux, leaving no package or
# package-* check there.
{
  lib,
  stdenv,
  writers,
}:
if stdenv.hostPlatform.isLinux then
  (writers.writePython3Bin "nix-store-relief" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./nix_store_relief.py)).overrideAttrs
    {
      meta = {
        description = "Collect the Nix store at once when its disk fills, and record whether it helped";
        license = lib.licenses.asl20;
        mainProgram = "nix-store-relief";
        platforms = lib.platforms.linux;
      };
    }
else
  null
