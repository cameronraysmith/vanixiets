# advance-deploy: moves the signed `deploy` branch forward to a pushed main
# commit. The advance-deploy effect's program
# (modules/effects/vanixiets/advance-deploy.nix) runs it with the App's token;
# checks.x86_64-linux.advance-deploy-rehearsal runs it against local bare
# repositories with a throwaway key. Its git steps are ./deploy_branch.py,
# which advance-waves imports too through `passthru.branchModule`.
{
  lib,
  writers,
  makeWrapper,
  runCommand,
  symlinkJoin,
  git,
  openssh,
}:
let
  flakeIgnore = [ "E501" ];
  branchModule = runCommand "deploy-branch-module" { } ''
    mkdir $out
    cp ${
      writers.writePython3 "deploy_branch.py" { inherit flakeIgnore; } (
        builtins.readFile ./deploy_branch.py
      )
    } $out/deploy_branch.py
  '';
  unwrapped = writers.writePython3Bin "advance-deploy" {
    inherit flakeIgnore;
  } (builtins.readFile ./advance_deploy.py);
in
symlinkJoin {
  name = "advance-deploy";
  paths = [ unwrapped ];
  nativeBuildInputs = [ makeWrapper ];
  # git signs and verifies through ssh-keygen.
  postBuild = ''
    wrapProgram $out/bin/advance-deploy \
      --prefix PYTHONPATH : ${branchModule} \
      --prefix PATH : ${
        lib.makeBinPath [
          git
          openssh
        ]
      }
  '';
  meta = {
    description = "Move the signed deploy branch forward to a pushed main commit";
    license = lib.licenses.mit;
    mainProgram = "advance-deploy";
  };
  passthru = { inherit branchModule; };
}
