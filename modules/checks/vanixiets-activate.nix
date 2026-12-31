# checks.x86_64-linux.vanixiets-activate: pkgs/by-name/vanixiets-activate
# picks the app and target the old activation recipes did, and passes nh flags
# through unchanged. The package is built with stub `nix` and `git` (both log
# their arguments) and stub `uname` (answers from STUB_UNAME_S and
# STUB_UNAME_N), and with fixture paths for Homebrew and the NixOS marker,
# relative to the folder it runs in. A case varies the files there. Every case
# runs with the variables of these paths set to a file that does not exist,
# which the package must not heed.
# Cases:
# - auto on Darwin (short hostname, Homebrew update first, the NixOS marker
#   ignored);
# - auto on Darwin without Homebrew;
# - auto on NixOS (full hostname);
# - auto elsewhere ($USER through .#home);
# - the darwin, os and home subcommands.
#
# Each of these cases runs from `.` without running git. Refused, each without
# running nix or git: no subcommand, --main alone, an unknown subcommand, darwin
# without a hostname.
# The script is platform-independent shell, so the checks run on x86_64-linux
# only, where nixbot builds.
{ lib, ... }:
{
  perSystem =
    {
      pkgs,
      system,
      self',
      ...
    }:
    let
      inherit (self'.packages) comin-idle-wait deploy-record-append fleet-converge-gate;
      source = ../../pkgs/by-name/vanixiets-activate/vanixiets-activate.sh;
      stubNix = pkgs.writeShellScriptBin "nix" ''
        printf 'nix %s\n' "$*" >> "$STUB_LOG"
      '';
      stubGit = pkgs.writeShellScriptBin "git" ''
        printf 'git %s\n' "$*" >> "$STUB_LOG"
      '';
      stubUname = pkgs.writeShellScriptBin "uname" ''
        case "$1" in
          -s) echo "$STUB_UNAME_S" ;;
          -n) echo "$STUB_UNAME_N" ;;
          *) echo "stub uname: unexpected $*" >&2; exit 1 ;;
        esac
      '';
      vanixiets-root = pkgs.callPackage ../../pkgs/by-name/vanixiets-root/package.nix { };
      activate = pkgs.callPackage ../../pkgs/by-name/vanixiets-activate/package.nix {
        inherit vanixiets-root comin-idle-wait;
        nix = stubNix;
        git = stubGit;
        coreutils = stubUname;
        brewPath = "./brew";
        nixosMarkerPath = "./NIXOS";
        appendPath = "./absent";
        recordPath = "./absent";
      };
      # The app the program runs: nix --accept-flake-config run <dir>#<app>
      # -- <target> <dir> <flags>.
      appNix = pkgs.writeShellScriptBin "nix" ''
        if [ "$1 $2 $4" != "--accept-flake-config run --" ]; then
          echo "stub nix: unexpected $*" >&2
          exit 1
        fi
        flake=$3 target=$5 dir=$6
        shift 6
        echo "$dir" > "$TMPDIR/app-dir"
        printf 'app %s target %s flake %s place %s head %s uncommitted %s changes %s args%s\n' \
          "''${flake##*#}" "$target" \
          "$([ "''${flake%#*}" = "$dir" ] && echo dir || echo other)" \
          "$([ "$dir" = "$WORK" ] && echo work || echo clone)" \
          "$(git -C "$dir" rev-parse HEAD)" \
          "$([ -e "$dir/uncommitted" ] && echo present || echo absent)" \
          "$(git -C "$dir" status --porcelain --untracked-files=all | wc -l)" \
          "''${*:+ $*}" >> "$STUB_LOG"
      '';
      # The fixture's floor: commit A of the origin the rev check builds, whose
      # id is fixed by its content, author and date.
      floor = "6eb5073ef6322abda6a5b6879b33fd5726113ecb";
      # The floors of the package: a commit the fixture lacks, then its own.
      floors = [
        "2222222222222222222222222222222222222222"
        floor
      ];
      activateRev = pkgs.callPackage ../../pkgs/by-name/vanixiets-activate/package.nix {
        inherit vanixiets-root comin-idle-wait;
        nix = appNix;
        activationFloors = floors;
        brewPath = "../brew";
        nixosMarkerPath = "../absent";
        appendPath = "../absent";
        recordPath = "../absent";
      };
      # The commands the record check writes when it runs, whose folder is $t/bin.
      forward = pkgs.symlinkJoin {
        name = "forward";
        paths = map (name: pkgs.writeShellScriptBin name ''exec "$t/bin/${name}" "$@"'') [
          "nix"
          "uname"
          "comin-idle-wait"
        ];
      };
      # Its fixture paths are relative to the flake's folder in that check.
      activateRecord = pkgs.callPackage ../../pkgs/by-name/vanixiets-activate/package.nix {
        inherit vanixiets-root;
        nix = forward;
        coreutils = forward;
        comin-idle-wait = forward;
        source.address = "https://source.invalid/main";
        brewPath = "../../../none";
        nixosMarkerPath = "../../../none";
        appendPath = "../../../append";
        recordPath = "../../../record";
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        vanixiets-activate.class = "small";
        vanixiets-activate-record = {
          class = "medium";
          measured = false;
        };
        vanixiets-activate-rev = {
          class = "medium";
          measured = false;
        };
      };
      checks.vanixiets-activate =
        pkgs.runCommand "vanixiets-activate"
          {
            nativeBuildInputs = [ activate ];
          }
          ''
            set -uo pipefail
            cd "$TMPDIR"
            fail() { echo "FAIL: $*"; exit 1; }

            export STUB_LOG=$TMPDIR/calls.log
            cat > brew <<EOF
            #!${pkgs.runtimeShell}
            echo "brew \$*" >> $STUB_LOG
            EOF
            chmod +x brew
            export VANIXIETS_ACTIVATE_BREW=$TMPDIR/absent VANIXIETS_ACTIVATE_NIXOS_MARKER=$TMPDIR/absent
            export USER=raquel

            # expect <name> <expected log> -- <args>
            expect() {
              local name="$1" want="$2"
              shift 3
              : > "$STUB_LOG"
              vanixiets-activate "$@" 2> err || fail "$name: exited non-zero: $(cat err)"
              [ "$(cat "$STUB_LOG")" = "$want" ] || fail "$name: expected
            $want
            got
            $(cat "$STUB_LOG")"
              echo "case $name: passes"
            }
            # refuse <name> -- <args>
            refuse() {
              local name="$1"
              shift 2
              : > "$STUB_LOG"
              if vanixiets-activate "$@" 2> err; then fail "$name: accepted"; fi
              grep -q '^usage:' err || fail "$name: no usage message: $(cat err)"
              [ ! -s "$STUB_LOG" ] || fail "$name: ran $(cat "$STUB_LOG")"
              echo "case $name: refused"
            }

            : > NIXOS
            export STUB_UNAME_S=Darwin STUB_UNAME_N=stibnite.local
            expect auto-darwin "brew update
            nix --accept-flake-config run .#darwin -- stibnite . --dry --verbose" -- auto --dry --verbose

            rm NIXOS
            mv brew no-brew
            export STUB_UNAME_S=Darwin STUB_UNAME_N=blackphos
            expect auto-darwin-no-homebrew "nix --accept-flake-config run .#darwin -- blackphos ." -- auto
            mv no-brew brew

            : > NIXOS
            export STUB_UNAME_S=Linux STUB_UNAME_N=magnetite
            expect auto-nixos "nix --accept-flake-config run .#os -- magnetite . --ask" -- auto --ask

            rm NIXOS
            export STUB_UNAME_S=Linux STUB_UNAME_N=box.example
            expect auto-home "nix --accept-flake-config run .#home -- raquel . --dry" -- auto --dry

            expect darwin "brew update
            nix --accept-flake-config run .#darwin -- argentum . --ask" -- darwin argentum --ask
            expect os "nix --accept-flake-config run .#os -- cinnabar . --dry" -- os cinnabar --dry
            expect home "nix --accept-flake-config run .#home -- crs58 . --verbose" -- home crs58 --verbose

            refuse no-subcommand --
            refuse main-alone -- --main
            refuse unknown-subcommand -- --dry
            refuse darwin-without-hostname -- darwin

            touch $out
          '';
      # checks.x86_64-linux.vanixiets-activate-record: what an activation of the
      # Mac it runs on leaves in the deploy record, read as the gate reads it
      # (./vanixiets-activate/record.sh).
      checks.vanixiets-activate-record =
        pkgs.runCommand "vanixiets-activate-record"
          {
            nativeBuildInputs = [
              pkgs.gawk
              pkgs.git
              pkgs.jq
              pkgs.python3
              vanixiets-root
              deploy-record-append
            ];
          }
          ''
            PYTHONPATH=${fleet-converge-gate.modules} bash ${./vanixiets-activate/record.sh} \
              ${source} ${../../pkgs/by-name/fleet-converge-gate/fleet_converge_gate.py} ${lib.getExe activateRecord}
            touch $out
          '';
      # checks.x86_64-linux.vanixiets-activate-rev: --main and --rev against real
      # git. Each case clones the fixture origin afresh into a working copy. Its
      # main, origin/main, feature and v1 are stale at A, and it holds an
      # uncommitted edit and file. The stub `nix` records the app, the target, the
      # clone's HEAD, whether the clone is clean, and the flags. A case that
      # activates passes when the app runs once from a clean clone of the right
      # commit, the commit and whether it is on main are printed, the clone is
      # removed and the working copy is unchanged. A refusal passes when the program
      # exits with its message and runs neither the app nor Homebrew. Mutants that
      # resolve names from local refs, skip the floor, know only the first floor or
      # activate an unmerged commit unasked must fail.
      checks.vanixiets-activate-rev =
        pkgs.runCommand "vanixiets-activate-rev"
          {
            nativeBuildInputs = [
              activateRev
              appNix
              # For the mutants, which bash runs without the package's PATH.
              vanixiets-root
              pkgs.git
            ];
          }
          ''
            # Failures are counted, so a mutant's failing cases do not stop the build.
            set +e -uo pipefail
            cd "$TMPDIR"
            export HOME=$TMPDIR XDG_CONFIG_HOME=$TMPDIR/.config GIT_CONFIG_NOSYSTEM=1
            export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid
            export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
            export GIT_AUTHOR_DATE=2026-01-01T00:00:00Z GIT_COMMITTER_DATE=2026-01-01T00:00:00Z
            git config --global init.defaultBranch main
            git config --global advice.detachedHead false
            export VANIXIETS_ACTIVATE_FLOOR=${lib.escapeShellArg (lib.concatStringsSep " " floors)}

            export STUB_LOG=$TMPDIR/calls.log
            cat > brew <<EOF
            #!${pkgs.runtimeShell}
            echo "brew \$*" >> $STUB_LOG
            EOF
            chmod +x brew
            # For the mutants; the package has its own.
            export VANIXIETS_ACTIVATE_BREW=$TMPDIR/brew VANIXIETS_ACTIVATE_NIXOS_MARKER=$TMPDIR/absent
            export VANIXIETS_ACTIVATE_APPEND=$TMPDIR/absent VANIXIETS_ACTIVATE_RECORD=$TMPDIR/absent

            # The origin.
            git init -q src
            cd src
            echo a0 > f && git add f && git commit -qm A0
            A0=$(git rev-parse HEAD)
            echo a > f && git commit -qam A
            A=$(git rev-parse HEAD)
            [ "$A" = ${floor} ] || { echo "FAIL: the fixture's floor is $A, not ${floor}"; exit 1; }
            echo b > f && git commit -qam B
            B=$(git rev-parse HEAD)
            git checkout -q -b feature
            echo feature > f && git commit -qam F
            F=$(git rev-parse HEAD)
            git checkout -q --detach "$B"
            echo pr > f && git commit -qam P
            P=$(git rev-parse HEAD)
            git checkout -q --detach "$B"
            echo x > f && git commit -qam X
            X=$(git rev-parse HEAD)
            git checkout -q --detach "$A"
            echo t > f && git commit -qam T
            T=$(git rev-parse HEAD)
            git tag -a -m v1 v1 "$T"
            git branch both "$A"
            git tag both "$B"
            git checkout -q --orphan orphan
            echo u > f && git add f && git commit -qm U
            git checkout -q main
            git init -q --bare ../origin.git
            git push -q ../origin.git main feature orphan refs/heads/both refs/tags/v1 refs/tags/both \
              "$P:refs/pull/7/head" "$X:refs/keep/x"
            cd "$TMPDIR"

            export WORK=$TMPDIR/work
            # fresh: the working copy, cloned from origin, its refs stale at A,
            # with an uncommitted edit and file.
            fresh() {
              rm -rf "$WORK"
              git clone -q --no-local "file://$TMPDIR/origin.git" "$WORK"
              git -C "$WORK" reset -q --hard "$A"
              git -C "$WORK" update-ref refs/remotes/origin/main "$A"
              git -C "$WORK" branch -q -f feature "$A"
              git -C "$WORK" update-ref refs/remotes/origin/feature "$A"
              git -C "$WORK" tag -f v1 "$A" > /dev/null
              echo dirty > "$WORK/f"
              echo dirty > "$WORK/uncommitted"
              mkdir -p "$WORK/modules/lib"
              touch "$WORK/modules/lib/fleet-convergence.nix"
            }
            # untouched: the working copy's branch, HEAD and edits are as fresh left them.
            untouched() {
              [ "$(git -C "$WORK" rev-parse refs/heads/main refs/heads/feature)" = "$A
            $A" ] &&
                [ "$(git -C "$WORK" symbolic-ref HEAD)" = refs/heads/main ] &&
                [ "$(cat "$WORK/f" "$WORK/uncommitted")" = "dirty
            dirty" ]
            }

            failures=0
            fail() { echo "FAIL: $*"; failures=$((failures + 1)); }
            # run <program> <args>: the package, or a mutant run by bash, from the
            # working copy.
            run() {
              local program=$1
              shift
              rm -f "$TMPDIR/app-dir"
              : > "$STUB_LOG"
              if [ "$program" = package ]; then
                (cd "$WORK" && vanixiets-activate "$@") > out 2> err
              else
                (cd "$WORK" && bash -o errexit -o nounset -o pipefail "$program" "$@") > out 2> err
              fi
            }
            # expect <program> <name> <commit> <where> <printed ref> <app log line
            # after the head> -- <args>
            expect() {
              local program=$1 name=$2 commit=$3 where=$4 ref=$5 want=$6 app target
              shift 7
              fresh
              if ! run "$program" "$@"; then
                fail "$name: exited non-zero: $(cat err)"
                return
              fi
              want=$(printf '%s\n' "$want" | sed "s/HEAD/$commit/")
              [ "$(cat "$STUB_LOG")" = "$want" ] || fail "$name: expected
            $want
            got
            $(cat "$STUB_LOG")"
              app=$(sed -n 's/^app \([^ ]*\) target \([^ ]*\) .*/\1 \2/p' "$STUB_LOG")
              grep -qxF "vanixiets-activate: $app from $ref $commit ($where)" out ||
                fail "$name: printed $(cat out)"
              [ -s "$TMPDIR/app-dir" ] && [ ! -e "$(cat "$TMPDIR/app-dir")" ] ||
                fail "$name: clone $(cat "$TMPDIR/app-dir" 2>/dev/null) left behind"
              untouched || fail "$name: the working copy changed"
            }
            # refuse <program> <name> <message pattern> -- <args>
            refuse() {
              local program=$1 name=$2 pattern=$3
              shift 4
              fresh
              if run "$program" "$@"; then
                fail "$name: accepted"
                return
              fi
              grep -q -- "$pattern" err || fail "$name: no message matching $pattern: $(cat err)"
              [ ! -s "$STUB_LOG" ] || fail "$name: ran $(cat "$STUB_LOG")"
              untouched || fail "$name: the working copy changed"
            }

            fresh
            git -C "$WORK" cat-file -e "$X" 2> /dev/null && { echo "FAIL: the working copy has X"; exit 1; }
            # Two commits whose ids share their first four characters.
            tree=$(git -C "$WORK" rev-parse "$A^{tree}")
            declare -A seen
            i=0
            while :; do
              c=$(git -C "$WORK" commit-tree -p "$A" -m "n $i" "$tree")
              if [ -n "''${seen[''${c:0:4}]-}" ]; then
                ambiguous=''${c:0:4}
                break
              fi
              seen[''${c:0:4}]=$c
              i=$((i + 1))
            done
            # ambiguous_commits: the same commits again, in a fresh working copy.
            ambiguous_commits() {
              local j
              for j in $(seq 0 "$i"); do
                git -C "$WORK" commit-tree -p "$A" -m "n $j" "$tree" > /dev/null
              done
            }

            # suite <program>: every case against <program>; failures counts those
            # that fail.
            suite() {
              local p=$1 line="target cinnabar flake dir place clone head HEAD uncommitted absent changes 0 args"
              failures=0
              expect "$p" rev-main "$B" "on main" main "app os $line --ask" -- --rev main os cinnabar --ask
              expect "$p" main "$B" "on main" main "app os $line --ask" -- os cinnabar --main --ask
              expect "$p" rev-equals-tag "$T" "NOT on main: unmerged" v1 "app os $line" -- os cinnabar --rev=v1 --unmerged
              expect "$p" tag "$T" "NOT on main: unmerged" v1 "app home target crs58 flake dir place clone head HEAD uncommitted absent changes 0 args --dry" -- --unmerged --rev v1 home crs58 --dry
              expect "$p" branch "$F" "NOT on main: unmerged" feature "app os $line --ask --dry" -- os cinnabar --ask --rev feature --unmerged --dry
              expect "$p" pr "$P" "NOT on main: unmerged" pr/7 "app os $line" -- --rev pr/7 --unmerged os cinnabar
              expect "$p" pull-ref "$P" "NOT on main: unmerged" refs/pull/7/head "app os $line" -- --rev refs/pull/7/head os cinnabar --unmerged
              expect "$p" full-id-fetched "$X" "NOT on main: unmerged" "$X" "app os $line --ask" -- --rev "$X" --unmerged os cinnabar --ask
              expect "$p" unmerged-on-main "$B" "on main" main "app os $line" -- --rev main --unmerged os cinnabar
              expect "$p" floor-itself "$A" "on main" "$A" "app os $line" -- --rev "$A" os cinnabar
              expect "$p" abbreviated-id "$A" "on main" "''${A:0:10}" "app os $line" -- --rev "''${A:0:10}" os cinnabar
              expect "$p" darwin "$B" "on main" main "brew update
            app darwin target argentum flake dir place clone head HEAD uncommitted absent changes 0 args --ask" -- darwin argentum --rev main --ask
              expect "$p" separator "$B" "on main" main "app home target crs58 flake dir place clone head HEAD uncommitted absent changes 0 args -- --rev feature" -- home crs58 --rev main -- --rev feature

              refuse "$p" rev-without-value '^usage:' -- os cinnabar --rev
              refuse "$p" rev-then-flag '^usage:' -- --rev --ask os cinnabar
              refuse "$p" rev-and-main '^usage:' -- --rev feature --main os cinnabar
              refuse "$p" unknown-ref 'no branch, tag or pull request' -- darwin argentum --rev nosuch
              refuse "$p" unknown-full-id 'neither this repository nor origin' -- --rev 0000000000000000000000000000000000000000 os cinnabar
              refuse "$p" branch-and-tag 'both a branch and a tag' -- --rev both os cinnabar
              refuse "$p" unmerged-without-flag 'not on main; add --unmerged' -- --rev feature os cinnabar
              refuse "$p" unmerged-without-rev '^usage:' -- --unmerged os cinnabar
              refuse "$p" before-floor 'does not descend from the floor' -- --rev "$A0" os cinnabar
              refuse "$p" unrelated-history 'does not descend from the floor' -- --rev orphan --unmerged os cinnabar
              fresh
              ambiguous_commits
              if run "$p" --rev "$ambiguous" os cinnabar; then
                fail "ambiguous-id: accepted"
              else
                grep -q 'ambiguous' err || fail "ambiguous-id: no message: $(cat err)"
                [ ! -s "$STUB_LOG" ] || fail "ambiguous-id: ran $(cat "$STUB_LOG")"
              fi
            }

            suite package
            [ "$failures" = 0 ] || { echo "the program fails $failures cases"; exit 1; }
            # A floor the repository lacks refuses every commit.
            fresh
            : > "$STUB_LOG"
            if (cd "$WORK" && VANIXIETS_ACTIVATE_FLOOR=1111111111111111111111111111111111111111 \
              bash -o errexit -o nounset -o pipefail ${source} --rev main os cinnabar) > out 2> err; then
              echo "FAIL: floor-absent: accepted"
              exit 1
            fi
            grep -q 'does not descend from the floor 1111111111111111111111111111111111111111' err ||
              { echo "FAIL: floor-absent: $(cat err)"; exit 1; }
            [ ! -s "$STUB_LOG" ] || { echo "FAIL: floor-absent: ran $(cat "$STUB_LOG")"; exit 1; }
            echo "the program passes every case"

            # mutant <name> <sed program>: the mutant differs from the program and
            # fails at least one case.
            mutant() {
              sed "$2" ${source} > "$TMPDIR/$1.sh"
              if cmp -s ${source} "$TMPDIR/$1.sh"; then
                echo "FAIL: $1 is the program itself"
                exit 1
              fi
              suite "$TMPDIR/$1.sh" > "$TMPDIR/$1.log"
              if [ "$failures" = 0 ]; then
                echo "FAIL: $1 passes every case"
                exit 1
              fi
              echo "$1: fails $failures cases"
            }
            mutant mutant-local-refs 's/ls-remote origin/ls-remote ./'
            mutant mutant-no-floor 's/if \[ "\$above" = false \]; then/if false; then/'
            mutant mutant-first-floor-only 's/for id in "''${floors\[@\]}"; do/for id in "$floors"; do/'
            mutant mutant-unmerged-unasked 's/elif \[ "\$unmerged" = true \]; then/elif true; then/'
            mutant mutant-no-warning 's/NOT on main: unmerged/on main/'

            touch $out
          '';
    };
}
