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
    license = lib.licenses.mit;
    mainProgram = "vanixiets-root";
  };
}).overrideAttrs
  (
    finalAttrs: old: {
      passthru = (old.passthru or { }) // {
        tests.directories =
          runCommand "vanixiets-root-directories"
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
              mark() { mkdir -p "$1/modules/lib" "$1/deep/er" && touch "$1/modules/lib/_fleet-source.nix"; }

              git init -q alone && mark alone
              is "at the repository's top" "$(cd alone && vanixiets-root)" "$here/alone"
              is "below it" "$(cd alone/deep/er && vanixiets-root)" "$here/alone"

              git init -q holder && mark holder/platform/vanixiets && mkdir holder/apps
              is "in a directory of another repository" "$(cd holder/platform/vanixiets/deep/er && vanixiets-root)" "$here/holder/platform/vanixiets"
              is "elsewhere in that repository" "$(cd holder/apps && vanixiets-root)" "$here/holder"

              mark around && git init -q around/clone
              is "in a repository inside a checkout" "$(cd around/clone && vanixiets-root)" "$here/around/clone"

              mkdir none
              if (cd none && vanixiets-root) 2>/dev/null; then echo "outside a repository it succeeds" >&2; exit 1; fi
              touch "$out"
            '';
      };
    }
  )
