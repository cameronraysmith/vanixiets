# flake.lib.cacheNixosOrgObligations: every NixOS and darwin host consults
# https://cache.nixos.org and trusts its key. Nix falls back to that cache
# only when nothing sets `substituters`, and lib/caches.nix does, so the
# fleet's access to it must not rest on nixpkgs or nix-darwin appending it a
# second time. The expected key is lib/caches.nix's own entry.
# checks.x86_64-linux.cache-nixos-org-obligations runs the judge over
# fixtures.
{ config, lib, ... }:
let
  url = "https://cache.nixos.org";
  key =
    lib.findFirst (lib.hasPrefix "cache.nixos.org-1:")
      (throw "lib/caches.nix lists no cache.nixos.org-1 key")
      (import ../../lib/caches.nix).publicKeys;

  # A substituter up to any query string, without a trailing slash.
  base = s: lib.removeSuffix "/" (lib.head (lib.splitString "?" s));

  problems =
    { substituters, trustedPublicKeys }:
    lib.optional (!lib.elem url (map base substituters)) "nix.settings.substituters lacks ${url}"
    ++ lib.optional (!lib.elem key trustedPublicKeys) "nix.settings.trusted-public-keys lacks ${key}";
in
{
  flake.lib.cacheNixosOrgObligations = {
    inherit problems;
    failures =
      name: hostConfig:
      map (p: "${name}'s ${p}; without it the host builds nixpkgs from source") (problems {
        inherit (hostConfig.nix.settings) substituters;
        trustedPublicKeys = hostConfig.nix.settings.trusted-public-keys;
      });
  };

  fleetObligations.cacheNixosOrgObligations.failures =
    config.flake.lib.cacheNixosOrgObligations.failures;
}
