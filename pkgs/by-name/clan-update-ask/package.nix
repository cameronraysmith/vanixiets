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
  comin-idle-wait,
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
    comin-idle-wait
  ];
  text = builtins.readFile ./clan-update-ask.sh;
  meta = {
    description = "Build a clan machine from origin/main, show its closure diff and, only after a yes, hold it for 24 h, wait for its comin to be idle and update it";
    license = lib.licenses.mit;
    mainProgram = "clan-update-ask";
  };
}
