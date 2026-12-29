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
          workdir = "terraform";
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

      # Override terranix-generated outputs to add metadata
      # terranix doesn't provide options for this, so we override after creation
      packages.terraform = lib.mkForce (
        config.terranix.terranixConfigurations.terraform.result.app.overrideAttrs (old: {
          meta = (old.meta or { }) // {
            description = "OpenTofu with Hetzner Cloud, GCP, and Cloudflare providers and encrypted state";
          };
          passthru = (old.passthru or { }) // {
            tofuBundle = package;
          };
        })
      );

      devShells.terraform = lib.mkForce (
        config.terranix.terranixConfigurations.terraform.result.devShell.overrideAttrs (old: {
          passthru = (old.passthru or { }) // {
            meta = (old.passthru.meta or { }) // {
              description = "Terraform/OpenTofu development environment with apply/plan/destroy scripts";
            };
          };
        })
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
