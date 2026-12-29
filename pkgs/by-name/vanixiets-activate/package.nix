{
  lib,
  writeShellApplication,
  coreutils,
  git,
  vanixiets-root,
  nix,
  activationFloors ? (
    let
      floor = import ../../../modules/lib/secret-rotation/_activation-floor.nix;
    in
    [
      floor.commit
      floor.commitInOrbifold
    ]
  ),
}:
assert lib.assertMsg (
  activationFloors != [ ]
  && lib.all (floor: builtins.match "[0-9a-f]{40}" floor != null) activationFloors
) "vanixiets-activate: activationFloors must be full commit ids";
writeShellApplication {
  name = "vanixiets-activate";
  runtimeInputs = [
    coreutils
    git
    vanixiets-root
    nix
  ];
  # Homebrew is the host's (/opt/homebrew/bin/brew) and runs with the host's
  # PATH, which brew update needs for its own git and curl.
  inheritPath = true;
  runtimeEnv.VANIXIETS_ACTIVATE_FLOOR = lib.concatStringsSep " " activationFloors;
  text = builtins.readFile ./vanixiets-activate.sh;
  meta = {
    description = "Activate this machine or a named host through the .#darwin, .#os or .#home app";
    license = lib.licenses.mit;
    mainProgram = "vanixiets-activate";
  };
}
