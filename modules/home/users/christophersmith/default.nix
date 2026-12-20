{ config, ... }:
{
  flake.users.christophersmith.contentPrivate = config.flake.lib.mkUserContent "christophersmith" (
    { pkgs, ... }:
    {
      home.packages = with pkgs; [
        just # Command runner
        ripgrep # Fast grep alternative
        fd # Fast find alternative
        bat # Cat with syntax highlighting
        eza # Modern ls replacement
      ];

      sops.secrets = {
        github-token = { };
        bitwarden-email = { };
        atuin-key = { };
      };
    }
  );

  flake.secretRotation.secrets =
    let
      file = "legacy:secrets/home-manager/users/christophersmith/secrets.yaml";
    in
    {
      "${file}#github-token" = {
        origin = "issued";
        place = "github-christophersmith";
        procedure = "reissue-legacy";
        class = "forge-token";
      };
      # The withdrawn login key: no configuration declares it, and its
      # ciphertext stays in the file until it is unset there.
      "${file}#ssh-signing-key" = {
        origin = "imported";
        place = "keystore";
        procedure = "reissue-legacy";
        class = "signing-key";
        retired = true;
      };
      "${file}#ssh-public-key" = {
        origin = "imported";
        place = "keystore";
        class = "identifier";
      };
      "${file}#bitwarden-email" = {
        origin = "issued";
        place = "keystore";
        class = "identifier";
      };
      "${file}#atuin-key" = {
        origin = "generated";
        place = "atuin";
        procedure = "event-only";
        class = "data-key";
      };
    };
}
