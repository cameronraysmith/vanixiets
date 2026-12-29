# nix run .#renovate-preview -- run [--token-file FILE]
# nix run .#renovate-preview -- summary <renovate JSON log>
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.renovate-preview = {
        type = "app";
        program = lib.getExe config.packages.renovate-preview;
        meta.description = "Preview Renovate's decisions on the working tree, without a login";
      };
    };
}
