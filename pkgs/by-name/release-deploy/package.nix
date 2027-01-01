# release-deploy: signs a proposed main commit with a steering key and pushes
# it to `deploy`. `just release` runs it through the app of the same
# name (modules/apps/release-deploy.nix). It imports advance-deploy's git
# steps. checks.x86_64-linux.release-deploy-rehearsal and, for what it says of
# keys, release-deploy-rehearsal-keys run it, and mutants built from
# `programText`, against local bare repositories, with `openssh` overridden by a
# stand-in for the security key.
{
  lib,
  writers,
  makeWrapper,
  symlinkJoin,
  advance-deploy,
  git,
  nixVersions,
  openssh,
  programText ? builtins.readFile ./release_deploy.py,
}:
let
  unwrapped = writers.writePython3Bin "release-deploy" {
    flakeIgnore = [ "E501" ];
  } programText;
in
symlinkJoin {
  name = "release-deploy";
  paths = [ unwrapped ];
  nativeBuildInputs = [ makeWrapper ];
  # Apple's ssh-keygen has no FIDO provider; nixpkgs' has one.
  # The `nix` a person has first may be another evaluator.
  postBuild = ''
    wrapProgram $out/bin/release-deploy \
      --prefix PYTHONPATH : ${advance-deploy.branchModule} \
      --prefix PATH : ${
        lib.makeBinPath [
          git
          nixVersions.nix_2_35
          openssh
        ]
      }
  '';
  meta = {
    description = "Sign a proposed main commit with a release key and push it as a release";
    license = lib.licenses.asl20;
    mainProgram = "release-deploy";
  };
}
