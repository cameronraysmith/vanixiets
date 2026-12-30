{ self, ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      config,
      ...
    }:
    let
      secret = import ./_secret.nix { inherit lib pkgs; };
      inherit (config.terranix.terranixConfigurations.terraform) result;

      # OpenTofu with required providers
      package = pkgs.opentofu.withPlugins (p: [
        p.hashicorp_external
        p.hashicorp_local
        p.hashicorp_null
        p.hashicorp_tls
        p.hetznercloud_hcloud
        p.hashicorp_google
        p.cloudflare_cloudflare
      ]);
    in
    {
      terranix = {
        terranixConfigurations.terraform = {
          # terraform-from-main has already gone to the folder it made.
          workdir = ".";
          modules = [
            self.modules.terranix.base
            self.modules.terranix.hetzner
            self.modules.terranix.gcp
            self.modules.terranix.cloudflare
          ];
          terraformWrapper.package = package;
          terraformWrapper.extraRuntimeInputs = [ config.packages.clan-cli ];
          terraformWrapper.prefixText = ''
            TF_VAR_passphrase=$(${secret.read "tf-passphrase"})
            export TF_VAR_passphrase

            # A saved plan holds the credentials, so it is encrypted like the state
            TF_ENCRYPTION=$(cat <<'EOF'
            key_provider "pbkdf2" "state_encryption_password" {
              passphrase = var.passphrase
            }
            method "aes_gcm" "encryption_method" {
              keys = key_provider.pbkdf2.state_encryption_password
            }
            state {
              enforced = true
              method = method.aes_gcm.encryption_method
            }
            plan {
              enforced = true
              method = method.aes_gcm.encryption_method
            }
            EOF
            )

            # shellcheck disable=SC2090
            export TF_ENCRYPTION
          '';
        };
      };

      # terranix's own programs read the configuration and the state from the
      # working copy. This one takes both from main.
      packages.terraform = lib.mkForce (
        (config.packages.terraform-from-main.override {
          tofu = result.terraformWrapper;
          configuration = result.terraformConfiguration;
        }).overrideAttrs
          (old: {
            # The test belongs to terraform-from-main itself.
            passthru = removeAttrs old.passthru [ "tests" ] // {
              config = result.terraformConfiguration;
              terraform = result.terraformWrapper;
              tofuBundle = package;
            };
          })
      );

      devShells.terraform = lib.mkForce (
        pkgs.mkShellNoCC {
          packages = [ package ];
          meta.description = "OpenTofu with the providers of the configuration";
        }
      );
    };

  # Replacing the passphrase re-encrypts the OpenTofu state.
  flake.secretRotation.secrets."sops:tf-passphrase" = {
    origin = "imported";
    place = "terraform";
    procedure = "event-only";
    class = "data-key";
  };
}
