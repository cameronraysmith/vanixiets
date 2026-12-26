# The two caches of lib/caches.nix the sandbox setup apps
# (modules/apps/sandbox-setup.nix) substitute from, and their keys, in
# lib/caches.nix's order. `hosts` is ordered, the fleet cache first.
{ config, lib, ... }:
let
  caches = config.flake.lib.caches;
  hosts = [
    "cache.scientistexperience.net"
    "cache.nixos.org"
  ];
  pick = prefix: lib.filter (e: lib.any (h: lib.hasPrefix (prefix h) e) hosts);
in
{
  flake.lib.sandboxCaches = {
    inherit hosts;
    substituters = pick (h: "https://${h}") caches.substituters;
    publicKeys = pick (h: "${h}-") caches.publicKeys;
  };
}
