# Behavioural check of niks3-realisation-lookup.patch: niks3's realisation
# tests, built from the pinned input with flake.lib.niks3ClientPatches (as
# nixbot's uploader is) plus ./niks3-realisation-lookup/realisation-test.patch,
# whose tests read the calls made to stub `nix` and `nix-store`. Each mutant
# must fail exactly its named tests: unpatched, and dropUnreadable, which
# drops a derivation niks3 cannot read without asking the store. Only the
# client's test binary is compiled. x86_64-linux only: nixbot runs there.
{ config, inputs, ... }:
let
  flakeLib = config.flake.lib;
in
{
  perSystem =
    {
      lib,
      pkgs,
      system,
      ...
    }:
    let
      clientTests =
        patches:
        inputs.niks3.packages.${system}.niks3-tests.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ patches ++ [ ./niks3-realisation-lookup/realisation-test.patch ];
          buildPhase = ''
            runHook preBuild
            export GOMAXPROCS=$NIX_BUILD_CORES
            go test -c -p "$NIX_BUILD_CORES" ./client -o client.test
            runHook postBuild
          '';
          installPhase = ''
            runHook preInstall
            install -D client.test $out/bin/niks3-client.test
            runHook postInstall
          '';
        });
      run =
        tests:
        "${tests}/bin/niks3-client.test -test.run 'Realisation|FloatingInstallable|WithFixedOutputs' -test.v";

      mutants = {
        unpatched = {
          patches = [ ];
          failing = [
            "TestQueryRealisationsKeepsValidUnreadableDerivers"
            "TestQueryRealisationsQueriesAllWhenValidityFails"
            "TestQueryRealisationsSkipsAbsentDerivers"
          ];
        };
        dropUnreadable = {
          patches = flakeLib.niks3ClientPatches ++ [ ./niks3-realisation-lookup/drop-unreadable.patch ];
          failing = [
            "TestFloatingInstallable"
            "TestQueryRealisationsKeepsValidUnreadableDerivers"
            "TestQueryRealisationsQueriesAllWhenValidityFails"
          ];
        };
      };

      niks3-realisation-lookup =
        pkgs.runCommand "niks3-realisation-lookup"
          {
            meta.description = "behavioural check: niks3 does not query realisations of derivations the store reports invalid, with two mutants";
          }
          ''
            export HOME=$TMPDIR
            ${run (clientTests flakeLib.niks3ClientPatches)} 2>&1 | tee result.txt
            test "''${PIPESTATUS[0]}" -eq 0
            ${lib.concatStrings (
              lib.mapAttrsToList (name: mutant: ''
                if ${run (clientTests mutant.patches)} > mutant.txt 2>&1; then
                  cat mutant.txt
                  echo "FAIL: mutant ${name} was accepted" >&2
                  exit 1
                fi
                failing=$(sed -n 's/^--- FAIL: \([^ ]*\) .*/\1/p' mutant.txt | sort | tr '\n' ' ')
                if [ "$failing" != "${lib.concatMapStrings (t: "${t} ") mutant.failing}" ]; then
                  cat mutant.txt
                  echo "FAIL: mutant ${name} failed $failing" >&2
                  exit 1
                fi
                echo "mutant ${name} rejected by $failing" | tee -a result.txt
              '') mutants
            )}
            mkdir -p $out
            cp result.txt $out/
          '';
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        niks3-realisation-lookup = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        inherit niks3-realisation-lookup;
      };
    };
}
