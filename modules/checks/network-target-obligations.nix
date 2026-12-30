# checks.x86_64-linux.network-target-obligations: the judge of
# flake.lib.networkTargetObligations (modules/lib/network-targets.nix)
# accepts a machine whose every network export logs in as its login user, or
# leaves the user unset for root. It finds exactly one problem in each
# mutant: a darwin peer exported without a user (F36: clan logs in as root), a
# peer exported with another user, and a NixOS peer exported with a non-root
# user. Its targetProblems accepts a machine whose clan targetHost is
# flake.lib.hosts.<name>.targetHost and finds one problem each for a darwin
# machine with another targetHost or with an inventory deploy.targetHost
# (F83).
#
# Per-host facts are asserted by modules/checks/machines.nix on every
# nixos-<host> and darwin-<host> check against the flake's real exports. No
# host is evaluated here; the fixtures are literals, so the check runs on
# x86_64-linux only.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      o = self.lib.networkTargetObligations;
      darwin = peers: {
        deployUser = "cameron";
        inherit peers;
      };
      nixos = peers: {
        deployUser = "root";
        inherit peers;
      };
      cases = {
        darwinAccepted =
          darwin {
            "tincr:vanixiets".user = "cameron";
          }
          // {
            problems = 0;
          };
        nixosUnsetAccepted =
          nixos {
            "tincr:vanixiets".user = null;
            "clan-core/tor:tor".user = null;
          }
          // {
            problems = 0;
          };
        darwinUserUnset = darwin { "tincr:vanixiets".user = null; } // {
          problems = 1;
        };
        darwinOtherUser =
          darwin {
            "tincr:vanixiets".user = "cameron";
            "clan-core/tor:tor".user = "crs58";
          }
          // {
            problems = 1;
          };
        nixosNonRoot = nixos { "tincr:vanixiets".user = "cameron"; } // {
          problems = 1;
        };
      };
      # targetProblems: the deploy address has one source (F83).
      target = {
        name = "m";
        class = "darwin";
        targetHost = "cameron@m.example";
        configTargetHost = "cameron@m.example";
        inventoryTargetHost = null;
      };
      # The target cases carry their own judge; the export cases use the
      # default one.
      targetCases =
        lib.mapAttrs
          (
            _: case:
            case
            // {
              judge =
                c:
                o.targetProblems (
                  removeAttrs c [
                    "problems"
                    "judge"
                  ]
                );
            }
          )
          {
            darwinFromHosts = target // {
              problems = 0;
            };
            nixosInventoryFromHosts = target // {
              class = "nixos";
              targetHost = "root@m.example";
              configTargetHost = "root@m.example";
              inventoryTargetHost = "root@m.example";
              problems = 0;
            };
            darwinLiteralElsewhere = target // {
              configTargetHost = "cameron@m.vanixiets.internal";
              problems = 1;
            };
            darwinInventoryTarget = target // {
              inventoryTargetHost = "cameron@m.example";
              problems = 1;
            };
          };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        network-target-obligations.class = "small";
      };
      checks.network-target-obligations = self.lib.mkJudgeCheck pkgs {
        name = "network-target-obligations";
        judge =
          case:
          o.problems {
            name = "m";
            inherit (case) deployUser peers;
          };
        cases = cases // targetCases;
      };
    };
}
