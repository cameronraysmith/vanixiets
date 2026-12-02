{ config, ... }:
{
  flake.users.runner.contentPrivate = config.flake.lib.mkUserContent "runner" {
    # The secrets the default aggregates read, each a canary value
    # (secrets/home-manager/users/runner/secrets.yaml).
    sops.secrets = {
      github-token = { };
      ssh-signing-key = {
        mode = "0400";
      };
      bitwarden-email = { };
      atuin-key = { };
    };

    # runner activates its home while it has no desktop session, so its home
    # runs no gui-domain launchd agent.
    deploysWithoutScreenSession = true;
  };
}
