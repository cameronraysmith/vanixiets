# advance-deploy: moves the signed `deploy` branch forward to a pushed main
# commit. The advance-deploy effect's program
# (modules/effects/vanixiets/advance-deploy.nix) runs it with the App's token;
# checks.x86_64-linux.advance-deploy-rehearsal runs it against local bare
# repositories with a throwaway key.
{
  lib,
  writers,
  makeWrapper,
  symlinkJoin,
  git,
  openssh,
}:
let
  unwrapped = writers.writePython3Bin "advance-deploy" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./advance_deploy.py);
in
symlinkJoin {
  name = "advance-deploy";
  paths = [ unwrapped ];
  nativeBuildInputs = [ makeWrapper ];
  # git signs and verifies through ssh-keygen.
  postBuild = ''
    wrapProgram $out/bin/advance-deploy \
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
}
