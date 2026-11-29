# nix run .#vanixiets-secrets -- <subcommand> [args]
# The secrets recipes run it as of origin/main, since it acts on secret files
# and on the forge.
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.vanixiets-secrets = {
        type = "app";
        program = lib.getExe config.packages.vanixiets-secrets;
        meta.description = "Show, check, validate and re-key the legacy sops secrets, set the repository's GitHub secrets, and provision bridge keys from Bitwarden";
      };
    };
}
