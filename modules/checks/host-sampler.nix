# checks.x86_64-linux.host-sampler: host-sampler's sender, reading a fixture
# /proc and /sys, against its receiver on loopback (host-sampler/cases.sh).
# The cases cover:
# - the wire format's values;
# - malformed datagrams, which are dropped;
# - a pause, recorded as a stall;
# - a killed sender, recorded as silence and then as an unclean boot that is
#   posted;
# - a receiver restart, which records nothing twice;
# - a SIGTERM, recorded as a clean end that is not posted.
#
# Two mutants, one counting a clean end as unclean and one accepting any wire
# version, must fail the cases.
{ lib, ... }:
{
  perSystem =
    {
      pkgs,
      self',
      system,
      ...
    }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        host-sampler = {
          class = "medium";
          measured = false;
        };
      };
      checks.host-sampler =
        let
          sampler = lib.getExe self'.packages.host-sampler;
          python = lib.getExe pkgs.python3;
          cases = ./host-sampler/cases.sh;
        in
        pkgs.runCommand "host-sampler" { } ''
          bash ${cases} ${sampler} ${python}
          mutant() {
            sed "$1" ${sampler} > mutant
            if cmp -s ${sampler} mutant; then
              echo "host-sampler: the mutant's substitution matched nothing: $1" >&2
              exit 1
            fi
            chmod +x mutant
            if bash ${cases} "$PWD/mutant" ${python} 2> /dev/null; then
              echo "host-sampler: the mutant passed: $2" >&2
              exit 1
            fi
          }
          mutant 's/"clean" if self.ended else "unclean"/"unclean"/' "a clean end counted as unclean"
          mutant 's/if sample\["v"\] != VERSION:/if False:/' "any wire version accepted"
          touch $out
        '';
    };
}
