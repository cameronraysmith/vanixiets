# checks.x86_64-linux.docs-diagrams: runs `docs-diagrams build` over a fixture
# tree holding one typst diagram and the two fleet map views, and asserts that
# each comes out as an svgo-optimized SVG under public/diagrams/ (d2 writes an
# XML declaration, svgo's default preset removes it, so a d2 view that starts
# with <svg passed through svgo) with D2's labels kept as <text>. Negative
# controls: a missing view fails the build, a tree without packages/docs/diagrams
# is refused, and a missing or unknown subcommand prints the usage and exits 2.
# `topology` evaluates the flake, which a sandbox cannot, and writes the strings
# that fleet-topology-fresh compares; only its refusal outside the root is run.
#
# One system: the derivation does not depend on the platform.
{ lib, ... }:
{
  perSystem =
    {
      self',
      pkgs,
      system,
      ...
    }:
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        # nixbot: 0 runs, too few to class
        docs-diagrams = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        docs-diagrams =
          pkgs.runCommand "docs-diagrams"
            {
              nativeBuildInputs = [ self'.packages.docs-diagrams ];
              passthru.meta.description = "docs-diagrams build renders typst and d2 sources to svgo-optimized SVGs and refuses incomplete input";
            }
            ''
              export HOME="$TMPDIR"
              fail() { echo "FAIL: $*" >&2; exit 1; }

              fixture() {
                mkdir -p "$1/packages/docs/diagrams/topology" "$1/packages/docs/public/diagrams"
                printf '#set page(width: 2cm, height: 2cm)\n#rect(width: 1cm, height: 1cm)\n' \
                  >"$1/packages/docs/diagrams/square.typ"
                echo 'note: not a diagram' >"$1/packages/docs/diagrams/README.txt"
                echo 'alpha -> beta' >"$1/packages/docs/diagrams/topology/fleet.d2"
                echo 'gamma -> delta' >"$1/packages/docs/diagrams/topology/network.d2"
              }

              # build: every source rendered and optimized
              fixture "$TMPDIR/ok"
              (cd "$TMPDIR/ok" && docs-diagrams build) || fail "build exited non-zero on a complete tree"
              svgs="$TMPDIR/ok/packages/docs/public/diagrams"
              [ "$(cd "$svgs" && ls)" = "$(printf 'square.svg\ntopology-fleet.svg\ntopology-network.svg')" ] \
                || fail "unexpected outputs: $(cd "$svgs" && ls | tr '\n' ' ')"
              for svg in square topology-fleet topology-network; do
                head -c 4 "$svgs/$svg.svg" | grep -qx '<svg' || fail "$svg.svg does not start with <svg (svgo did not run)"
              done
              grep -q '<text' "$svgs/topology-fleet.svg" || fail "topology-fleet.svg lost its <text> labels"
              grep -q 'alpha' "$svgs/topology-fleet.svg" || fail "topology-fleet.svg is not fleet.d2"
              grep -q 'gamma' "$svgs/topology-network.svg" || fail "topology-network.svg is not network.d2"

              # negative control: a missing view fails the build
              fixture "$TMPDIR/noview"
              rm "$TMPDIR/noview/packages/docs/diagrams/topology/network.d2"
              if (cd "$TMPDIR/noview" && docs-diagrams build); then
                fail "build succeeded without topology/network.d2"
              fi

              # negative control: refused outside the repository root
              mkdir "$TMPDIR/elsewhere"
              for sub in build topology; do
                if (cd "$TMPDIR/elsewhere" && docs-diagrams "$sub" 2>"$TMPDIR/err"); then
                  fail "$sub ran outside the repository root"
                fi
                grep -q 'run from the repository root' "$TMPDIR/err" || fail "$sub did not name the repository root"
              done

              # usage: missing or unknown subcommand exits 2 and names both
              for args in "" "render" "build extra"; do
                status=0
                docs-diagrams $args 2>"$TMPDIR/err" || status=$?
                [ "$status" = 2 ] || fail "'docs-diagrams $args' exited $status, not 2"
                grep -q 'docs-diagrams build' "$TMPDIR/err" && grep -q 'docs-diagrams topology' "$TMPDIR/err" \
                  || fail "'docs-diagrams $args' did not print the usage"
              done

              touch "$out"
            '';
      };
    };
}
