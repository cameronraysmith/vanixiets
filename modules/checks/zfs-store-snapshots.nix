# checks.x86_64-linux.zfs-store-snapshots: the judge of
# flake.lib.zfsStoreSnapshots (modules/lib/zfs-boot-invariants.nix) accepts a
# host whose disko declaration excludes the Nix store's dataset from automatic
# snapshots, with or without a boot unit that sets the same. It finds one
# problem in each mutant: the property undeclared, with and without the table
# entry, or true, and the entry's unit missing, setting another value or
# setting another dataset.
#
# Per-host facts are asserted by modules/checks/machines.nix on every
# nixos-<host> check. No host is evaluated here; the fixtures are literals, so
# the check runs on x86_64-linux only.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      property = "com.sun:auto-snapshot";
      zpoolsWith = options: {
        tank.datasets = {
          "root/home" = {
            mountpoint = "/home";
            options.mountpoint = "/home";
          };
          "root/nix" = {
            mountpoint = "/nix";
            options = {
              mountpoint = "/nix";
            }
            // options;
          };
        };
      };
      excluded = zpoolsWith { ${property} = "false"; };
      undeclared = zpoolsWith { };
      snapshotted = zpoolsWith { ${property} = "true"; };
      entry = {
        unit = "store-noautosnap";
        dataset = "tank/root/nix";
        inherit property;
        value = "false";
        when = null;
      };
      unitSetting = argument: {
        store-noautosnap.serviceConfig.ExecStart = "/z/bin/zfs set ${argument}";
      };
      enforced = {
        invariants = [ entry ];
        zpools = excluded;
        services = unitSetting "${property}=false tank/root/nix";
      };
      declaredOnly = {
        invariants = [ ];
        zpools = excluded;
        services = { };
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        zfs-store-snapshots.class = "small";
      };
      checks.zfs-store-snapshots = self.lib.mkJudgeCheck pkgs {
        name = "zfs-store-snapshots";
        judge = case: self.lib.zfsStoreSnapshots.problems (removeAttrs case [ "problems" ]);
        cases = {
          enforcedAccepted = enforced // {
            problems = 0;
          };
          declaredOnlyAccepted = declaredOnly // {
            problems = 0;
          };
          undeclared = declaredOnly // {
            zpools = undeclared;
            problems = 1;
          };
          declaredTrue = declaredOnly // {
            zpools = snapshotted;
            problems = 1;
          };
          enforcedUndeclared = enforced // {
            zpools = undeclared;
            problems = 1;
          };
          unitMissing = enforced // {
            services = { };
            problems = 1;
          };
          unitOtherValue = enforced // {
            services = unitSetting "${property}=true tank/root/nix";
            problems = 1;
          };
          unitOtherDataset = enforced // {
            services = unitSetting "${property}=false tank/root/home";
            problems = 1;
          };
        };
      };
    };
}
