# checks.x86_64-linux.wifi-link-watchdog: pyrite's wifi-link-watchdog run against
# stub ip, arping, ping and nmcli first on PATH (wifi-link-watchdog/cases.sh): a
# gateway that answers, two unanswered probes, Wi-Fi off, the interface
# disconnected and no default route leave the link alone; a third unanswered probe
# reconnects it once, logging the BSSID and the count, falling back to toggling the
# radio when the reconnect does not restore the gateway. A mutant with its threshold
# at 1 must fail the two-failures case. One system: bash under stubs is the same on
# every system.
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
        # nixbot: no runs yet, too few to class
        wifi-link-watchdog = {
          class = "medium";
          measured = false;
        };
      };
      checks.wifi-link-watchdog =
        let
          watchdog = lib.getExe self'.packages.wifi-link-watchdog;
        in
        pkgs.runCommand "wifi-link-watchdog" { } ''
          sed 's/^threshold=3$/threshold=1/' ${watchdog} > mutant
          if cmp -s ${watchdog} mutant; then
            echo "wifi-link-watchdog: the mutant's substitution matched nothing" >&2
            exit 1
          fi
          chmod +x mutant
          bash ${./wifi-link-watchdog/cases.sh} ${watchdog} "$PWD/mutant"
          touch $out
        '';
    };
}
