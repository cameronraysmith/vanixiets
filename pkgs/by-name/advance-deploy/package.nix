# advance-deploy: records each pushed main commit on `deploy-proposed`. The
# advance-deploy effect's program (modules/effects/vanixiets/advance-deploy.nix) runs it with
# the App's token; checks.x86_64-linux.advance-deploy-rehearsal runs it, and
# mutants built from `programText` and `branchText`, against local bare
# repositories. Its git steps are ./deploy_branch.py, which the
# other programs around `deploy` import through `passthru.branchModule`.
{
  lib,
  writers,
  makeWrapper,
  runCommand,
  symlinkJoin,
  git,
  programText ? builtins.readFile ./advance_deploy.py,
  branchText ? builtins.readFile ./deploy_branch.py,
}:
let
  flakeIgnore = [ "E501" ];
  branchModule = runCommand "deploy-branch-module" { } ''
    mkdir $out
    cp ${
      writers.writePython3 "deploy_branch.py" { inherit flakeIgnore; } branchText
    } $out/deploy_branch.py
  '';
  unwrapped = writers.writePython3Bin "advance-deploy" { inherit flakeIgnore; } programText;
in
symlinkJoin {
  name = "advance-deploy";
  paths = [ unwrapped ];
  nativeBuildInputs = [ makeWrapper ];
  postBuild = ''
    wrapProgram $out/bin/advance-deploy \
      --prefix PYTHONPATH : ${branchModule} \
      --prefix PATH : ${
        lib.makeBinPath [
          git
        ]
      }
  '';
  meta = {
    description = "Propose built main commits for release";
    license = lib.licenses.asl20;
    mainProgram = "advance-deploy";
  };
  passthru = { inherit branchModule; };
}
