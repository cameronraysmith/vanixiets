{
  lib,
  writeShellApplication,
  coreutils,
  git,
  jq,
  nix,
  dix,
  openssh,
  comin-idle-wait,
  clan-cli,
}:
writeShellApplication {
  name = "clan-update-ask";
  runtimeInputs = [
    clan-cli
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
