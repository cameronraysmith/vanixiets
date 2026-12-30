{
  lib,
  writeShellApplication,
  coreutils,
  gawk,
  git,
  jq,
  vanixiets-root,
  comin-idle-wait,
  nix,
  source ? import ../../../modules/lib/_fleet-source.nix,
  activationFloors ? (
    let
      floor = import ../../../modules/lib/secret-rotation/_activation-floor.nix;
    in
    [
      floor.commit
      floor.commitInOrbifold
    ]
  ),
  # Homebrew, the file that marks NixOS, the program that appends to the deploy
  # record, and that record, on the host that is activated.
  brewPath ? "/opt/homebrew/bin/brew",
  nixosMarkerPath ? "/etc/NIXOS",
  appendPath ? "/run/current-system/sw/bin/deploy-record-append",
  recordPath ? "/var/log/deploy-record.jsonl",
}:
assert lib.assertMsg (
  activationFloors != [ ]
  && lib.all (floor: builtins.match "[0-9a-f]{40}" floor != null) activationFloors
) "vanixiets-activate: activationFloors must be full commit ids";
writeShellApplication {
  name = "vanixiets-activate";
  runtimeInputs = [
    coreutils
    gawk
    git
    jq
    vanixiets-root
    comin-idle-wait
    nix
  ];
  # Homebrew is the host's (/opt/homebrew/bin/brew) and runs with the host's
  # PATH, which brew update needs for its own git and curl.
  inheritPath = true;
  # These replace what the caller's environment holds under the same names.
  runtimeEnv = {
    VANIXIETS_ACTIVATE_FLOOR = lib.concatStringsSep " " activationFloors;
    VANIXIETS_ACTIVATE_SOURCE = source.address;
    VANIXIETS_ACTIVATE_BREW = brewPath;
    VANIXIETS_ACTIVATE_NIXOS_MARKER = nixosMarkerPath;
    VANIXIETS_ACTIVATE_APPEND = appendPath;
    VANIXIETS_ACTIVATE_RECORD = recordPath;
  };
  text = builtins.readFile ./vanixiets-activate.sh;
  meta = {
    description = "Activate this machine or a named host through the .#darwin, .#os or .#home app";
    license = lib.licenses.mit;
    mainProgram = "vanixiets-activate";
  };
}
