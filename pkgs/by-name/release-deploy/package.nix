# release-deploy: signs a proposed main commit with a steering key and hands
# it in on `deploy-signed`. `just release` runs it through the app of the same
# name (modules/apps/release-deploy.nix). It imports advance-deploy's git
# steps. checks.x86_64-linux.release-deploy-rehearsal runs it, and mutants
# built from `programText`, against local bare repositories, with `openssh`
# overridden by a stand-in for the security key.
{
  lib,
  writers,
  makeWrapper,
  symlinkJoin,
  advance-deploy,
  git,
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
  postBuild = ''
    wrapProgram $out/bin/release-deploy \
      --prefix PYTHONPATH : ${advance-deploy.branchModule} \
      --prefix PATH : ${
        lib.makeBinPath [
          git
          openssh
        ]
      }
  '';
  meta = {
    description = "Sign a proposed main commit with a steering key and hand it in as a release";
    license = lib.licenses.mit;
    mainProgram = "release-deploy";
  };
}
