# Podman for magnetite: the container engine of its Omnigent workers
# (modules/lib/fleet-workers.nix), which omnigent-host.nix requires.
{
  ...
}:
{
  flake.modules.nixos.podman =
    { pkgs, ... }:
    {
      virtualisation.podman = {
        enable = true;
        extraPackages = [ pkgs.zfs ];
      };

      # The system podman stores on the ZFS dataset disko.nix declares. The
      # workers' podman reads the common storage.conf and keeps its defaults,
      # so the driver is not set there.
      virtualisation.containers.storage.rootful.settings = {
        storage.driver = "zfs";
        storage.graphroot = "/var/lib/containers/storage";
        storage.runroot = "/run/containers/storage";
        storage.options.zfs.fsname = "zroot/root/podman";
      };

      # DNS configuration for podman (systemd-resolved compatibility)
      virtualisation.containers.containersConf.settings = {
        containers.dns_servers = [
          "8.8.8.8"
          "8.8.4.4"
        ];
      };
    };
}
