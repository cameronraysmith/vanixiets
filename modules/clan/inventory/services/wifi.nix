# Wifi association via clan-core's wifi clanService. A bare `networks.fleet = { }`
# associates unattended at first boot, because upstream defaults autoConnect true.
# The network's SSID and PSK are shared clan vars under the wifi.fleet generator
# (share = true, one credential clan-wide), prompted by `clan vars generate
# pyrite`. The SSID is a var alongside the PSK because the NetworkManager profile
# the service emits is a world-readable store path. Both are repository state
# rather than machine state because the install path is re-runnable and starts by
# blkdiscarding the disk. Every re-install therefore destroys anything kept on
# the machine, and the machine must associate with nothing typed into it. "fleet"
# is this instance's identifier for the network, not the SSID. Members are the
# enrolled NixOS laptops of flake.fleet.hosts; an unenrolled host is left out
# because it cannot decrypt the shared vars at deploy.
{ config, lib, ... }:
{
  flake.clan.inventory.instances.wifi = {
    module = {
      name = "wifi";
      input = "clan-core";
    };
    roles.default.machines =
      lib.genAttrs
        (lib.attrNames (
          lib.filterAttrs (
            _: h: h.class == "nixos" && lib.elem "laptop" h.tags && h.enrolled
          ) config.flake.fleet.hosts
        ))
        (_: {
          settings.networks.fleet = { };
        });
  };

  flake.secretRotation.secrets."vars:wifi.fleet" = {
    origin = "issued";
    place = "wifi";
    procedure = "unrecorded";
    class = "password";
  };
}
