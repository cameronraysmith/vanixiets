# release-record: records the releases on `deploy` and the branch's head for
# the telemetry store. release-record.service on magnetite runs it
# (modules/nixos/devloop-collection.nix). It imports advance-deploy's git
# steps, so a release verifies here as it does where `deploy` is moved.
# checks.x86_64-linux.release-record-rehearsal runs it, and mutants built from
# `programText`, against local bare repositories.
{
  lib,
  writers,
  makeWrapper,
  symlinkJoin,
  advance-deploy,
  git,
  openssh,
  programText ? builtins.readFile ./release_record.py,
}:
let
  unwrapped = writers.writePython3Bin "release-record" {
    flakeIgnore = [ "E501" ];
  } programText;
in
symlinkJoin {
  name = "release-record";
  paths = [ unwrapped ];
  nativeBuildInputs = [ makeWrapper ];
  # git verifies signatures through ssh-keygen.
  postBuild = ''
    wrapProgram $out/bin/release-record \
      --prefix PYTHONPATH : ${advance-deploy.branchModule} \
      --prefix PATH : ${
        lib.makeBinPath [
          git
          openssh
        ]
      }
  '';
  meta = {
    description = "Record the releases on the deploy branch and its head";
    license = lib.licenses.asl20;
    mainProgram = "release-record";
  };
}
