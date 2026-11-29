# checks.x86_64-linux.renovate-preview-summary: `renovate-preview summary` prints,
# for the Renovate JSON log ./renovate-preview-summary/renovate.jsonl, exactly
# ./renovate-preview-summary/expected.txt: managers in log order, skipped
# dependencies left out, jq's `//` fallbacks and @tsv escapes in the fields.
# Negative control: a log whose only record lists skipped dependencies must fail
# with the no-record error.
#
# One system: the table does not depend on the platform.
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
      fixtures = ./renovate-preview-summary;
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        # nixbot: 0 runs, too few to class
        renovate-preview-summary = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        renovate-preview-summary =
          pkgs.runCommand "renovate-preview-summary"
            {
              nativeBuildInputs = [ self'.packages.renovate-preview.unwrapped ];
              passthru.meta.description = "renovate-preview prints the summary table of a Renovate JSON log";
            }
            ''
              renovate-preview summary ${fixtures}/renovate.jsonl > table.txt
              if ! diff -u ${fixtures}/expected.txt table.txt; then
                echo "FAIL: the summary of renovate.jsonl differs from expected.txt" >&2
                exit 1
              fi
              if renovate-preview summary ${fixtures}/no-record.jsonl > /dev/null 2> no-record.err; then
                echo "FAIL: a log with no unskipped dependency produced a table" >&2
                exit 1
              fi
              if ! grep -q "renovate produced no 'packageFiles with updates' record" no-record.err; then
                echo "FAIL: a log with no unskipped dependency failed without the no-record error:" >&2
                cat no-record.err >&2
                exit 1
              fi
              touch "$out"
            '';
      };
    };
}
