{
  lib,
  inputs,
  stdenv,
  writeShellApplication,
  coreutils,
  git,
  jq,
  nix,
  dix,
  openssh,
}:
writeShellApplication {
  name = "clan-update-ask";
  runtimeInputs = [
    inputs.clan-core.packages.${stdenv.hostPlatform.system}.default
    coreutils
    git
    jq
    nix
    dix
    openssh
  ];
  text = builtins.readFile ./clan-update-ask.sh;
  meta = {
    description = "Build a clan machine from origin/main, show its closure diff and update it only after a yes";
    license = lib.licenses.mit;
    mainProgram = "clan-update-ask";
  };
}
