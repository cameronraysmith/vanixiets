# flake.lib.terranixSecret: the credentials under sops/secrets/ for OpenTofu.
# sops opens each with the caller's own identity, for which it takes the plugin
# of a YubiKey from the caller's PATH. Only the encrypted file reaches the store.
#
# Not `clan secrets get`: it looks for the flake at the top of the repository,
# and named with `path:` it copies the whole folder into the store, which every
# account can read, with the plan and the private keys that OpenTofu leaves here.
{ lib, ... }:
{
  flake.lib.terranixSecret = pkgs: rec {
    # The command that prints one. A YubiKey that wants a touch only blinks, so the
    # terminal says it, and a touch that came too late is asked for once more.
    read =
      name:
      lib.getExe (
        pkgs.writeShellApplication {
          name = "open-${name}";
          runtimeInputs = [
            pkgs.gnugrep
            pkgs.sops
          ];
          text = ''
            say() { { echo "$*" >/dev/tty; } 2>/dev/null || true; }
            decrypt() { sops decrypt ${../../sops/secrets + "/${name}/secret"}; }
            say "Opening ${name}. If your YubiKey blinks, touch it now."
            { errors=$(decrypt 2>&1 >&3); } 3>&1 && exit
            if grep -q "Failed to decrypt YubiKey" <<<"$errors"; then
              say "No touch arrived. Once more: ${name}. Touch your YubiKey when it blinks."
              decrypt
            else
              echo "$errors" >&2
              exit 1
            fi
          '';
        }
      );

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
  };
}
