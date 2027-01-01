{
  lib,
  inputs,
  writeShellApplication,
  coreutils,
  git,
  jq,
  nix,
  dix,
  openssh,
  comin-idle-wait,
  clan-cli,
  activationFloor ? inputs.self.lib.activationFloor.commit,
  source ? inputs.self.lib.fleetConvergence.source,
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
    description = "Build a clan machine from the latest signed release, show its closure diff and, after confirmation, set a deploy hold on it, wait until its comin is idle and update it";
    license = lib.licenses.asl20;
    mainProgram = "clan-update-ask";
  };
}
