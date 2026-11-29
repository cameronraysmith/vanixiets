# checks.x86_64-linux.apm-skills-index: runs apm-skills-index with a stub nix
# that serves a fixture compose output (skill directories Zeta, alpha, beta,
# gamma and a stray file; alpha first-party) and hashes a skill as
# sha256-<name>. Asserts that the index lists the directories in C order and
# hashes exactly the remote ones, that the default mode prints it without
# touching skills.json and that --write writes it. Negative controls: a failing
# build or a failing hash exits non-zero and leaves skills.json as it was, a
# tree without skills.json is refused, and extra or unknown arguments print the
# usage and exit 2.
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
      compose = pkgs.runCommand "apm-skills-index-fixture-compose" { } ''
        mkdir -p $out/.claude/skills/{Zeta,alpha,beta,gamma}
        touch $out/.claude/skills/stray-file
      '';
      stubNix = pkgs.writeShellScriptBin "nix" ''
        case "$*" in
          "build --no-link --print-out-paths .#apm-skills-compose.unindexed")
            [ -z "''${STUB_BUILD_FAIL-}" ] || exit 1
            echo ${compose} ;;
          "eval --json .#apm-skills-compose.firstPartySkills") echo '["alpha"]' ;;
          "hash path ${compose}/.claude/skills/"*)
            [ -z "''${STUB_HASH_FAIL-}" ] || exit 1
            echo "sha256-''${3##*/}" ;;
          *) echo "stub nix: unexpected arguments: $*" >&2; exit 1 ;;
        esac
      '';
      apmSkillsIndex = lib.getExe (self'.packages.apm-skills-index.override { nix = stubNix; });
      expected = pkgs.writeText "apm-skills-index-expected.json" ''
        {
          "names": [
            "Zeta",
            "alpha",
            "beta",
            "gamma"
          ],
          "remote": {
            "Zeta": "sha256-Zeta",
            "beta": "sha256-beta",
            "gamma": "sha256-gamma"
          }
        }
      '';
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        # nixbot: 0 runs, too few to class
        apm-skills-index = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        apm-skills-index =
          pkgs.runCommand "apm-skills-index"
            {
              passthru.meta.description = "apm-skills-index prints and writes the skill index from the compose output and leaves skills.json alone on failure";
            }
            ''
              fail() { echo "FAIL: $*" >&2; exit 1; }
              index=pkgs/by-name/apm-skills-compose/skills.json
              mkdir -p "$TMPDIR/root/pkgs/by-name/apm-skills-compose"
              cd "$TMPDIR/root"
              echo old >"$index"

              # default mode: prints the index, leaves the file alone
              ${apmSkillsIndex} >"$TMPDIR/printed" || fail "print mode exited non-zero"
              cmp "$TMPDIR/printed" ${expected} || fail "printed index differs: $(cat "$TMPDIR/printed")"
              [ "$(cat "$index")" = old ] || fail "print mode changed skills.json"

              # negative controls: a failing build or hash leaves the file alone
              for var in STUB_BUILD_FAIL STUB_HASH_FAIL; do
                if env "$var=1" ${apmSkillsIndex} --write; then
                  fail "--write succeeded with $var"
                fi
                [ "$(cat "$index")" = old ] || fail "--write changed skills.json with $var"
              done

              # --write: writes the index and reports the counts
              ${apmSkillsIndex} --write >"$TMPDIR/stdout" || fail "--write exited non-zero"
              cmp "$index" ${expected} || fail "written index differs: $(cat "$index")"
              grep -qx "wrote $index (4 skills, 3 remote hashes)" "$TMPDIR/stdout" \
                || fail "unexpected report: $(cat "$TMPDIR/stdout")"

              # negative control: refused where there is no skills.json
              mkdir "$TMPDIR/elsewhere"
              if (cd "$TMPDIR/elsewhere" && ${apmSkillsIndex} 2>"$TMPDIR/err"); then
                fail "ran outside the repository root"
              fi
              grep -q 'run from the repository root' "$TMPDIR/err" || fail "did not name the repository root"

              # usage: extra or unknown arguments exit 2
              for args in "--check" "--write extra" "extra"; do
                status=0
                ${apmSkillsIndex} $args 2>"$TMPDIR/err" || status=$?
                [ "$status" = 2 ] || fail "'apm-skills-index $args' exited $status, not 2"
                grep -q 'usage: apm-skills-index \[--write\]' "$TMPDIR/err" || fail "'apm-skills-index $args' did not print the usage"
              done

              touch "$out"
            '';
      };
    };
}
