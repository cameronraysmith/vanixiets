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
      # jq's variables stand in single quotes.
      excludeShellChecks = [ "SC2016" ];
      inherit text;
      meta = {
        description = "Join nixbot secrets files into one and give each entry a condition";
        license = lib.licenses.asl20;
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
    any-json = without "(.[0] | type == \"object\" and length > 0)" "(.[0] | length > 0)";
    empty-accepted = without "(.[0] | type == \"object\" and length > 0)" "(.[0] | type == \"object\")";
    several-documents = without "length == 1 and (.[0] | type == \"object\" and length" "(.[0] | type == \"object\" and length";
    stale-kept = without "rm -f \"$out\"\n" "";
    readable-by-others = without "umask 077\n" "";
    first-file-alone = without "def entries: .[] |" "def entries: .[0] |";
    condition-not-added = without "[entries | .value.condition = expected(.key)]" "[entries]";
    names-ignored = without " | .key |= ($names[0][.] // .)" "";
    names-unchecked = without "all(.[]; type == \"string\" and length > 0)" "true";
    unnamed-accepted = without "[ -z \"$unnamed\" ]" "true";
    exceptions-ignored = without "if $exceptions[0] | has($name)" "if false";
    shapeless-accepted = without "[ -z \"$shapeless\" ]" "true";
    unused-accepted = without "[ -z \"$unused\" ]" "true";
    other-overwritten = without "[ -z \"$other\" ]" "true";
    false-taken-for-none = without "select(.value.condition != null and" "select(.value.condition and";
    reason-not-asked = without " and (.reason | type == \"string\" and length > 0)" "";
    condition-not-asked = without " and .condition != null" "";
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
