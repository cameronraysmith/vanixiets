# checks.x86_64-linux.justfile-reference-fresh: the committed recipe reference
# (packages/docs/src/content/docs/reference/justfile-recipes.md) equals what the
# justfile-reference package generates from the tracked justfile tree, printing
# the difference when it does not. Fix: `just docs reference`, review the diff,
# commit it.
#
# One system: the page does not depend on the platform.
{ lib, ... }:
{
  perSystem =
    {
      self',
      pkgs,
      system,
      ...
    }:
    let
      page = "packages/docs/src/content/docs/reference/justfile-recipes.md";
      source = lib.fileset.toSource {
        root = ../..;
        fileset = lib.fileset.unions [
          ../../justfile
          ../../justfiles
          ../../packages/docs/src/content/docs/reference/justfile-recipes.md
        ];
      };
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        # nixbot: 0 runs, too few to class
        justfile-reference-fresh = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        justfile-reference-fresh =
          pkgs.runCommand "justfile-reference-fresh"
            {
              nativeBuildInputs = [ self'.packages.justfile-reference ];
              passthru.meta.description = "The committed justfile recipe reference equals the page generated from the justfile";
            }
            ''
              cd ${source}
              justfile-reference > "$TMPDIR/generated.md"
              if ! diff -u --label "committed ${page}" --label "generated ${page}" ${page} "$TMPDIR/generated.md"; then
                echo "FAIL: ${page} differs from the generated page; run just docs reference" >&2
                exit 1
              fi
              touch "$out"
            '';
      };
    };
}
