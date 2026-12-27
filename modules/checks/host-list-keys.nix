# checks.x86_64-linux.host-list-keys: each host list written by hand beside
# the registry names exactly the registry's hosts of its kind:
# - the cloud table names the hosts tagged `cloud`;
# - the observability table names the hosts that run Nix;
# - the ssh logins name every host;
# - the pinned darwin host keys name the enrolled darwin hosts.
#
# Each name maps to whether it is in both the list and the registry, so the
# diff names a missing or extra host. The `_phantom*` entries pin that mapping
# on its three cases. The `_darwinKey*` entries pin the darwin host-key rule on
# a key for a host that is not enrolled, an enrolled host with no key and a
# control.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      mkCheck = self.lib.mkStructuralCheck pkgs;
      inherit (self.lib) hosts;

      inBoth =
        listed: registered:
        lib.genAttrs (lib.unique (listed ++ registered)) (
          name: lib.elem name listed && lib.elem name registered
        );
      allTrue = lib.mapAttrs (_: _: true);
      compare =
        listed: registered:
        let
          actual = inBoth listed registered;
        in
        {
          inherit actual;
          expected = allTrue actual;
        };
      hostsWhere = pred: lib.attrNames (lib.filterAttrs (_: pred) hosts);
      enrolledDarwin =
        records: lib.attrNames (lib.filterAttrs (_: h: h.class == "darwin" && h.enrolled) records);

      lists = {
        cloudMachines = compare (lib.concatMap lib.attrNames (lib.attrValues self.lib.cloudMachines)) (
          hostsWhere (host: host.class != "android" && lib.elem "cloud" host.tags)
        );
        observabilityHosts = compare (lib.attrNames self.lib.observabilityHosts) (
          hostsWhere (host: host.class != "android")
        );
        sshLogins = compare (lib.attrNames self.lib.sshLogins) (lib.attrNames hosts);
        darwinHostKeys = compare (lib.attrNames self.lib.darwinHostKeys) (enrolledDarwin hosts);
      };
      phantoms = {
        _phantomUnlisted = {
          actual = (inBoth [ ] [ "phantom" ]).phantom;
          expected = false;
        };
        _phantomUnregistered = {
          actual = (inBoth [ "phantom" ] [ ]).phantom;
          expected = false;
        };
        _phantomBoth = {
          actual = (inBoth [ "phantom" ] [ "phantom" ]).phantom;
          expected = true;
        };
        # The darwinHostKeys rule over fixture registries: a key pinned for a
        # darwin host that is not enrolled, an enrolled darwin host with no
        # key, and a control in which only the enrolled darwin host is keyed.
        _darwinKeyForUnenrolled = {
          actual =
            (compare [ "reserved" ] (enrolledDarwin {
              reserved = {
                class = "darwin";
                enrolled = false;
              };
            })).actual.reserved;
          expected = false;
        };
        _darwinKeyMissing = {
          actual =
            (compare [ ] (enrolledDarwin {
              mac = {
                class = "darwin";
                enrolled = true;
              };
            })).actual.mac;
          expected = false;
        };
        _darwinKeyControl = {
          actual =
            (compare [ "mac" ] (enrolledDarwin {
              mac = {
                class = "darwin";
                enrolled = true;
              };
              server = {
                class = "nixos";
                enrolled = true;
              };
              phone = {
                class = "android";
                enrolled = false;
              };
            })).actual;
          expected = {
            mac = true;
          };
        };
      };
      cases = lists // phantoms;
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        host-list-keys.class = "small";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        host-list-keys = mkCheck {
          name = "host-list-keys";
          actual = lib.mapAttrs (_: c: c.actual) cases;
          expected = lib.mapAttrs (_: c: c.expected) cases;
        };
      };
    };
}
