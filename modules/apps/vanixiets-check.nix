# nix run .#vanixiets-check -- <fast|ifd|uncached|uncached-machine|identity|flake> [arguments]
# The justfile's check recipes run it from the working copy, whose checks they judge.
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.vanixiets-check = {
        type = "app";
        program = lib.getExe config.packages.vanixiets-check;
        meta.description = "Build, evaluate and preview the flake's checks and configurations";
      };
    };
}
