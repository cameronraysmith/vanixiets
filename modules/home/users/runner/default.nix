{ config, ... }:
{
  flake.users.runner.contentPrivate = config.flake.lib.mkUserContent "runner" {
    # The secrets the default aggregates read, each a canary value
    # (secrets/home-manager/users/runner/secrets.yaml).
    sops.secrets = {
      github-token = { };
      bitwarden-email = { };
      atuin-key = { };
    };

    # runner activates its home while it has no desktop session, so its home
    # runs no gui-domain launchd agent.
    deploysWithoutScreenSession = true;
  };

  flake.secretRotation.secrets =
    let
      file = "legacy:secrets/home-manager/users/runner/secrets.yaml";
      fixture = {
        origin = "generated";
        class = "fixture";
      };
    in
    {
      "${file}#github-token" = fixture;
      # No configuration declares it; the canary stays in the file until it
      # is unset there.
      "${file}#ssh-signing-key" = fixture // {
        retired = true;
      };
      "${file}#bitwarden-email" = fixture;
      "${file}#atuin-key" = fixture;
    };
}
