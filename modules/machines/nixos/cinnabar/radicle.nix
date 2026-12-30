{ config, ... }:
let
  inherit (config.flake.lib) meshInterfaces radicleName;
in
{
  # The one name of radicle's site and node. A constant, because peers keep the
  # address the node advertises, and it is to be dropped, not moved.
  flake.lib.radicleName = "radicle.vanixiets.internal";

  flake.modules.nixos.radicle-node =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      # Key for radicle node identity
      vanixiets.secrets.radicle = {
        files.ssh-private-key = {
          owner = "radicle";
          neededFor = "services";
        };
        files.ssh-public-key = {
          secret = false;
        };
        runtimeInputs = [ pkgs.openssh ];
        script = ''
          ssh-keygen -t ed25519 -N "" -f $out/ssh-private-key \
            -C "radicle@${config.networking.hostName}"
          ssh-keygen -y -f $out/ssh-private-key > $out/ssh-public-key
          rm -f $out/ssh-private-key.pub
        '';
      };

      # Radicle seed node
      services.radicle = {
        enable = true;
        privateKey = config.vanixiets.secrets.radicle.files.ssh-private-key.path;
        publicKey = config.vanixiets.secrets.radicle.files.ssh-public-key.path;

        node = {
          listenAddress = "[::]";
          listenPort = 8776;
        };

        settings = {
          node = {
            alias = "cinnabar";
            externalAddresses = [ "${radicleName}:8776" ];
            seedingPolicy.default = "block";
          };
          # Public seeds from modules/home/development/radicle.nix, minus
          # cinnabar itself. iris and rosa use heartwood's bootstrap hostnames
          # (radicle.network; the radicle.xyz names still resolve to the same
          # nodes), and seed.radicle.dev is the address the seed.radicle.xyz
          # node advertises for itself.
          preferredSeeds = [
            "z6MksmpU5b1dS7oaqF2bHXhQi1DWy2hB7Mh9CuN7y1DN6QSz@seed.radicle.dev:8776"
            "z6MkrLMMsiPWUcNPHcRajuMi9mDfYckSoJyPwwnknocNYPm7@iris.radicle.network:8776"
            "z6Mkmqogy2qEM2ummccUthFEaaHvyYmYBYh3dbe9W4ebScxo@rosa.radicle.network:8776"
          ];
          web.pinned.repositories = [ ];
        };

        httpd = {
          enable = true;
          listenAddress = "[::1]";
          listenPort = 8080;
        };
      };

      # Peers reach the node over the mesh only.
      networking.firewall.interfaces = lib.genAttrs meshInterfaces (_: {
        allowedTCPPorts = [ config.services.radicle.node.listenPort ];
      });

      # The node and its HTTP daemon stay off: they went off because
      # radicle-node 1.10.3 used a full core after a peer reset a connection.
      # 1.11.0 repairs that (heartwood commit 2f930e3561), but an update of
      # nixpkgs starts no service by itself, so a person decides when they run
      # again. Then these two lines go, and flake.lib.topologyFacts declares
      # radicle instead of topologyNotStarted. services.radicle stays enabled
      # because it creates the radicle user that owns the vars key above.
      systemd.services.radicle-node.enable = false;
      systemd.services.radicle-httpd.enable = false;
    };

  flake.secretRotation.secrets."vars:radicle" = {
    origin = "generated";
    place = "clan";
    procedure = "regenerate";
    class = "host-identity";
  };
}
