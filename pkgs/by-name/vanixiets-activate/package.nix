{
  lib,
  writeShellApplication,
  coreutils,
  git,
  nix,
}:
writeShellApplication {
  name = "vanixiets-activate";
  runtimeInputs = [
    coreutils
    git
    nix
  ];
  # Homebrew is the host's (/opt/homebrew/bin/brew) and runs with the host's
  # PATH, which brew update needs for its own git and curl.
  inheritPath = true;
  text = builtins.readFile ./vanixiets-activate.sh;
  meta = {
    description = "Activate this machine or a named host through the .#darwin, .#os or .#home app";
    license = lib.licenses.mit;
    mainProgram = "vanixiets-activate";
  };
}
