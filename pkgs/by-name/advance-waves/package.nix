# advance-waves: moves each `deploy-wave-<k>` branch forward behind `deploy`
# once the wave before it converged and soaked. It imports advance-deploy's
# git steps. checks.x86_64-linux.advance-waves-rehearsal runs it, and mutants
# built from `programSource`, against local bare repositories.
{
  lib,
  writers,
  makeWrapper,
  symlinkJoin,
  advance-deploy,
  git,
  openssh,
  programSource ? ./advance_waves.py,
}:
let
  unwrapped = writers.writePython3Bin "advance-waves" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile programSource);
in
symlinkJoin {
  name = "advance-waves";
  paths = [ unwrapped ];
  nativeBuildInputs = [ makeWrapper ];
  # git verifies signatures through ssh-keygen.
  postBuild = ''
    wrapProgram $out/bin/advance-waves \
      --prefix PYTHONPATH : ${advance-deploy.branchModule} \
      --prefix PATH : ${
        lib.makeBinPath [
          git
          openssh
        ]
      }
  '';
  meta = {
    description = "Move the wave branches forward behind the signed deploy branch";
    license = lib.licenses.mit;
    mainProgram = "advance-waves";
  };
}
