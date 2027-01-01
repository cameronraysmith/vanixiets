# nix-sandbox-reaper: removes Nix build directories whose building process is
# gone; magnetite runs it at boot and by a timer
# (modules/machines/nixos/magnetite/default.nix). It reads /proc, so this
# file yields null off Linux, leaving no package or package-* check there.
{
  lib,
  stdenv,
  writers,
}:
if stdenv.hostPlatform.isLinux then
  (writers.writePython3Bin "nix-sandbox-reaper" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./nix_sandbox_reaper.py)).overrideAttrs
    {
      meta = {
        description = "Remove Nix build directories whose building process is gone";
        license = lib.licenses.asl20;
        mainProgram = "nix-sandbox-reaper";
        platforms = lib.platforms.linux;
      };
    }
else
  null
