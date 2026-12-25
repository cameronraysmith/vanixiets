# advance-deploy-effect: the advance-deploy effect's program, an App token
# narrowed to contents write and then pkgs/by-name/advance-deploy. No effect
# in ./effects.nix runs it. Declaring it needs the rulesets on deploy,
# deploy-wave-* and deploy-proposed in place, a main trigger with the
# argument `propose`, a schedule trigger with `move`, whose runs may overlap
# (./registry.nix). It holds the App's two secrets and no signing key.
{ config, lib, ... }:
let
  identity = config.flake.lib.flakeUpdaterIdentity;
  inherit (config.flake.lib.fleetConvergence)
    signers
    allowedSignersText
    waves
    branchOf
    source
    sourceSlug
    ;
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
      allowedSigners = pkgs.writeText "deploy-allowed-signers" (allowedSignersText signers);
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
                remote=${lib.escapeShellArg source.address}
                slug=${lib.escapeShellArg sourceSlug}
                allowed_signers=${allowedSigners}
                wave_branches=(${lib.escapeShellArgs (lib.drop 1 (lib.imap1 (k: _: branchOf k) waves))})
                ${builtins.readFile ./github-app-token.sh}
                ${builtins.readFile ./advance-deploy.sh}
              '';
            }
          );
        };
      };
    };
}
