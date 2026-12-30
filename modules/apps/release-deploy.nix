# nix run .#release-deploy -- [--key HANDLE] [COMMIT]
# Usage: pkgs/by-name/release-deploy/release_deploy.py. The repository and the
# signers are the ones the converging hosts follow and accept, and the servers
# it names are those hosts. The commits of the Apps that merge updates are
# listed last: the flake updater's, which is this repository's own App or, for
# the inputs that sciexp/orbifold raises, sciexp's; and those of Renovate, which
# was the App vanixiets-renovate before it became sciexp-renovate. The number in
# an address is what `gh api 'users/<App>[bot]' --jq .id` prints.
#
# In a folder of a larger repository it hands over to the release command of that
# repository, which vanixiets alone does not have. That command compares the
# public main with what its own main gives. Then it runs this app at git's top.
{ config, lib, ... }:
let
  inherit (config.flake.lib.fleetConvergence)
    source
    signers
    allowedSignersText
    enrolled
    observeOnly
    ;
  servers = lib.subtractLists observeOnly enrolled;
  updatesBy = [
    config.flake.lib.flakeUpdaterIdentity.email
    "250005299+sciexp-flake-updater[bot]@users.noreply.github.com"
    "357675885+vanixiets-renovate[bot]@users.noreply.github.com"
    "375246339+sciexp-renovate[bot]@users.noreply.github.com"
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
            runtimeInputs = [
              config.packages.vanixiets-root
              pkgs.git
              pkgs.just
            ];
            text = ''
              if root=$(vanixiets-root 2>/dev/null) && top=$(git -C "$root" rev-parse --show-toplevel) &&
                [ "$root" != "$top" ]; then
                cd "$top"
                exec just member release vanixiets "$@"
              fi
              exec ${lib.getExe config.packages.release-deploy} \
                --remote ${lib.escapeShellArg source.address} \
                --allowed-signers ${pkgs.writeText "release-signers" (allowedSignersText signers)} \
                ${lib.concatMapStringsSep " " (email: "--updates-by ${lib.escapeShellArg email}") updatesBy} \
                ${lib.concatMapStringsSep " " (server: "--server ${lib.escapeShellArg server}") servers} "$@"
            '';
          }
        );
        meta.description = "Sign a proposed main commit with a steering key and push it as a release for the converging hosts";
      };
    };
}
