{
  lib,
  writeShellApplication,
  coreutils,
  git,
  nix,
  openssh,
}:
writeShellApplication {
  name = "tern-install";
  runtimeInputs = [
    coreutils
    git
    nix
    openssh
  ];
  text = builtins.readFile ./tern-install.sh;
  meta = {
    description = "Realise the pinned Tern on one host from a hand-downloaded archive and point /nix/var/nix/profiles/tern at it";
    license = lib.licenses.mit;
    mainProgram = "tern-install";
  };
}
