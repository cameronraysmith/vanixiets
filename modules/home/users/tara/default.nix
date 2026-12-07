{ config, ... }:
{
  # Minimal secrets: the login key, which radicle.nix places.
  flake.users.tara.contentPrivate = config.flake.lib.mkUserContent "tara" {
    sops.secrets.ssh-signing-key = {
      mode = "0400";
    };
  };

  flake.secretRotation.secrets =
    let
      file = "legacy:secrets/home-manager/users/tara/secrets.yaml";
    in
    {
      "${file}#ssh-signing-key" = {
        origin = "imported";
        place = "keystore";
        procedure = "reissue-legacy";
        class = "signing-key";
      };
      "${file}#ssh-public-key" = {
        origin = "imported";
        place = "keystore";
        class = "identifier";
      };
    };
}
