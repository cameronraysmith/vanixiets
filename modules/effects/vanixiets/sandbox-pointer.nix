# sandbox-pointer-effect: the sandbox-pointer effect's program, an App token
# narrowed to contents write and then pkgs/by-name/sandbox-pointer, which
# names no build output: it reads the manifest paths from nixbot's records
# at run time. A run refuses its own commit unless SANDBOX_POINTER_SIGNING_KEY
# holds a key whose public line is in scripts/sandbox-pointer-signers, and its
# push needs the App to bypass the ruleset pair on refs/heads/sandbox-pointer.
{ config, lib, ... }:
let
  identity = config.flake.lib.flakeUpdaterIdentity;
  inherit (config.flake.lib) sandboxPointer sandboxCaches effectRunContext;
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
      signers = pkgs.writeText "sandbox-pointer-signers" sandboxPointer.signers;
      args = [
        "--signers"
        "${signers}"
        "--audience"
        effectRunContext.audience
        "--substituters"
        (lib.concatStringsSep " " sandboxCaches.substituters)
        "--trusted-public-keys"
        (lib.concatStringsSep " " sandboxCaches.publicKeys)
      ]
      ++ lib.concatMap (s: [
        "--system"
        s
      ]) sandboxPointer.systems;
    in
    {
      apps = lib.optionalAttrs (system == "x86_64-linux") {
        sandbox-pointer-effect = {
          type = "app";
          program = lib.getExe (
            pkgs.writeShellApplication {
              name = "sandbox-pointer-effect";
              runtimeInputs = [
                # Reached through config.packages: the perSystem pkgs does
                # not carry the pkgs/by-name overlay.
                config.packages.sandbox-pointer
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
                pointer_args=(${lib.escapeShellArgs args})
                ${builtins.readFile ./github-app-token.sh}
                ${builtins.readFile ./sandbox-pointer.sh}
              '';
            }
          );
        };
      };
    };
}
