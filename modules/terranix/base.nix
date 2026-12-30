{
  flake.modules.terranix.base =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    let
      secret = import ./_secret.nix { inherit lib pkgs; };
    in
    {
      # Passphrase variable for OpenTofu state encryption
      variable.passphrase = { };

      # Required providers
      terraform.required_providers.external.source = "hashicorp/external";
      terraform.required_providers.hcloud.source = "hetznercloud/hcloud";

      data.external.hetzner-api-token = secret.source "hetzner-api-token";

      # Configure Hetzner Cloud provider with secret
      provider.hcloud.token = config.data.external.hetzner-api-token "result.secret";
    };

  flake.secretRotation.secrets."sops:hetzner-api-token" = {
    origin = "issued";
    place = "hetzner";
    procedure = "reissue-clan-secret";
    class = "cloud-admin";
    ends = "never";
    overlap = true;
  };
}
