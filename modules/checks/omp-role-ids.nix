# checks.x86_64-linux.omp-role-ids: omp's MODEL_ROLE_IDS and KIND_ROLE_IDS,
# read in the build from pkgs.llm-agents.omp.src (a fixed-output fetch of
# omp's release tag, so not import-from-derivation), equal the builtinRoles
# and kindRoles of flake.lib.ompModelRouting, so a role a later omp adds
# fails here at the bump rather than taking an unseen catalog default. The
# negative controls run the comparison on a copy with one role added to each
# list and on a missing file, and each must fail. The source does not depend
# on the build system, so the check runs on x86_64-linux only.
{ self, lib, ... }:
let
  routing = self.lib.ompModelRouting;
in
{
  perSystem =
    { pkgs, system, ... }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.omp-role-ids = {
        class = "medium";
        measured = false;
      };
      checks.omp-role-ids =
        pkgs.runCommand "omp-role-ids"
          {
            nativeBuildInputs = [ pkgs.jq ];
            inherit (pkgs.llm-agents.omp) src version;
            expectedAll = builtins.toJSON (lib.sort builtins.lessThan routing.builtinRoles);
            expectedKind = builtins.toJSON (lib.sort builtins.lessThan routing.kindRoles);
            passthru.meta.description = "omp's MODEL_ROLE_IDS and KIND_ROLE_IDS, read from the source omp is built from, equal the roles the model-routing predicate accounts for";
          }
          ''
            # The sorted quoted entries of one `export const NAME: ModelRole[] = [ ... ];`
            # declaration in $1, whether written on one line or many.
            extract() {
              awk -v name="$2" '
                $0 ~ "export const " name ": ModelRole\\[\\] = \\[" { on = 1 }
                on { buf = buf $0 }
                on && /\];/ { exit }
                END { print buf }
              ' "$1" | { grep -o '"[a-z-]*"' || true; } | jq -s -c 'sort'
            }

            # Prints each difference and returns non-zero when the file is
            # missing or either list differs from the predicate's.
            compare() {
              local file=$1 status=0 name actual expected
              if [ ! -f "$file" ]; then
                echo "omp-role-ids: $file is gone; find where omp $version declares MODEL_ROLE_IDS and update this check" >&2
                return 1
              fi
              for name in MODEL_ROLE_IDS KIND_ROLE_IDS; do
                actual=$(extract "$file" "$name")
                if [ "$name" = MODEL_ROLE_IDS ]; then expected=$expectedAll; else expected=$expectedKind; fi
                if [ "$actual" = "[]" ]; then
                  echo "omp-role-ids: no $name declaration in $file" >&2
                  status=1
                elif [ "$actual" != "$expected" ]; then
                  echo "omp-role-ids: omp's $name is $actual; the routing predicate accounts for $expected" >&2
                  echo "  a role omp added needs a row in the role table, a modelRoles entry, and a list unless it is a kind role" >&2
                  status=1
                fi
              done
              return "$status"
            }

            file="$src/packages/coding-agent/src/modes/view-model/overlays/model-browser.ts"
            compare "$file"

            sed -e 's/export const MODEL_ROLE_IDS: ModelRole\[\] = \[/&"added-role",/' \
              -e 's/export const KIND_ROLE_IDS: ModelRole\[\] = \[/&"added-kind",/' \
              "$file" > added.ts
            for mutant in added.ts missing.ts; do
              if compare "$mutant" 2>/dev/null; then
                echo "omp-role-ids: the comparison passed the $mutant mutant" >&2
                exit 1
              fi
            done
            if [ "$(compare added.ts 2>&1 | grep -c 'omp-role-ids: omp')" != 2 ]; then
              echo "omp-role-ids: the added.ts mutant did not fail both lists" >&2
              exit 1
            fi

            touch "$out"
          '';
    };
}
