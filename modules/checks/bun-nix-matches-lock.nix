# checks.x86_64-linux.bun-nix-matches-lock: the committed bun.nix equals what
# the regenerate-bun-nix app produces from the committed bun.lock (bun2nix,
# then the nixfmt treefmt applies to *.nix), printing the difference when it
# does not. A merge can splice two regenerations into a bun.nix no bun.lock
# generates. Fix: `nix run .#regenerate-bun-nix`, review the diff, commit it.
#
# One system: the generated file does not depend on the platform.
{ lib, ... }:
{
  perSystem =
    {
      config,
      inputs',
      pkgs,
      system,
      ...
    }:
    let
      committed = lib.fileset.toSource {
        root = ../..;
        fileset = lib.fileset.unions [
          ../../bun.lock
          ../../bun.nix
        ];
      };
      nixfmt = config.treefmt.settings.formatter.nixfmt;
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        # nixbot: 0 runs, too few to class
        bun-nix-matches-lock = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        bun-nix-matches-lock =
          pkgs.runCommand "bun-nix-matches-lock"
            {
              nativeBuildInputs = [
                inputs'.bun2nix.packages.default
                pkgs.diffutils
              ];
              passthru.meta.description = "The committed bun.nix equals what bun2nix and nixfmt generate from the committed bun.lock";
            }
            ''
              export HOME="$TMPDIR"
              bun2nix --lock-file ${committed}/bun.lock --output-file "$TMPDIR/bun.nix"
              ${lib.escapeShellArgs ([ nixfmt.command ] ++ nixfmt.options)} "$TMPDIR/bun.nix"
              if ! cmp -s ${committed}/bun.nix "$TMPDIR/bun.nix"; then
                diff -u --label "committed bun.nix" --label "generated bun.nix" \
                  ${committed}/bun.nix "$TMPDIR/bun.nix" | head -n 60 >&2 || true
                echo "FAIL: bun.nix differs from what bun.lock generates; run nix run .#regenerate-bun-nix and commit the result" >&2
                exit 1
              fi
              touch "$out"
            '';
      };
    };
}
