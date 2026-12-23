# checks.x86_64-linux.topology-ports: the judge of flake.lib.topologyPorts
# (modules/lib/topology-ports.nix) accepts a record equal to the firewall
# and finds one problem in each fixture that differs by one port, range or
# unit, in either direction. The fixtures are literals; the machine checks
# judge the declared hosts.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      inherit (self.lib) topologyPorts;
      opened = {
        tcp = [
          22
          443
        ];
        udp = [ 655 ];
        udpRanges = [
          {
            from = 50000;
            to = 51000;
          }
        ];
      };
      firewall = {
        allowedTCPPorts = opened.tcp;
        allowedUDPPorts = opened.udp;
        allowedTCPPortRanges = [ ];
        allowedUDPPortRanges = opened.udpRanges;
      };
      equal = {
        inherit opened firewall;
        rented = true;
        declaredServices = [ "web" ];
        notStarted.seed = [ "seed-node" ];
        startedUnits = [ ];
        problems = 0;
      };
      cases = {
        inherit equal;
        udpOpenedNotDeclared = lib.recursiveUpdate equal {
          firewall.allowedUDPPorts = [
            655
            5353
          ];
          problems = 1;
        };
        tcpDeclaredNotOpened = lib.recursiveUpdate equal {
          opened.tcp = [
            22
            443
            7881
          ];
          problems = 1;
        };
        udpRangeOpenedNotDeclared = lib.recursiveUpdate equal {
          opened.udpRanges = [ ];
          problems = 1;
        };
        tcpRangeOpened = lib.recursiveUpdate equal {
          firewall.allowedTCPPortRanges = [
            {
              from = 8000;
              to = 8010;
            }
          ];
          problems = 1;
        };
        notStartedUnitStarted = lib.recursiveUpdate equal {
          startedUnits = [ "seed-node" ];
          problems = 1;
        };
        notStartedAlsoDeclared = lib.recursiveUpdate equal {
          declaredServices = [
            "web"
            "seed"
          ];
          problems = 1;
        };
        rentedWithoutRecord = lib.recursiveUpdate equal {
          opened = null;
          problems = 1;
        };
        unrentedWithoutRecord = lib.recursiveUpdate equal {
          opened = null;
          rented = false;
          problems = 0;
        };
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.topology-ports = {
        class = "medium";
        measured = false;
      };
      checks.topology-ports = self.lib.mkJudgeCheck pkgs {
        name = "topology-ports";
        judge =
          case:
          topologyPorts.problems {
            name = "fixture";
            inherit (case)
              opened
              rented
              firewall
              declaredServices
              notStarted
              startedUnits
              ;
          };
        inherit cases;
      };
    };
}
