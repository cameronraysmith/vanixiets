# SSH over iroh (dumbpipe) to the fleet's bare-metal NixOS hosts, their recovery
# path independent of the mesh. A bare-metal host such as pyrite sits behind
# address-translating routers and runs VM tests and remote builds unattended, so it
# needs a way in when the overlay network is down. With its own QUIC hole punching
# and relays, iroh is a failure domain separate from the mesh. Servers are the
# enrolled NixOS hosts of flake.fleet.hosts with no cloud server (a cloud host has
# its provider's console), and an unenrolled host is left out because it cannot
# decrypt its iroh identity at deploy.
#
# The service has only a server role (NixOS): a dumbpipe listener forwarding to
# 127.0.0.1:22, with an iroh identity in the vars generator `p2p-ssh-iroh-iroh`
# whose public `ticket` file is the address. The client is the clan CLI on stibnite
# itself: it resolves dumbpipe through nix and reads the ticket from this repository,
# so stibnite needs no inventory role. Each server keeps its inventory targetHost,
# which clan prefers over every network, so iroh is used only through the explicit
# break-glass invocation in the operations runbook
# (packages/docs/src/content/docs/development/operations/break-glass-recovery.md).
{ config, lib, ... }:
{
  flake.clan.inventory.instances.iroh = {
    module = {
      name = "p2p-ssh-iroh";
      input = "clan-core";
    };
    roles.server.machines = lib.genAttrs (lib.attrNames (
      lib.filterAttrs (_: h: h.class == "nixos" && h.cloud == null && h.enrolled) config.flake.fleet.hosts
    )) (_: { });
  };

  flake.secretRotation.secrets."vars:p2p-ssh-iroh-iroh" = {
    origin = "generated";
    place = "clan";
    procedure = "unrecorded";
    class = "host-identity";
  };
}
