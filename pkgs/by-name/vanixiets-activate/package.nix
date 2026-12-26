{
  lib,
  writeShellApplication,
  coreutils,
  git,
  vanixiets-root,
  nix,
  activationFloor ? (import ../../../modules/lib/secret-rotation/_activation-floor.nix).commit,
}:
assert lib.assertMsg (
  builtins.match "[0-9a-f]{40}" activationFloor != null
) "vanixiets-activate: activationFloor must be a full commit id";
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
  runtimeEnv.VANIXIETS_ACTIVATE_FLOOR = activationFloor;
  text = builtins.readFile ./vanixiets-activate.sh;
  meta = {
    description = "Activate this machine or a named host through the .#darwin, .#os or .#home app";
    license = lib.licenses.mit;
    mainProgram = "vanixiets-activate";
  };
}
