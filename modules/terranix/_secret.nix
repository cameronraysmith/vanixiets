# The credentials under sops/secrets/ for OpenTofu. sops opens each with the
# caller's own identity, for which it takes the plugin of a YubiKey from the
# caller's PATH. Only the encrypted file reaches the store.
#
# Not `clan secrets get`: it looks for the flake at the top of the repository,
# and named with `path:` it copies the whole folder into the store, which every
# account can read, with the plan and the private keys that OpenTofu leaves here.
{ lib, pkgs }:
rec {
  # The command that prints one.
  read = name: "${lib.getExe pkgs.sops} decrypt ${../../sops/secrets + "/${name}/secret"}";

  # An `external` data source with one as `result.secret`.
  source = name: {
    program = [
      (lib.getExe (
        pkgs.writeShellApplication {
          name = "read-${name}";
          runtimeInputs = [ pkgs.jq ];
          text = ''
            ${read name} | jq -Rs '{secret: rtrimstr("\n")}'
          '';
        }
      ))
    ];
  };
}
