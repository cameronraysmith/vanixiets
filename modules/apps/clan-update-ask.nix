# nix run .#clan-update-ask -- <host>
# clan has no confirmation step before activation, unlike `nh --ask`. The
# program accepts a release of the keys the converging hosts accept.
{ config, ... }:
let
  inherit (config.flake.lib.fleetConvergence) signers allowedSignersText;
in
{
  perSystem =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      apps.clan-update-ask = {
        type = "app";
        program = lib.getExe (
          config.packages.clan-update-ask.override {
            releaseSigners = pkgs.writeText "release-signers" (allowedSignersText signers);
          }
        );
        meta.description = "Build a clan machine from the signed release, show its closure diff and update it only after a yes";
      };
    };
}
