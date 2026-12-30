# Firewall interface keys of the private network on a NixOS host.
{ config, ... }:
let
  inherit (config.flake.lib) mesh;
in
{
  flake.lib.meshInterfaces = [ mesh.interface.nixos ];
}
