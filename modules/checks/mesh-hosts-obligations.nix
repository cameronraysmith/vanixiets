# checks.x86_64-linux.mesh-hosts-obligations: the judge of
# flake.lib.meshHostsObligations (modules/system/mesh-hosts.nix) accepts
# hosts entries that map every mesh name to exactly the records' addresses, and
# ignores names outside the fleet's domains and the host's own name. It
# finds exactly one problem in each mutant: a second address for a name
# (the conflicting-address case), a missing name, a moved address, a stray
# name, and a site's name and the bare site domain, which only the resolvers
# answer.
#
# Per-host facts are asserted by modules/checks/machines.nix on every
# nixos-<host> and darwin-<host> check, which already evaluates the
# configuration; nixbot evaluates checks.aarch64-darwin on every pull request,
# so a darwin failure is an evaluation error there whether or not a Mac is
# awake. No host is evaluated
# here; the fixtures are literals, so the check runs on x86_64-linux only.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      o = self.lib.meshHostsObligations;
      inherit (self.lib.fleet) domains siteDomain;
      # Another of the fleet's domains than the site domain.
      domain = lib.head (lib.remove siteDomain domains);
      a = "a.${domain}";
      svc = "svc.${domain}";
      b = "b.${domain}";
      siteRecord = "a.${siteDomain}";
      records = [
        {
          name = a;
          address = "fd09::1";
        }
        {
          name = svc;
          address = "fd09::1";
        }
        {
          name = siteRecord;
          address = "fd09::1";
        }
        {
          name = b;
          address = "fd09::2";
        }
      ];
      exact = {
        "fd09::1" = [
          a
          svc
          siteRecord
        ];
        "fd09::2" = [ b ];
      };
      cases = {
        accepted = {
          hosts = exact // {
            "127.0.0.1" = [
              "localhost"
              "not${siteDomain}"
            ];
          };
          problems = 0;
        };
        ownNameExempt = {
          hosts = exact // {
            "127.0.0.2" = [ b ];
          };
          own = b;
          problems = 0;
        };
        conflictingAddress = {
          hosts = exact // {
            "fd00::9" = [ a ];
          };
          problems = 1;
        };
        nameMissing = {
          hosts = removeAttrs exact [ "fd09::2" ];
          problems = 1;
        };
        addressMoved = {
          hosts = removeAttrs exact [ "fd09::2" ] // {
            "fd09::3" = [ b ];
          };
          problems = 1;
        };
        strayName = {
          hosts = exact // {
            "fd09::4" = [ "ghost.${domain}" ];
          };
          problems = 1;
        };
        siteName = {
          hosts = exact // {
            "fd09::4" = [ "app.${siteDomain}" ];
          };
          problems = 1;
        };
        bareSiteDomain = {
          hosts = exact // {
            "fd09::4" = [ siteDomain ];
          };
          problems = 1;
        };
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        mesh-hosts-obligations.class = "small";
      };
      checks.mesh-hosts-obligations = self.lib.mkJudgeCheck pkgs {
        name = "mesh-hosts-obligations";
        judge =
          case:
          o.mismatches {
            inherit records;
            inherit (case) hosts;
            own = case.own or null;
          };
        inherit cases;
      };
    };
}
