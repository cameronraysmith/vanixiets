# nix run .#release-deploy -- [--key HANDLE] [COMMIT]
# Usage: pkgs/by-name/release-deploy/release_deploy.py. The repository and the
# signers are the ones the converging hosts follow and accept, and the servers
# it names are those hosts, which all follow `deploy`, so --all is always
# given. The commits of
# the two Apps that merge updates, flake-updater and Renovate, are listed last;
# Renovate's address is the one GitHub gives the App vanixiets-renovate.
{ config, lib, ... }:
let
  inherit (config.flake.lib.fleetConvergence)
    source
    signers
    allowedSignersText
    waves
    enrolled
    observeOnly
    ;
  servers = lib.intersectLists (lib.concatLists waves) (lib.subtractLists observeOnly enrolled);
  updatesBy = [
    config.flake.lib.flakeUpdaterIdentity.email
    "357675885+vanixiets-renovate[bot]@users.noreply.github.com"
  ];
in
{
  perSystem =
    { config, pkgs, ... }:
    {
      apps.release-deploy = {
        type = "app";
        program = lib.getExe (
          pkgs.writeShellApplication {
            name = "release-deploy";
            text = ''
              exec ${lib.getExe config.packages.release-deploy} \
                --remote ${lib.escapeShellArg source.address} \
                --all --allowed-signers ${pkgs.writeText "release-signers" (allowedSignersText signers)} \
                ${lib.concatMapStringsSep " " (email: "--updates-by ${lib.escapeShellArg email}") updatesBy} \
                ${lib.concatMapStringsSep " " (server: "--server ${lib.escapeShellArg server}") servers} "$@"
            '';
          }
        );
        meta.description = "Sign a proposed main commit with a steering key and hand it in as a release for the converging hosts";
      };
    };
}
