# sandbox-pointer: moves the signed `sandbox-pointer` branch to a pushed main
# commit, naming the sandbox manifests nixbot's record of that commit's tree
# lists. modules/effects/vanixiets/sandbox-pointer.nix wraps it as the
# sandbox-pointer-effect app; checks.x86_64-linux.sandbox-pointer-rehearsal
# runs it, and mutants built from `programText`, against a stand-in nixbot,
# a file:// cache and local bare repositories. It imports advance-deploy's
# git steps. The rehearsal pins the dry run's wording to the nix below.
{
  lib,
  writers,
  makeWrapper,
  symlinkJoin,
  advance-deploy,
  git,
  openssh,
  nix,
  programText ? builtins.readFile ./sandbox_pointer.py,
}:
let
  unwrapped = writers.writePython3Bin "sandbox-pointer" {
    flakeIgnore = [ "E501" ];
  } programText;
in
symlinkJoin {
  name = "sandbox-pointer";
  paths = [ unwrapped ];
  nativeBuildInputs = [ makeWrapper ];
  # git signs and verifies through ssh-keygen.
  postBuild = ''
    wrapProgram $out/bin/sandbox-pointer \
      --prefix PYTHONPATH : ${advance-deploy.branchModule} \
      --prefix PATH : ${
        lib.makeBinPath [
          git
          openssh
          nix
        ]
      }
  '';
  meta = {
    description = "Move the signed sandbox-pointer branch to a pushed main commit";
    license = lib.licenses.mit;
    mainProgram = "sandbox-pointer";
  };
  # The rehearsal runs the program with recording git and nix-store first
  # on PATH, which the wrapper's PATH prefix would shadow.
  passthru = { inherit unwrapped; };
}
