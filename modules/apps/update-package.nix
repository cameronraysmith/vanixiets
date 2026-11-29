# nix run .#update-package -- <package> [version]
# Run from the repository root: realize-pin for a pinned package, its updateScript otherwise.
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.update-package = {
        type = "app";
        program = lib.getExe config.packages.update-package;
        meta.description = "Realize a pinned package's version with realize-pin, or run an unpinned package's updateScript";
      };
    };
}
