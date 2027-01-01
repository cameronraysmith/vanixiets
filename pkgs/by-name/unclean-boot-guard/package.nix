# unclean-boot-guard: records at each boot whether the previous one ended
# cleanly, writes a notice after an unclean end, and creates a hold file after
# repeated ones; the unclean-boot and unclean-boot-hold NixOS modules
# (modules/nixos/) run it. It serves systemd units, so this file yields null
# off Linux, leaving no package or package-* check there.
{
  lib,
  stdenv,
  writers,
}:
if stdenv.hostPlatform.isLinux then
  (writers.writePython3Bin "unclean-boot-guard" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./unclean_boot_guard.py)).overrideAttrs
    {
      meta = {
        description = "Record how each boot ended and hold work after repeated unclean ends";
        license = lib.licenses.asl20;
        mainProgram = "unclean-boot-guard";
        platforms = lib.platforms.linux;
      };
    }
else
  null
