# checks.x86_64-linux.bun-deps: runs bun-deps over fixture workspaces
# (pkgs/by-name/bun-deps/fixtures) with stub `bun info` and `nix`, real bun
# semver behind them. `holds` prints one row per matched name of a rule with
# allowedVersions; `check-holds` passes a held tree and leaves it unchanged;
# `repin-holds` rewrites each breaking range to the highest stable version the
# hold allows, keeping its operator; `repin-playwright` sets both pins to the
# flake's driver version. Negative controls: `check-holds` fails on a tree that
# breaks two holds and writes nothing, a regex allowedVersions is refused, and
# a hold no published version satisfies fails the repin.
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
    let
      fixtures = ../../pkgs/by-name/bun-deps/fixtures;
      bunDeps = "${self'.packages.bun-deps.passthru.unwrapped}/bin/bun-deps";
      stubBun = pkgs.writeShellScript "bun" ''
        if [ "$1" = info ]; then
          exec cat "$BUN_DEPS_VERSIONS/$2.json"
        fi
        exec ${lib.getExe pkgs.bun} "$@"
      '';
      stubNix = pkgs.writeShellScript "nix" ''
        case "$*" in
          *builtins.currentSystem*) printf x86_64-linux ;;
          *"playwright-web-flake#packages.x86_64-linux.playwright-driver.version"*) printf 1.57.0 ;;
          *) echo "stub nix: unexpected arguments: $*" >&2; exit 1 ;;
        esac
      '';
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        # nixbot: 0 runs, too few to class
        bun-deps = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        bun-deps =
          pkgs.runCommand "bun-deps"
            {
              nativeBuildInputs = [
                pkgs.coreutils
                pkgs.diffutils
                pkgs.gnugrep
              ];
              passthru.meta.description = "bun-deps reads Renovate's holds, checks and re-pins workspace ranges against them, and re-pins playwright";
            }
            ''
              export HOME="$TMPDIR"
              fail() { echo "FAIL: $*" >&2; exit 1; }
              mkdir -p "$TMPDIR/stubs"
              ln -s ${stubBun} "$TMPDIR/stubs/bun"
              ln -s ${stubNix} "$TMPDIR/stubs/nix"
              export BUN_DEPS_VERSIONS=${fixtures}/versions
              run() { PATH="$TMPDIR/stubs:$PATH" ${bunDeps} "$@"; }

              tree() {
                mkdir -p "$1/.github" "$1/packages/docs"
                cp ${fixtures}/renovate.json "$1/.github/renovate.json"
                cp "${fixtures}/$2-root.json" "$1/package.json"
                cp "${fixtures}/$2-docs.json" "$1/packages/docs/package.json"
                chmod -R u+w "$1"
              }
              same() {
                cmp -s "$1/package.json" "${fixtures}/$2-root.json" \
                  && cmp -s "$1/packages/docs/package.json" "${fixtures}/$2-docs.json"
              }

              # holds: rules without allowedVersions or without names give no row
              tree "$TMPDIR/holds" held
              (cd "$TMPDIR/holds" && run holds) >"$TMPDIR/holds.out" || fail "holds exited non-zero"
              printf 'left-pad\t<2\n@scope/*\t^3.0.0\n' | diff -u - "$TMPDIR/holds.out" || fail "holds printed other rows"

              # negative control: two broken holds fail check-holds, nothing written
              tree "$TMPDIR/broken" held
              status=0
              (cd "$TMPDIR/broken" && run check-holds) 2>"$TMPDIR/broken.err" || status=$?
              [ "$status" = 1 ] || fail "check-holds exited $status on a tree breaking two holds"
              grep -qxF 'HOLD VIOLATED: left-pad ^2.1.0 in package.json (dependencies); Renovate allows <2' "$TMPDIR/broken.err" \
                || fail "check-holds did not name left-pad"
              grep -qxF 'HOLD VIOLATED: @scope/thing ~4.1.0 in packages/docs/package.json (devDependencies); Renovate allows ^3.0.0' "$TMPDIR/broken.err" \
                || fail "check-holds did not match @scope/thing through the glob"
              grep -qxF 'ERROR: 2 Renovate version hold(s) violated.' "$TMPDIR/broken.err" || fail "check-holds miscounted"
              ! grep -q '@scope/fine' "$TMPDIR/broken.err" || fail "check-holds flagged a range inside its hold"
              same "$TMPDIR/broken" held || fail "check-holds wrote a package.json"

              # repin-holds: highest stable allowed version, operator kept, bytes as expected
              tree "$TMPDIR/repin" held
              (cd "$TMPDIR/repin" && run repin-holds) 2>"$TMPDIR/repin.err" || fail "repin-holds exited non-zero"
              same "$TMPDIR/repin" repinned || {
                diff -u ${fixtures}/repinned-root.json "$TMPDIR/repin/package.json" >&2
                diff -u ${fixtures}/repinned-docs.json "$TMPDIR/repin/packages/docs/package.json" >&2
                fail "repin-holds wrote other ranges"
              }
              grep -qxF 'Re-pinned 2 held dependency range(s).' "$TMPDIR/repin.err" || fail "repin-holds miscounted"

              # check-holds: the repinned tree passes and is left unchanged
              tree "$TMPDIR/held" repinned
              (cd "$TMPDIR/held" && run check-holds) >"$TMPDIR/held.out" || fail "check-holds failed a held tree"
              grep -qxF 'Renovate version holds honoured.' "$TMPDIR/held.out" || fail "check-holds did not report success"
              same "$TMPDIR/held" repinned || fail "check-holds wrote a package.json"

              # negative control: no published version inside the hold
              tree "$TMPDIR/none" held
              mkdir -p "$TMPDIR/versions"
              echo '["2.0.0", "2.1.0"]' >"$TMPDIR/versions/left-pad.json"
              status=0
              (cd "$TMPDIR/none" && BUN_DEPS_VERSIONS="$TMPDIR/versions" run repin-holds) 2>"$TMPDIR/none.err" || status=$?
              [ "$status" = 1 ] || fail "repin-holds exited $status with no allowed version"
              grep -qxF 'error: no published left-pad version satisfies <2.' "$TMPDIR/none.err" || fail "repin-holds did not name the empty hold"

              # negative control: a regex allowedVersions is refused
              tree "$TMPDIR/regex" held
              printf '{"packageRules": [{"matchPackageNames": ["left-pad"], "allowedVersions": "!/^2\\\\.1\\\\.0$/"}]}\n' \
                >"$TMPDIR/regex/.github/renovate.json"
              status=0
              (cd "$TMPDIR/regex" && run check-holds) 2>"$TMPDIR/regex.err" || status=$?
              [ "$status" = 1 ] || fail "check-holds exited $status on a regex hold"
              grep -q 'left-pad carries a regex allowedVersions' "$TMPDIR/regex.err" || fail "check-holds did not refuse the regex hold"

              # repin-playwright: both pins set to the flake's driver version
              tree "$TMPDIR/playwright" held
              (cd "$TMPDIR/playwright" && run repin-playwright) >"$TMPDIR/playwright.out" || fail "repin-playwright exited non-zero"
              cmp -s "$TMPDIR/playwright/packages/docs/package.json" ${fixtures}/playwright-docs.json || {
                diff -u ${fixtures}/playwright-docs.json "$TMPDIR/playwright/packages/docs/package.json" >&2
                fail "repin-playwright wrote other pins"
              }
              grep -qxF 'Re-pinned playwright + @playwright/test to 1.57.0 in packages/docs/package.json' "$TMPDIR/playwright.out" \
                || fail "repin-playwright did not report the version"

              touch "$out"
            '';
      };
    };
}
