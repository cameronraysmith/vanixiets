# join-effect-secrets: nixbot reads one secrets file for each repository whose
# effects it runs; this joins several. modules/effects/orbifold/secrets.nix
# runs it before nixbot starts.
{
  lib,
  writeShellApplication,
  runCommand,
  coreutils,
  jq,
}:
let
  source = builtins.readFile ./join-effect-secrets.sh;
  build =
    text:
    writeShellApplication {
      name = "join-effect-secrets";
      runtimeInputs = [
        coreutils
        jq
      ];
      inherit text;
      meta = {
        description = "Join nixbot secrets files into one, refusing a missing file and an entry named twice";
        license = lib.licenses.mit;
        mainProgram = "join-effect-secrets";
        platforms = lib.platforms.unix;
      };
    };
  without =
    from: to:
    assert lib.assertMsg (lib.hasInfix from source) "join-effect-secrets: no `${from}` to replace";
    lib.getExe (build (builtins.replaceStrings [ from ] [ to ] source));
  mutants = {
    twice-accepted = without "[ -z \"$twice\" ]" "true";
    missing-named-otherwise = without "[ -r \"$file\" ]" "true";
    any-json = without "type == \"object\" and " "";
    empty-accepted = without " and length > 0" "";
    several-documents = without "length == 1 and " "";
    stale-kept = without "rm -f \"$out\"\n" "";
    readable-by-others = without "umask 077\n" "";
    first-file-alone = without "jq -s add" "jq -s '.[0]'";
  };
in
(build source).overrideAttrs (old: {
  passthru = (old.passthru or { }) // {
    tests.unit =
      runCommand "join-effect-secrets-unit"
        {
          nativeBuildInputs = [ jq ];
        }
        ''
          bash -euo pipefail ${./test.sh} ${lib.getExe (build source)}
          ${lib.concatStrings (
            lib.mapAttrsToList (name: program: ''
              if bash -euo pipefail ${./test.sh} ${program} >log 2>&1; then
                echo "the mutant ${name} passes"
                exit 1
              fi
              grep -q '^FAIL: ' log || { cat log; echo "the mutant ${name} broke the test itself"; exit 1; }
              echo "${name}: $(grep '^FAIL: ' log)"
            '') mutants
          )}
          touch "$out"
        '';
  };
})
