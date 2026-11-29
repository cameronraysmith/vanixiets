# nix run .#vanixiets-activate -- auto [nh flags]
# nix run .#vanixiets-activate -- darwin|os|home <hostname|username> [nh flags]
# Runs from the repository root; activates through the .#darwin, .#os or .#home app.
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.vanixiets-activate = {
        type = "app";
        program = lib.getExe config.packages.vanixiets-activate;
        meta.description = "Activate this machine or a named host through the .#darwin, .#os or .#home app";
      };
    };
}
