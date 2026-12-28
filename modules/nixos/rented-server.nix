# What every rented server takes whatever its provider: the provider aspects
# import it. It keeps multicast DNS, UDP 5353, which clan-core's recommended
# defaults open on every NixOS host, out of the ports the firewall opens on
# every interface (modules/nixos/README.md, "Rented servers").
{ config, ... }:
let
  closedPorts = config.flake.modules.nixos.closed-ports;
in
{
  flake.modules.nixos.rented-server = {
    imports = [ closedPorts ];
    vanixiets.closedPorts.udp = [ 5353 ];
  };
}
