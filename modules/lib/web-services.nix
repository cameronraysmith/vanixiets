# flake.fleet.webServices: every web service nginx serves with a certificate
# on a fleet host, its host and who may reach it. It is registry data, not a
# host option, because the resolvers, every member's hosts file and
# cinnabar's probe read it too, and no configuration reads another's.
{ config, lib, ... }:
let
  inherit (lib) types;
  inherit (config.flake.lib) hosts;
  services = config.flake.fleet.webServices;
  meshOnly = lib.filterAttrs (_: service: service.reach == "mesh") services;
in
{
  options.flake.fleet.webServices = lib.mkOption {
    description = "The fleet's web services, keyed by the public name each answers.";
    type = types.attrsOf (
      types.submodule {
        options = {
          host = lib.mkOption {
            type = types.enum (lib.attrNames (lib.filterAttrs (_: host: host.class == "nixos") hosts));
            description = "The NixOS host whose nginx serves the name.";
          };
          reach = lib.mkOption {
            type = types.enum [
              "mesh"
              "everyone"
            ];
            description = ''
              Which machines the service answers. It has no default.

              `mesh`: only connections from the tincr mesh's prefix; every
              other connection gets a refusal page. The name, its public
              record and its certificate stay public. It says which machine
              connects, not which person: every mesh member counts as
              inside, the family's laptops and the agents running on any
              member included, and so does every process on the server
              itself. The service keeps its own sign-in.

              `everyone`: any connection. Changing `mesh` to `everyone`
              publishes the service to the internet; review its sign-in,
              rate limits and backup first.
            '';
          };
          publicRequests = lib.mkOption {
            type = types.listOf (types.strMatching "[A-Z]+ (/[A-Za-z0-9_-]+)+");
            default = [ ];
            example = [ "POST /webhook/github" ];
            description = ''
              The requests a `mesh` service answers from any connection, each
              a method and a path; for `everyone` they change nothing. A
              request matches only when it is written exactly so: another
              method, a query string or another spelling of the path is
              refused. The service itself has to authenticate each of them,
              because nginx lets anyone send it.
            '';
          };
        };
      }
    );
  };

  # A `mesh` entry reaches every member: the hosts files, the Macs' cloaking
  # rule and the resolvers' `local` line name it, and a NixOS host or Mac that
  # has not been activated since meets the refusal. The web-reach probe and its
  # two alert rules exist only while there is one.
  config.flake.fleet.webServices =
    lib.genAttrs
      [
        "accounts.scientistexperience.net"
        "git.scientistexperience.net"
        "matrix.scientistexperience.net"
        "niks3.scientistexperience.net"
        "nixbot.scientistexperience.net"
        "obs.scientistexperience.net"
        "omni.scientistexperience.net"
      ]
      (_: {
        host = "magnetite";
        reach = "everyone";
      })
    // {
      "auth.scientistexperience.net" = {
        host = "magnetite";
        reach = "mesh";
      };
      "ironstar.scientistexperience.net" = {
        host = "magnetite";
        reach = "mesh";
      };
      "totum.scientistexperience.net" = {
        host = "magnetite";
        reach = "mesh";
      };
      # GitHub delivers its events here from changing public addresses;
      # gitea-mq checks each one's signature.
      "mq.scientistexperience.net" = {
        host = "magnetite";
        reach = "mesh";
        publicRequests = [ "POST /webhook/github" ];
      };
    };

  config.flake.lib = {
    webServices = services;
    meshWebServices = meshOnly;
    # The mesh address of each `mesh` service, joined to flake.lib.meshRecords.
    meshWebRecords = lib.mapAttrsToList (name: service: {
      inherit name;
      inherit (hosts.${service.host}) address;
    }) meshOnly;
  };
}
