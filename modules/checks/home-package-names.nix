# checks.x86_64-linux.home-package-names: pkgs/by-name/home-package-names as
# built, with a stub nix that records its arguments, answers the
# currentSystem query with `fixture-system` and the homePackageNames
# evaluation with compact JSON whose keys are out of order. Without an
# argument the program asks nix for the current system; with one it does
# not; both print the key-sorted, indented JSON. The case that must fail: a
# second argument exits 2 without running nix.
{ lib, ... }:
{
  perSystem =
    {
      pkgs,
      self',
      system,
      ...
    }:
    lib.mkIf (system == "x86_64-linux") {
      testSizes.checks.home-package-names = {
        class = "small";
        measured = false;
      };
      checks.home-package-names =
        let
          stubNix = pkgs.writeShellScriptBin "nix" ''
            printf '%s\n' "$*" >> "$NIX_LOG"
            case "$*" in
              "eval --impure --raw --expr builtins.currentSystem") printf fixture-system ;;
              *"--json .#lib.homePackageNames"*) echo '{"b@s":["z","a"],"a@s":["y"]}' ;;
            esac
          '';
          program = lib.getExe (self'.packages.home-package-names.override { nix = stubNix; });
          expected = pkgs.writeText "home-package-names-expected.json" ''
            {
              "a@s": [
                "y"
              ],
              "b@s": [
                "z",
                "a"
              ]
            }
          '';
          defaultLog = pkgs.writeText "home-package-names-default.log" ''
            eval --impure --raw --expr builtins.currentSystem
            --accept-flake-config eval --json .#lib.homePackageNames --apply f: f "fixture-system"
          '';
          namedLog = pkgs.writeText "home-package-names-named.log" ''
            --accept-flake-config eval --json .#lib.homePackageNames --apply f: f "aarch64-darwin"
          '';
        in
        pkgs.runCommand "home-package-names"
          {
            meta.description = "home-package-names defaults to the current system and prints key-sorted JSON";
          }
          ''
            export NIX_LOG=$PWD/nix.log
            failed=0

            ${program} > default.json
            if ! diff -u ${expected} default.json; then
              echo "FAIL without a system: output differs" >&2
              failed=1
            fi
            if ! diff -u ${defaultLog} "$NIX_LOG"; then
              echo "FAIL without a system: nix arguments differ" >&2
              failed=1
            fi

            rm "$NIX_LOG"
            ${program} aarch64-darwin > named.json
            if ! diff -u ${expected} named.json; then
              echo "FAIL with a system: output differs" >&2
              failed=1
            fi
            if ! diff -u ${namedLog} "$NIX_LOG"; then
              echo "FAIL with a system: nix arguments differ" >&2
              failed=1
            fi

            rm "$NIX_LOG"
            touch "$NIX_LOG"
            status=0
            ${program} aarch64-darwin extra > /dev/null 2>&1 || status=$?
            if [ "$status" != 2 ]; then
              echo "FAIL with two arguments: status $status, expected 2" >&2
              failed=1
            fi
            if [ -s "$NIX_LOG" ]; then
              echo "FAIL with two arguments: nix ran" >&2
              failed=1
            fi

            [ "$failed" = 0 ]
            touch $out
          '';
    };
}
