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
          visit = lib.mkOption {
            type = types.submodule {
              options = {
                path = lib.mkOption {
                  type = types.strMatching "/.*";
                  description = "The page to ask for, which must answer 200 without a sign-in and change nothing.";
                };
                text = lib.mkOption {
                  type = types.nonEmptyStr;
                  description = "What the page holds as long as the service works. Take markup or a field of an answer, not words for a person, because rewording them would raise the alert.";
                };
              };
            };
            description = ''
              The page a probe asks for every minute, as a visitor would
              (flake.modules.nixos.web-reach-probe). It has no default, so
              that no service goes unwatched. WebSiteUnreachable fires when
              the page stays away, so change `text` in the release that
              changes the page. Take a page that needs the service's
              database, where there is one.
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
  # has not been activated since meets the refusal. The two alert rules about
  # strangers exist only while there is one.
  config.flake.fleet.webServices =
    lib.mapAttrs
      (_: visit: {
        host = "magnetite";
        reach = "everyone";
        inherit visit;
      })
      {
        # What Gitea reads before it sends somebody to sign in.
        "accounts.scientistexperience.net" = {
          path = "/oauth2/openid/gitea/.well-known/openid-configuration";
          text = ''"issuer":"https://accounts.scientistexperience.net/oauth2/openid/gitea"'';
        };
        "git.scientistexperience.net" = {
          path = "/api/healthz";
          text = "Gitea Service";
        };
        "matrix.scientistexperience.net" = {
          path = "/_matrix/client/versions";
          text = ''"versions":['';
        };
        "niks3.scientistexperience.net" = {
          path = "/health";
          text = "OK";
        };
        "nixbot.scientistexperience.net" = {
          path = "/";
          text = "nixbot: continuous integration for Nix projects";
        };
        "obs.scientistexperience.net" = {
          path = "/api/v1/health";
          text = ''"database":true'';
        };
        "omni.scientistexperience.net" = {
          path = "/health";
          text = ''"status":"ok"'';
        };
      }
    // {
      # Rauthy answers the discovery document from its cache, but this page
      # only after asking its database.
      "auth.scientistexperience.net" = {
        host = "magnetite";
        reach = "mesh";
        visit = {
          path = "/auth/v1/health";
          text = ''"db_healthy":true,"cache_healthy":true'';
        };
      };
      # The button for signing in, which both apps show there. It shows that the program
      # answers, not which of the two, nor that its database does.
      "ironstar.scientistexperience.net" = {
        host = "magnetite";
        reach = "mesh";
        visit = {
          path = "/sign-in";
          text = ''action="/sign-in"'';
        };
      };
      # The files beside totum's questions, with a page of nginx's own.
      "files.totum.scientistexperience.net" = {
        host = "magnetite";
        reach = "mesh";
        visit = {
          path = "/";
          text = "totum-files:";
        };
      };
      "totum.scientistexperience.net" = {
        host = "magnetite";
        reach = "mesh";
        visit = {
          path = "/sign-in";
          text = ''action="/sign-in"'';
        };
      };
      # GitHub delivers its events here from changing public addresses;
      # gitea-mq checks each one's signature.
      "mq.scientistexperience.net" = {
        host = "magnetite";
        reach = "mesh";
        visit = {
          path = "/";
          text = "<title>gitea-mq";
        };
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
