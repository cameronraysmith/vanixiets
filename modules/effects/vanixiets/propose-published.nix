# propose-published: pkgs/by-name/propose-published with the commit identity
# advance-deploy's own effect uses and the host key of GitHub that srvos gives
# every host. It needs PUBLISH_TOKEN or PUBLISH_KEY_FILE, from whoever
# published the commit, and no secret of its own.
{
  config,
  inputs,
  lib,
  ...
}:
let
  wellKnown = import "${inputs.srvos}/shared/common/well-known-hosts.nix";
  github = wellKnown.programs.ssh.knownHosts."github.com".publicKey;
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
    let
      proposePublished = config.packages.propose-published.override {
        knownHosts = "github.com ${github}\n";
      };
    in
    {
      apps = lib.optionalAttrs (system == "x86_64-linux") {
        propose-published = {
          type = "app";
          program = lib.getExe (
            pkgs.writeShellApplication {
              name = "propose-published-as-updater";
              text = ''
                export GIT_AUTHOR_NAME=${lib.escapeShellArg identity.name}
                export GIT_AUTHOR_EMAIL=${lib.escapeShellArg identity.email}
                export GIT_COMMITTER_NAME=${lib.escapeShellArg identity.name}
                export GIT_COMMITTER_EMAIL=${lib.escapeShellArg identity.email}
                exec ${lib.getExe proposePublished} "$@"
              '';
            }
          );
          meta.description = "Propose for release a commit that another program published as main";
        };
      };
    };
}
