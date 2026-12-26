{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    {
      testSizes.checks =
        {
          x86_64-linux = {
            gitleaks.class = "small";
          };
          aarch64-darwin = {
            gitleaks.class = "small";
          };
        }
        .${system} or { };
      checks.gitleaks =
        pkgs.runCommand "gitleaks-check"
          {
            nativeBuildInputs = [ pkgs.python3 ];
            VANIXIETS_GITLEAKS = lib.getExe pkgs.gitleaks;
            VANIXIETS_GITLEAKS_DEFAULTS = "${pkgs.gitleaks.src}/config/gitleaks.toml";
            src = self;
          }
          ''
            scan() {
              python3 $src/pkgs/by-name/vanixiets-publish/secret_scan.py --tree "$1"
            }

            # Canary: with the repo config the scan must report a fake GitHub
            # token in a plain file, in one named like an archive and across
            # gitleaks' own cut of a long line. The token is assembled here so
            # it never exists in the tree being scanned below.
            mkdir canary
            cp $src/.gitleaks.toml canary/
            token=$(printf '%s%s' 'ghp_' 'Zq7Xw3Rt9Lk2Mn5Bv8Cx1Jh4Gf6Ds0Pa3Yu7E')
            echo "token = \"$token\"" | tee canary/canary.txt > canary/x.browser.ts
            printf '%0124980d %s %0200000d' 0 "$token" 0 > canary/long.json
            rc=0
            scan canary 2> canary.log || rc=$?
            for file in canary.txt x.browser.ts long.json; do
              if [ "$rc" != 1 ] || ! grep -qxF "SECRET_FOUND $file:1: github-pat" canary.log; then
                cat canary.log >&2
                echo "gitleaks canary: expected exit 1 and a finding in $file with .gitleaks.toml, got exit $rc" >&2
                exit 1
              fi
            done

            scan $src
            touch $out
          '';
    };
}
