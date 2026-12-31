# The fleet's tailnet, beside the tincr mesh: headscale on cinnabar, and as
# members every enrolled host that runs. A cloud machine without a server is
# left out until it has one.
{ config, lib, ... }:
let
  inherit (config.flake.lib) hosts mesh;
  runs = host: host.enrolled && (host.cloud == null || host.cloud.enabled);
in
{
  # The server role's settings as plain data;
  # vmTests.x86_64-linux.headscale reads them too.
  flake.lib.tailnet = {
    hostName = "headscale.scientistexperience.net";
    listenAddress = hosts.cinnabar.publicIPv4;
    # Beside the organization's domain, not under it: cinnabar answers every
    # name under that one with its own address.
    baseDomain = "sciexp-tailnet.internal";
    # Under a prefix of its own, so that no mesh route covers it. The word
    # gives the address, so it stays whatever the zones are called.
    serviceAddress = mesh.addressOf "sciexp-tailnet" "services";
    admitted = [
      "matrix"
      "ntfy"
    ];
    operators = [ "cameron" ];
    # The way in when the mesh fails; modules/home/core/ssh.nix has ssh reach
    # each by its name under `baseDomain`.
    sshTargets = [
      "cinnabar"
      "magnetite"
      "pyrite"
    ];
  };

  flake.clan.inventory.instances.tailnet = {
    module = {
      name = "headscale";
      input = "self";
    };
    roles.server.machines.cinnabar.settings = config.flake.lib.tailnet;
    roles.peer.machines = lib.mapAttrs (_: _: { }) (lib.filterAttrs (_: runs) hosts);
  };
}
