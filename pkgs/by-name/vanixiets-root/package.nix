{
  lib,
  writeShellApplication,
  coreutils,
  git,
  runCommand,
}:
(writeShellApplication {
  name = "vanixiets-root";
  runtimeInputs = [
    coreutils
    git
  ];
  text = builtins.readFile ./vanixiets-root.sh;
  meta = {
    description = "Print the directory of the vanixiets checkout one is in, also where another repository holds it";
    license = lib.licenses.asl20;
    mainProgram = "vanixiets-root";
  };
}).overrideAttrs
  (
    finalAttrs: old: {
      passthru = (old.passthru or { }) // {
        tests.directories =
          lib.throwIfNot (builtins.pathExists ../../../modules/lib/fleet-convergence.nix)
            "vanixiets-root finds a checkout by modules/lib/fleet-convergence.nix, which is gone; name another file in vanixiets-root.sh"
            runCommand
            "vanixiets-root-directories"
            {
              nativeBuildInputs = [
                finalAttrs.finalPackage
                git
              ];
            }
            ''
              is() {
                [ "$2" = "$3" ] || { echo "$1: got $2, wanted $3" >&2; exit 1; }
              }
              export HOME=$PWD
              here=$(pwd -P)
              mark() { mkdir -p "$1/modules/lib" "$1/deep/er" && touch "$1/modules/lib/fleet-convergence.nix"; }

              git init -q alone && mark alone
              is "at the repository's top" "$(cd alone && vanixiets-root)" "$here/alone"
              is "below it" "$(cd alone/deep/er && vanixiets-root)" "$here/alone"

              git init -q holder && mark holder/platform/vanixiets && mkdir holder/apps
              is "in a directory of another repository" "$(cd holder/platform/vanixiets/deep/er && vanixiets-root)" "$here/holder/platform/vanixiets"
              if (cd holder/apps && vanixiets-root) 2>err; then echo "elsewhere in that repository it succeeds" >&2; exit 1; fi
              grep -q 'no vanixiets here' err

              mark around && git init -q around/clone
              if (cd around/clone && vanixiets-root) 2>/dev/null; then echo "in a repository inside a checkout it succeeds" >&2; exit 1; fi

              mkdir none
              if (cd none && vanixiets-root) 2>/dev/null; then echo "outside a repository it succeeds" >&2; exit 1; fi

              for place in alone alone/deep/er none; do
                (cd "$place" && vanixiets-root --own test) || { echo "--own refuses in $place" >&2; exit 1; }
              done
              for place in holder holder/apps holder/platform/vanixiets holder/platform/vanixiets/deep/er; do
                if (cd "$place" && vanixiets-root --own test) 2>err; then echo "--own passes in $place" >&2; exit 1; fi
                grep -q '^test: refused, nothing was done: ' err
              done
              touch "$out"
            '';
      };
    }
  )
