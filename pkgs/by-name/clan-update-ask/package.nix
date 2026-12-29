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
  source ? import ../../../modules/lib/_fleet-source.nix,
  # The allowed-signers file of the release keys. The flake's app gives it from
  # flake.lib.fleetConvergence; without it the program refuses.
  releaseSigners ? null,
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
  runtimeEnv = {
    CLAN_UPDATE_ASK_FLOOR = activationFloor;
    CLAN_UPDATE_ASK_ADDRESS = source.address;
    CLAN_UPDATE_ASK_DIRECTORY = source.directory;
    CLAN_UPDATE_ASK_SIGNERS = if releaseSigners == null then "" else "${releaseSigners}";
  };
  text = builtins.readFile ./clan-update-ask.sh;
  meta = {
    description = "Build a clan machine from the signed release, fetched first, show its closure diff and, only after a yes, hold it while it waits for its comin to be idle and updates it";
    license = lib.licenses.mit;
    mainProgram = "clan-update-ask";
  };
}
