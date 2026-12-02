# checks.x86_64-linux.vanixiets-activate: pkgs/by-name/vanixiets-activate
# picks the app and target the old activation recipes did, and passes nh flags
# through unchanged. The package is built with stub `nix` and `git` (both log
# their arguments; `git` answers the repository root from STUB_REPO and
# origin/main from STUB_REV) and stub `uname` (answers from STUB_UNAME_S and
# STUB_UNAME_N); Homebrew and the NixOS marker are fixture paths through
# VANIXIETS_ACTIVATE_BREW and VANIXIETS_ACTIVATE_NIXOS_MARKER.
# Cases: auto on Darwin (short hostname, Homebrew update first, the NixOS
# marker ignored), auto on Darwin without Homebrew, auto on NixOS (full
# hostname), auto elsewhere ($USER through .#home), the darwin, os and home
# subcommands, each from `.` without running git; with --main first, among the
# nh flags, and before a `--` that passes a later --main through: origin/main
# fetched, cloned and checked out, its commit printed, the app run from the
# clone with the clone in place of `.`, --main not passed to nh, and the clone
# removed on exit; refused: no subcommand, --main alone, an unknown one,
# darwin without a hostname, each without running nix or git.
# The script is platform-independent shell, so the check runs on x86_64-linux
# only, where nixbot builds.
{ lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      stubNix = pkgs.writeShellScriptBin "nix" ''
        printf 'nix %s\n' "$*" >> "$STUB_LOG"
      '';
      stubGit = pkgs.writeShellScriptBin "git" ''
        printf 'git %s\n' "$*" >> "$STUB_LOG"
        [ "$1" = -C ] && shift 2
        case "$1 $2" in
          "rev-parse --show-toplevel") echo "$STUB_REPO" ;;
          "rev-parse origin/main") echo "$STUB_REV" ;;
        esac
      '';
      stubUname = pkgs.writeShellScriptBin "uname" ''
        case "$1" in
          -s) echo "$STUB_UNAME_S" ;;
          -n) echo "$STUB_UNAME_N" ;;
          *) echo "stub uname: unexpected $*" >&2; exit 1 ;;
        esac
      '';
      activate = pkgs.callPackage ../../pkgs/by-name/vanixiets-activate/package.nix {
        nix = stubNix;
        git = stubGit;
        coreutils = stubUname;
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        # nixbot: 0 runs, too few to class
        vanixiets-activate = {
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
            : > NIXOS
            export VANIXIETS_ACTIVATE_BREW=$TMPDIR/brew
            export VANIXIETS_ACTIVATE_NIXOS_MARKER=$TMPDIR/absent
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

            # expect_main <name> <expected log, CLONE for the clone path> -- <args>
            expect_main() {
              local name="$1" want="$2" clone
              shift 3
              : > "$STUB_LOG"
              vanixiets-activate "$@" > out 2> err || fail "$name: exited non-zero: $(cat err)"
              clone=$(sed -n 's/^git clone -q --shared --no-checkout [^ ]* //p' "$STUB_LOG")
              [ -n "$clone" ] || fail "$name: no clone in
            $(cat "$STUB_LOG")"
              [ ! -e "$clone" ] || fail "$name: clone $clone left behind"
              want=$(printf '%s\n' "$want" | sed "s|CLONE|$clone|g")
              [ "$(cat "$STUB_LOG")" = "$want" ] || fail "$name: expected
            $want
            got
            $(cat "$STUB_LOG")"
              grep -q "from origin/main $STUB_REV\$" out || fail "$name: commit not printed: $(cat out)"
              echo "case $name: passes"
            }

            export STUB_UNAME_S=Darwin STUB_UNAME_N=stibnite.local VANIXIETS_ACTIVATE_NIXOS_MARKER=$TMPDIR/NIXOS
            expect auto-darwin "brew update
            nix --accept-flake-config run .#darwin -- stibnite . --dry --verbose" -- auto --dry --verbose

            export STUB_UNAME_S=Darwin STUB_UNAME_N=blackphos VANIXIETS_ACTIVATE_NIXOS_MARKER=$TMPDIR/absent
            VANIXIETS_ACTIVATE_BREW=$TMPDIR/absent
            expect auto-darwin-no-homebrew "nix --accept-flake-config run .#darwin -- blackphos ." -- auto
            VANIXIETS_ACTIVATE_BREW=$TMPDIR/brew

            export STUB_UNAME_S=Linux STUB_UNAME_N=magnetite VANIXIETS_ACTIVATE_NIXOS_MARKER=$TMPDIR/NIXOS
            expect auto-nixos "nix --accept-flake-config run .#os -- magnetite . --ask" -- auto --ask

            export STUB_UNAME_S=Linux STUB_UNAME_N=box.example VANIXIETS_ACTIVATE_NIXOS_MARKER=$TMPDIR/absent
            expect auto-home "nix --accept-flake-config run .#home -- raquel . --dry" -- auto --dry

            expect darwin "brew update
            nix --accept-flake-config run .#darwin -- argentum . --ask" -- darwin argentum --ask
            expect os "nix --accept-flake-config run .#os -- cinnabar . --dry" -- os cinnabar --dry
            expect home "nix --accept-flake-config run .#home -- crs58 . --verbose" -- home crs58 --verbose

            export STUB_REPO=$TMPDIR/repo STUB_REV=0123456789abcdef0123456789abcdef01234567
            clone_log="git rev-parse --show-toplevel
            git -C $STUB_REPO fetch -q origin main
            git -C $STUB_REPO rev-parse origin/main
            git clone -q --shared --no-checkout $STUB_REPO CLONE
            git -C CLONE checkout -q --detach $STUB_REV"
            expect_main main-first "brew update
            $clone_log
            nix --accept-flake-config run CLONE#darwin -- argentum CLONE --ask --dry" -- --main darwin argentum --ask --dry
            expect_main main-among-flags "$clone_log
            nix --accept-flake-config run CLONE#os -- cinnabar CLONE --dry --verbose" -- os cinnabar --dry --main --verbose
            expect_main main-before-separator "$clone_log
            nix --accept-flake-config run CLONE#home -- crs58 CLONE -- --main" -- home crs58 --main -- --main

            refuse no-subcommand --
            refuse main-alone -- --main
            refuse unknown-subcommand -- --dry
            refuse darwin-without-hostname -- darwin

            touch $out
          '';
    };
}
