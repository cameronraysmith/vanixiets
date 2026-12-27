# advance-deploy-effect: the advance-deploy effect's program, an App token
# narrowed to contents write and then pkgs/by-name/advance-deploy. Declaring
# it needs the ruleset on deploy-proposed in place. It holds the App's two
# secrets and no signing key.
{ config, lib, ... }:
let
  identity = config.flake.lib.flakeUpdaterIdentity;
  inherit (config.flake.lib.fleetConvergence)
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
                ${builtins.readFile ./github-app-token.sh}
                ${builtins.readFile ./advance-deploy.sh}
              '';
            }
          );
        };
      };
    };
}
