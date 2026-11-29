# nix run .#home-package-names -- [system]
# Run from the repository root; prints flake.lib.homePackageNames as key-sorted JSON.
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.home-package-names = {
        type = "app";
        program = lib.getExe config.packages.home-package-names;
        meta.description = "Print the sorted home.packages names of every home configuration for one system";
      };
    };
}
