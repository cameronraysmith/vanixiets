# advance-deploy-effect: the program for the advance-deploy effect, which
# moves the signed `deploy` branch after each push to main: an App token
# (./github-app-token.sh) narrowed to contents write, then
# pkgs/by-name/advance-deploy against the repository (./advance-deploy.sh),
# its commits carrying the App's bot identity and checked against the
# allowed-signers line of flake.lib.fleetConvergence.signer before the push.
# While the signer is null the file is empty and every run refuses.
#
# checks.x86_64-linux.advance-deploy-rehearsal rehearses the program; the
# token minting is rehearsed by checks.flake-update-rehearsal. x86_64-linux
# only, the system the effects are bound to.
{ config, lib, ... }:
let
  identity = config.flake.lib.flakeUpdaterIdentity;
  inherit (config.flake.lib.fleetConvergence) signer allowedSignersLine;
in
{
  perSystem =
    {
      config,
      pkgs,
      system,
      ...
    }:
    let
      allowedSigners = pkgs.writeText "deploy-allowed-signers" (
        lib.optionalString (signer != null) (allowedSignersLine signer + "\n")
      );
    in
    {
      apps = lib.optionalAttrs (system == "x86_64-linux") {
        advance-deploy-effect = {
          type = "app";
          program = lib.getExe (
            pkgs.writeShellApplication {
              name = "advance-deploy-effect";
              runtimeInputs = [
                # Reached through config.packages: the perSystem pkgs does
                # not carry the pkgs/by-name overlay.
                config.packages.advance-deploy
                pkgs.curl
                pkgs.jq
                pkgs.gh-token
                pkgs.coreutils
              ];
              text = ''
                export GIT_AUTHOR_NAME=${lib.escapeShellArg identity.name}
                export GIT_AUTHOR_EMAIL=${lib.escapeShellArg identity.email}
                export GIT_COMMITTER_NAME=${lib.escapeShellArg identity.name}
                export GIT_COMMITTER_EMAIL=${lib.escapeShellArg identity.email}
                allowed_signers=${allowedSigners}
                ${builtins.readFile ./github-app-token.sh}
                ${builtins.readFile ./advance-deploy.sh}
              '';
            }
          );
        };
      };
    };
}
