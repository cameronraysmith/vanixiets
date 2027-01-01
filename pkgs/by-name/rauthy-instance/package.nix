# rauthy-instance: what flake.modules.nixos.rauthy runs around one Rauthy
# server, each a subcommand taking the instance's JSON description. Its
# docstring lists them. vmTests.x86_64-linux.rauthy runs every one.
#
# Linux only, as pkgs/by-name/rauthy is.
{
  lib,
  stdenv,
  writers,
}:
if !stdenv.hostPlatform.isLinux then
  null
else
  (writers.writePython3Bin "rauthy-instance" {
    flakeIgnore = [
      "E501"
      "W503"
    ];
  } (builtins.readFile ./rauthy_instance.py)).overrideAttrs
    {
      meta = {
        description = "Start one Rauthy server for the first time, print its links, restore its backups";
        license = lib.licenses.asl20;
        mainProgram = "rauthy-instance";
      };
    }
