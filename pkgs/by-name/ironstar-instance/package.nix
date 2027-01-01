# ironstar-instance: what flake.modules.nixos.ironstar runs beside one ironstar,
# each a subcommand taking the instance's JSON description. Its docstring lists
# them.
#
# Linux only, as it drives systemd.
{
  lib,
  stdenv,
  writers,
}:
if !stdenv.hostPlatform.isLinux then
  null
else
  (writers.writePython3Bin "ironstar-instance" {
    flakeIgnore = [
      "E501"
      "W503"
    ];
  } (builtins.readFile ./ironstar_instance.py)).overrideAttrs
    {
      meta = {
        description = "Wait for one ironstar to answer, copy its database and tables each night, and restore a copy";
        license = lib.licenses.asl20;
        mainProgram = "ironstar-instance";
      };
    }
