# advance-deploy-effect: the advance-deploy effect's program, an App token
# narrowed to contents write and then pkgs/by-name/advance-deploy.
# No effect in ./effects.nix runs it yet. Declaring it needs, in one change,
# flake.lib.fleetConvergence.signer set and the DEPLOY_SIGNING_KEY entry in
# ./secrets.nix (checks.nixbot-wiring fails a declared secret no effect
# uses), with the rulesets on deploy and deploy-wave-* already in place.
# While the signer is null every run refuses.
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
