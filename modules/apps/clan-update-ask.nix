# nix run .#clan-update-ask -- <host> [clan machines update flags]
# clan has no confirmation step before activation, unlike `nh --ask`.
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.clan-update-ask = {
        type = "app";
        program = lib.getExe config.packages.clan-update-ask;
        meta.description = "Build a clan machine from origin/main, show its closure diff and update it only after a yes";
      };
    };
}
