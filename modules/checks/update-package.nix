# checks.x86_64-linux.update-package: pkgs/by-name/update-package as built,
# with a stub nix that records its arguments, over a fixture tree holding one
# package with pin.json (`pinned`) and one without (`plain`). A pinned package
# with a version runs realize-pin; an unpinned one without a version builds and
# runs its updateScript, whose failure fails the run. The cases that must fail:
# a version for an unpinned package, none for a pinned one, and a wrong
# argument count each exit 2 without running nix.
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
      testSizes.checks.update-package = {
        class = "small";
        measured = false;
      };
      checks.update-package =
        let
          stubNix = pkgs.writeShellScriptBin "nix" ''
            printf '%s\n' "$*" >> "$NIX_LOG"
            if [ "$2" = build ]; then
              echo "$STUB_UPDATE_SCRIPT"
            fi
          '';
          updatePackage = lib.getExe (self'.packages.update-package.override { nix = stubNix; });
          updateScript = pkgs.writeShellScript "fixture-update-script" ''touch "$UPDATED"'';
          failingUpdateScript = pkgs.writeShellScript "fixture-failing-update-script" "exit 7";
        in
        pkgs.runCommand "update-package"
          {
            meta.description = "update-package dispatches on pin.json to realize-pin or the updateScript";
          }
          ''
            mkdir -p tree/pkgs/by-name/pinned tree/pkgs/by-name/plain
            echo '{}' > tree/pkgs/by-name/pinned/pin.json
            cd tree
            export NIX_LOG=$PWD/nix.log UPDATED=$PWD/updated
            export STUB_UPDATE_SCRIPT=${updateScript}
            failed=0

            # case <description> <expected status> <expected nix log> <expected stdout tail> <args...>
            case_() {
              local description=$1 status=$2 log=$3 tail=$4
              shift 4
              rm -f "$NIX_LOG" "$UPDATED" out.txt err.txt
              touch "$NIX_LOG"
              local actual=0
              ${updatePackage} "$@" > out.txt 2> err.txt || actual=$?
              if [ "$actual" != "$status" ]; then
                echo "FAIL $description: status $actual, expected $status" >&2
                cat err.txt >&2
                failed=1
              fi
              if [ "$(cat "$NIX_LOG")" != "$log" ]; then
                echo "FAIL $description: nix ran with" >&2
                cat "$NIX_LOG" >&2
                echo "expected: $log" >&2
                failed=1
              fi
              if [ "$(tail -n 1 out.txt)" != "$tail" ]; then
                echo "FAIL $description: stdout ends with '$(tail -n 1 out.txt)', expected '$tail'" >&2
                failed=1
              fi
            }

            done_line="Update complete. Review changes with: git diff"

            case_ "pinned package with a version runs realize-pin" 0 \
              "--accept-flake-config run .#realize-pin -- pinned 1.2.3" "$done_line" pinned 1.2.3

            case_ "unpinned package without a version runs its updateScript" 0 \
              "--accept-flake-config build .#plain.updateScript --no-link --print-out-paths" "$done_line" plain ""
            if [ ! -e "$UPDATED" ]; then
              echo "FAIL unpinned package without a version: the updateScript did not run" >&2
              failed=1
            fi

            case_ "unpinned package with the recipe's empty default omitted" 0 \
              "--accept-flake-config build .#plain.updateScript --no-link --print-out-paths" "$done_line" plain

            case_ "pinned package without a version is refused" 2 "" "" pinned ""
            if ! grep -q "pinned is pinned by pkgs/by-name/pinned/pin.json" err.txt; then
              echo "FAIL pinned package without a version: no pin.json message" >&2
              failed=1
            fi

            case_ "unpinned package with a version is refused" 2 "" "" plain 1.0.0
            if ! grep -q "plain has no pin.json" err.txt; then
              echo "FAIL unpinned package with a version: no pin.json message" >&2
              failed=1
            fi

            case_ "three arguments are refused" 2 "" "" plain 1.0.0 extra

            STUB_UPDATE_SCRIPT=${failingUpdateScript}
            case_ "a failing updateScript fails the run" 7 \
              "--accept-flake-config build .#plain.updateScript --no-link --print-out-paths" "Running updateScript for plain..." plain ""
            STUB_UPDATE_SCRIPT=${updateScript}

            rm -f "$NIX_LOG"
            touch "$NIX_LOG"
            if ${updatePackage} > /dev/null 2>&1; then
              echo "FAIL no arguments: accepted" >&2
              failed=1
            fi
            if [ -s "$NIX_LOG" ]; then
              echo "FAIL no arguments: nix ran" >&2
              failed=1
            fi

            [ "$failed" = 0 ]
            touch $out
          '';
    };
}
