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
  activationFloor ? (import ../../../modules/lib/secret-rotation/_activation-floor.nix).commit,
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
  runtimeEnv.CLAN_UPDATE_ASK_FLOOR = activationFloor;
  text = builtins.readFile ./clan-update-ask.sh;
  meta = {
    description = "Build a clan machine from origin's main, fetched first, show its closure diff and, only after a yes, hold it while it waits for its comin to be idle and updates it";
    license = lib.licenses.mit;
    mainProgram = "clan-update-ask";
  };
}
