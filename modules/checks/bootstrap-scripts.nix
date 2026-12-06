# Fails on a scripts/bootstrap script that shellcheck or `bash -n` rejects,
# on a Makefile target with a script whose recipe is anything but the one
# line calling it, or on a row of bootstrap-scripts/rows whose recording
# (exit status, stub calls, stdout) differs from bootstrap-scripts/expected,
# run directly and through make. The aarch64-darwin check runs the rows that
# touch no host path under /bin/bash, the bash 3.2 a bare Mac runs them with.
{ lib, ... }:
let
  src = lib.fileset.toSource {
    root = ../..;
    fileset = lib.fileset.unions [
      ../../Makefile
      ../../scripts/bootstrap
    ];
  };
  dir = ./bootstrap-scripts;
  systems = [
    "x86_64-linux"
    "aarch64-darwin"
  ];
in
{
  perSystem =
    { pkgs, system, ... }:
    let
      linux = system == "x86_64-linux";
      tools = [
        pkgs.coreutils
        pkgs.gnumake
      ]
      ++ lib.optional linux pkgs.bubblewrap;
      # Runs every row in MODE over the tree SRC into OUT, under scratch WORK.
      rows = ''
        rows() {
          (
            MODE=$1 SRC=$2 OUT=$3 WORK=$4 ONLY=''${5:-}
            mkdir -p "$OUT" "$WORK/base"
            for t in env dirname cat chmod mkdir rm; do ln -sf ${pkgs.coreutils}/bin/$t "$WORK/base/$t"; done
            ln -sf "$SH" "$WORK/base/bash"
            BASE=$WORK/base
            . ${dir}/harness.sh
            for r in ${dir}/rows/*.sh; do . "$r"; done
          )
        }
        # Prints a line per row of OUT that differs from its expected
        # recording; with `make`, a failing status compares as failed,
        # since make exits 2 whatever its recipe's status.
        compare() {
          local out=$1 mode=''${2:-} found=0 rec name
          normalize() {
            if [ "$mode" = make ]; then sed '1s/^status [1-9][0-9]*$/status failed/' "$1"; else cat "$1"; fi
          }
          for rec in "$out"/*.rec; do
            name=''${rec##*/}
            if [ ! -f ${dir}/expected/"$name" ]; then
              echo "row ''${name%.rec}: no expected/$name"
            elif ! diff -u <(normalize ${dir}/expected/"$name") <(normalize "$rec") >"$rec.diff"; then
              echo "row ''${name%.rec}: the recording differs from expected/$name"
              cat "$rec.diff"
            fi
            found=1
          done
          [ "$found" = 1 ] || echo "no row ran in $out"
        }
        fail() { echo "bootstrap-scripts: $*" >&2; exit 1; }
        expectFailure() {
          grep -qxF -- "$2" "$1" || { cat "$1"; fail "mutant $1 did not fail with: $2"; }
        }
      '';
    in
    {
      testSizes.checks = lib.optionalAttrs (lib.elem system systems) {
        bootstrap-scripts = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (lib.elem system systems) {
        bootstrap-scripts =
          pkgs.runCommand "bootstrap-scripts"
            {
              nativeBuildInputs = tools ++ [ pkgs.shellcheck ];
              meta.description = "the bootstrap scripts lint, the Makefile only calls them, and their stub rows match";
            }
            (
              ''
                set -euo pipefail
                ${rows}
                shellcheck ${src}/scripts/bootstrap/*.sh
                shellcheck -s bash ${dir}/harness.sh ${dir}/structure.sh ${dir}/rows/*.sh
                for f in ${src}/scripts/bootstrap/*.sh; do bash -n "$f"; done

                bash ${dir}/structure.sh ${src}/Makefile ${src}/scripts/bootstrap >structure
                [ ! -s structure ] || { cat structure; fail "the Makefile holds logic of a scripted target"; }
                sed 's|^\t@bash scripts/bootstrap/verify.sh$|&\n\t@echo extra|' ${src}/Makefile >mutant.mk
                bash ${dir}/structure.sh mutant.mk ${src}/scripts/bootstrap >structure-mutant
                expectFailure structure-mutant 'verify: 2 recipe lines; expected one, `@bash scripts/bootstrap/verify.sh`'

                cp -r ${src} mutant-src
                chmod -R u+w mutant-src
                sed -i 's|nix flake metadata \.|nix flake metadata ./|' mutant-src/scripts/bootstrap/verify.sh
              ''
              + (
                if linux then
                  ''
                    export SH=${pkgs.bash}/bin/bash STUB_SH=${pkgs.bash}/bin/bash MAKE_BIN=${pkgs.gnumake}/bin/make
                    export BWRAP=${pkgs.bubblewrap}/bin/bwrap BWRAP_SH=${pkgs.dash}/bin/dash BWRAP_BASH=${pkgs.bash}/bin/bash
                    export SCOPES="any linux"
                  ''
                else
                  # Runs the host's /bin/bash, the bash under test, which Nix
                  # cannot build; the darwin sandbox exposes it by default
                  # (sandbox-paths). Only rows of scope any run, so the
                  # check writes nothing outside its build directory.
                  ''
                    [ "$(/bin/bash -c 'echo "''${BASH_VERSINFO[0]}.''${BASH_VERSINFO[1]}"')" = 3.2 ] \
                      || fail "/bin/bash is not bash 3.2: $(/bin/bash --version | head -1)"
                    export SH=/bin/bash STUB_SH=${pkgs.bash}/bin/bash MAKE_BIN=${pkgs.gnumake}/bin/make
                    export SCOPES=any
                  ''
              )
              + ''
                rows new ${src} "$PWD/new" "$PWD/work-new"
                rows make ${src} "$PWD/make" "$PWD/work-make"
                compare "$PWD/new" >findings
                compare "$PWD/make" make >>findings
                [ ! -s findings ] || { cat findings; fail "rows differ from their expected recordings"; }

                rows new "$PWD/mutant-src" "$PWD/mutant" "$PWD/work-mutant" verify-flake-invalid-direnv-absent
                compare "$PWD/mutant" >findings-mutant
                expectFailure findings-mutant 'row verify-flake-invalid-direnv-absent: the recording differs from expected/verify-flake-invalid-direnv-absent.rec'
              ''
              + lib.optionalString linux ''
                sed -i 's|releases/download/|releases/latest/download/|' mutant-src/scripts/bootstrap/install-nix.sh
                rows new "$PWD/mutant-src" "$PWD/mutant-url" "$PWD/work-mutant-url" install-nix-darwin-arm64
                compare "$PWD/mutant-url" >findings-mutant-url
                expectFailure findings-mutant-url 'row install-nix-darwin-arm64: the recording differs from expected/install-nix-darwin-arm64.rec'

                cp -r ${src} mutant-path-src
                chmod -R u+w mutant-path-src
                sed -i 's|^installer=\$installer_dir/nix-installer$|installer=/tmp/nix-installer|' mutant-path-src/scripts/bootstrap/install-nix.sh
                ! cmp -s ${src}/scripts/bootstrap/install-nix.sh mutant-path-src/scripts/bootstrap/install-nix.sh \
                  || fail "the fixed-path mutant changed nothing"
                rows new "$PWD/mutant-path-src" "$PWD/mutant-path" "$PWD/work-mutant-path" install-nix-hostile-tmp
                compare "$PWD/mutant-path" >findings-mutant-path
                expectFailure findings-mutant-path 'row install-nix-hostile-tmp: the recording differs from expected/install-nix-hostile-tmp.rec'
              ''
              + ''
                touch $out
              ''
            );
      };
    };
}
