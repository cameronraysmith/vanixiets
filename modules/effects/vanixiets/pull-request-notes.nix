# pull-request-notes-effect: the program behind the pull-request-notes effect
# (./effects.nix), run on every push to main: an App token
# (./github-app-token.sh), a clone of main's commits, and
# pkgs/by-name/pull-request-notes over the pushed commits
# (./pull-request-notes.sh), its notes commits carrying the App's bot
# identity. The package's integration test rehearses it; the token minting is
# rehearsed by checks.flake-update-rehearsal. x86_64-linux only, the system
# the effects are bound to.
{ config, lib, ... }:
let
  identity = config.flake.lib.flakeUpdaterIdentity;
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
        pull-request-notes-effect = {
          type = "app";
          program = lib.getExe (
            pkgs.writeShellApplication {
              name = "pull-request-notes-effect";
              runtimeInputs = [
                # Reached through config.packages: the perSystem pkgs does
                # not carry the pkgs/by-name overlay.
                config.packages.pull-request-notes
                pkgs.git
                pkgs.curl
                pkgs.jq
                pkgs.gh-token
                pkgs.coreutils
              ];
              text = ''
                export GIT_COMMITTER_NAME=${lib.escapeShellArg identity.name}
                export GIT_COMMITTER_EMAIL=${lib.escapeShellArg identity.email}
                ${builtins.readFile ./github-app-token.sh}
                ${builtins.readFile ./pull-request-notes.sh}
              '';
            }
          );
        };
      };
    };
}
