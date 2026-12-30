{ ... }:
{
  flake.modules.homeManager.security =
    { pkgs, lib, ... }:
    {
      home.packages =
        with pkgs;
        [
          age
          aws-vault
          bitwarden-cli
          # bitwarden-desktop <- via homebrew MAS on Darwin
          # bws # Bitwarden Secrets Manager CLI - disabled: ~1GB Rust build causes CI disk space failures
          gitleaks
          libfido2
          sops
          ssh-to-age
          yubikey-manager
        ]
        ++ lib.optionals (!stdenv.hostPlatform.isDarwin) [
          # Darwin keeps Apple's ssh: macOS Local Network privacy refuses a
          # Nix-built client's connection to an address in the local network.
          # pkgs/by-name/ssh-sk carries nixpkgs OpenSSH for security keys.
          openssh
        ];
    };
}
