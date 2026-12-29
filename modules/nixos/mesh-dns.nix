# Name service for the mesh zone on each flake.lib.mesh.resolvers member.
#
# dnsmasq answers every flake.lib.meshRecords name with its mesh address,
# listens on the resolver's own mesh address and forwards every other name to
# quad9, since a phone's tincapp makes the resolver its only one while the VPN
# is up. Port 53 is opened on flake.lib.meshInterfaces only.
#
# Under flake.lib.fleet.siteDomain it forwards nothing: every name there without
# a record of its own gets the address of flake.lib.fleet.siteHost. A record
# under that domain wins, because dnsmasq takes the longest domain that
# matches. Once machines have names there, a mistyped one leads to that host
# instead of failing; look at the wildcard again then.
# checks.x86_64-linux.mesh-dns-sites asks a dnsmasq with these settings.
#
# services.dnsmasq runs one instance per host. On a resolver that already runs
# dnsmasq (cinnabar's .zt zone, machines/nixos/cinnabar/zt-dns.nix) this module
# therefore adds its listen address and records to that instance's lists. The
# shared settings are defaults that such a host's own definitions override.
# bind-dynamic lets dnsmasq bind the mesh address once the tincr interface
# carries it.
#
# Each resolver's module is also exported as flake.modules.nixos."mesh-dns/<name>",
# which vmTests.x86_64-linux.tincr-mesh imports on its cinnabar node.
{ config, lib, ... }:
let
  inherit (config.flake.lib)
    fleet
    hosts
    mesh
    meshInterfaces
    meshRecords
    meshWebRecords
    ;

  # The settings that answer names, for `records` and for `webRecords`, those
  # of them that also have a public record.
  answers =
    { records, webRecords }:
    {
      address = map (record: "/${record.name}/${record.address}") records ++ [
        "/${fleet.siteDomain}/${hosts.${fleet.siteHost}.address}"
      ];
      # dnsmasq forwards the A question of a name whose `address` is IPv6 only.
      # A mesh web service's public record would answer it with the address
      # that refuses, and a site's name would leave the mesh.
      local = map (record: "/${record.name}/") webRecords ++ [ "/${fleet.siteDomain}/" ];
    };

  resolverModule =
    name:
    { config, lib, ... }:
    {
      services.dnsmasq = {
        enable = true;
        resolveLocalQueries = lib.mkDefault false;
        settings = {
          "listen-address" = [ hosts.${name}.address ];
          "bind-dynamic" = lib.mkDefault true;
          "no-resolv" = lib.mkDefault true;
          "no-hosts" = lib.mkDefault true;
          server = lib.mkDefault [
            "9.9.9.9"
            "149.112.112.112"
          ];
        }
        // answers {
          records = meshRecords;
          webRecords = meshWebRecords;
        };
      };

      networking.firewall.interfaces = lib.genAttrs (meshInterfaces config) (_: {
        allowedTCPPorts = [ 53 ];
        allowedUDPPorts = [ 53 ];
      });
    };
in
{
  flake.lib.meshDnsAnswers = answers;

  flake.modules.nixos = lib.listToAttrs (
    lib.concatMap (name: [
      (lib.nameValuePair "mesh-dns/${name}" (resolverModule name))
      (lib.nameValuePair "machines/nixos/${name}" {
        imports = [ config.flake.modules.nixos."mesh-dns/${name}" ];
      })
    ]) mesh.resolvers
  );
}
