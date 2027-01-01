# Name service for the mesh zone on each flake.lib.mesh.resolvers member.
#
# dnsmasq answers every flake.lib.meshRecords name with its mesh address,
# listens on the resolver's own mesh address and forwards every other name to
# quad9, since a phone's tincapp makes the resolver its only one while the VPN
# is up. Port 53 is opened on flake.lib.meshInterfaces only.
#
# Under flake.lib.fleet.siteDomain it forwards nothing: every name there without
# a record of its own gets the address of flake.lib.fleet.siteHost. The records
# of the members and services under that domain win, because dnsmasq takes the
# longest domain that matches. A mistyped machine name there leads to that host
# instead of failing.
#
# A name of flake.lib.exactRecords gets its address alone: its mail records and
# every name below it still come from quad9.
# checks.x86_64-linux.mesh-dns-sites asks a dnsmasq with these settings.
#
# bind-dynamic lets dnsmasq bind the mesh address once the tincr interface
# carries it.
#
# Each resolver's module is also exported as flake.modules.nixos."mesh-dns/<name>",
# which vmTests.x86_64-linux.tincr-mesh imports on its cinnabar node.
{ config, lib, ... }:
let
  inherit (config.flake.lib)
    exactRecords
    fleet
    hosts
    mesh
    meshInterfaces
    meshRecords
    meshWebRecords
    ;

  # The settings that answer names, for `records` and for `webRecords`, those
  # of them that also have a public record, and for `exactRecords`.
  answers =
    {
      records,
      webRecords,
      exactRecords,
    }:
    {
      address = map (record: "/${record.name}/${record.address}") records ++ [
        "/${fleet.siteDomain}/${hosts.${fleet.siteHost}.address}"
      ];
      # dnsmasq forwards the A question of a name whose `address` is IPv6 only.
      # A mesh web service's public record would answer it with the address
      # that refuses, and a site's name would leave the mesh.
      local = map (record: "/${record.name}/") webRecords ++ [ "/${fleet.siteDomain}/" ];
      # `address` and `local` would also take the names below and the mail records.
      host-record = map (record: "${record.name},${record.address}") exactRecords;
    };

  resolverModule =
    name:
    { config, lib, ... }:
    {
      services.dnsmasq = {
        enable = true;
        resolveLocalQueries = false;
        settings = {
          "listen-address" = [ hosts.${name}.address ];
          "bind-dynamic" = true;
          "no-resolv" = true;
          "no-hosts" = true;
          server = [
            "9.9.9.9"
            "149.112.112.112"
          ];
        }
        // answers {
          records = meshRecords;
          webRecords = meshWebRecords;
          inherit exactRecords;
        };
      };

      networking.firewall.interfaces = lib.genAttrs meshInterfaces (_: {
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
