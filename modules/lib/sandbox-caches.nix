# The two caches of lib/caches.nix a sandbox setup substitutes from, and
# their keys, in lib/caches.nix's order: the setup apps
# (modules/apps/sandbox-setup.nix) and the sandbox-pointer effect's dry run
# (modules/effects/vanixiets/sandbox-pointer.nix) ask the same caches.
# `hosts` is ordered, the fleet cache first.
{ lib, ... }:
let
  caches = import ../../lib/caches.nix;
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
