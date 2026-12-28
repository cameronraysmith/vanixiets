# ZeroTier's control port, TCP 9993, is not among the ports the firewall
# opens. The machine itself reaches it, and so does an interface the host
# trusts wholly, which is pyrite's container bridge. clan-core's service opens
# 9993 for TCP and UDP; members reach each other over UDP, and zerotier-cli,
# the controller's start scripts and the metrics scrape use loopback. The
# topologyPorts fleet obligation holds the result on every declared host.
{ config, ... }:
let
  closedPorts = config.flake.modules.nixos.closed-ports;
in
{
  flake.modules.nixos.zerotier-control-port = {
    imports = [ closedPorts ];
    vanixiets.closedPorts.tcp = [ 9993 ];
  };
}
