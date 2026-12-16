# A ceiling on the ZFS ARC, for a host that sets one. The ARC is charged to
# no cgroup, so no memory bound covers it, and its default ceiling is nearly
# all of RAM. One number renders both places the ceiling is written: the
# zfs.zfs_arc_max kernel parameter, read when the module loads at boot, and
# a tmpfiles `w` line on /sys/module/zfs/parameters/zfs_arc_max, which
# systemd-tmpfiles-resetup applies at a switch, so a change needs no reboot.
{ config, ... }:
let
  inherit (config.flake.lib) hosts;
in
{
  flake.modules.nixos.base-zfs-arc-max =
    { config, lib, ... }:
    let
      gib = config.vanixiets.zfs.arcMaxGiB;
      bytes = toString (gib * 1024 * 1024 * 1024);
      memoryGiB = hosts.${config.networking.hostName}.memoryGiB or null;
    in
    {
      options.vanixiets.zfs.arcMaxGiB = lib.mkOption {
        type = lib.types.nullOr lib.types.ints.positive;
        default = null;
        description = "The ZFS ARC's ceiling in GiB, or null for the ZFS default.";
      };

      config = lib.mkIf (gib != null) {
        boot.kernelParams = [ "zfs.zfs_arc_max=${bytes}" ];
        systemd.tmpfiles.settings.zfs-arc-max."/sys/module/zfs/parameters/zfs_arc_max".w.argument = bytes;
        assertions = [
          {
            assertion = config.boot.supportedFilesystems.zfs or false;
            message = "vanixiets.zfs.arcMaxGiB is set on a host without ZFS";
          }
          {
            assertion = builtins.isInt memoryGiB && gib < memoryGiB;
            message = "vanixiets.zfs.arcMaxGiB = ${toString gib} must be below the host's registry memoryGiB, which is ${builtins.toJSON memoryGiB}";
          }
        ];
      };
    };
}
