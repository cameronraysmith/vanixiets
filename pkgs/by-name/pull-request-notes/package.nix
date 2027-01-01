# pull-request-notes: records in git notes, under refs/notes/pull-requests,
# the pull request that landed each commit on main, so the mapping lives in
# the repository. Python for the batched GraphQL queries and their JSON. The
# pull-request-notes effect (modules/effects/vanixiets/pull-request-notes.nix)
# runs it on every push to main; the backfill is the same program run once by
# hand. passthru.tests.integration runs it against ./fake_github.py and a
# scratch repository.
{
  lib,
  writers,
  makeWrapper,
  symlinkJoin,
  writeShellApplication,
  runCommand,
  git,
  jq,
  python3,
  coreutils,
  gnugrep,
  gnused,
}:
let
  unwrapped = writers.writePython3Bin "pull-request-notes" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./pull_request_notes.py);

  pull-request-notes = symlinkJoin {
    name = "pull-request-notes";
    paths = [ unwrapped ];
    nativeBuildInputs = [ makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/pull-request-notes --prefix PATH : ${lib.makeBinPath [ git ]}
    '';
    passthru.tests.integration =
      let
        test = writeShellApplication {
          name = "test-pull-request-notes";
          runtimeInputs = [
            pull-request-notes
            git
            jq
            python3
            coreutils
            gnugrep
            gnused
          ];
          text = builtins.readFile ./test-pull-request-notes.sh;
        };
      in
      runCommand "pull-request-notes-integration" { FAKE_GITHUB = ./fake_github.py; } ''
        ${lib.getExe test}
        touch $out
      '';
    meta = {
      description = "Record in git notes the pull request that landed each commit on main";
      license = lib.licenses.asl20;
      mainProgram = "pull-request-notes";
    };
  };
in
pull-request-notes
