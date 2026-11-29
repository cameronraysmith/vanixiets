# nix run .#renovate-preview -- run [true|false]
# nix run .#renovate-preview -- summary <renovate JSON log>
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.renovate-preview = {
        type = "app";
        program = lib.getExe config.packages.renovate-preview;
        meta.description = "Check a GitHub credential and preview Renovate's decisions on the working tree";
      };
    };
}
