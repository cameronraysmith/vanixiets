# ssh-sk, ssh-keygen-sk: nixpkgs OpenSSH under names that leave `ssh` alone.
# A Mac's `ssh` is Apple's /usr/bin/ssh, built without a FIDO provider, so it
# cannot use an sk key. It stays the default for the reason in
# modules/home/security/tools.nix: a Nix-built client cannot reach ZeroTier.
{
  lib,
  openssh,
  symlinkJoin,
  writeShellScriptBin,
}:
symlinkJoin {
  name = "ssh-sk";
  paths = [
    (writeShellScriptBin "ssh-sk" ''exec ${lib.getExe' openssh "ssh"} "$@"'')
    (writeShellScriptBin "ssh-keygen-sk" ''exec ${lib.getExe' openssh "ssh-keygen"} "$@"'')
  ];
  meta = {
    description = "nixpkgs OpenSSH's ssh and ssh-keygen, with FIDO security key support, as ssh-sk and ssh-keygen-sk";
    longDescription = ''
      These reach hosts only by their tincr names (*.vanixiets.internal),
      never by ZeroTier names. The steering key is resident on the security
      key and its file handle is kept nowhere: a release from a Mac downloads
      the handle into a throwaway directory, uses it and deletes it.
      `ssh-keygen -K` names the handle for application ssh:vanixiets-steering
      id_ed25519_sk_rk_vanixiets-steering, whichever security key holds it,
      so attach only one security key while running it: a second downloads
      to the same file name.

          d=$(mktemp -d)
          (cd "$d" && ssh-keygen-sk -K)
          ssh-sk -i "$d"/id_ed25519_sk_rk_vanixiets-steering -o IdentitiesOnly=yes \
            fleet-deployer@cinnabar.vanixiets.internal release <machine>
          rm -r "$d"

      The deployer's line for the key forces `fleet-deploy-request --steering`,
      which only releases, and carries verify-required, so each use asks for
      the security key's PIN and touch.
    '';
    license = lib.licenses.mit;
    mainProgram = "ssh-sk";
  };
}
