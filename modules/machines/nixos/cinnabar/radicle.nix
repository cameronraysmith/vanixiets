{ config, ... }:
let
  inherit (config.flake.lib.fleet) domain;
in
{
  flake.modules.nixos.radicle-node =
    {
      config,
      pkgs,
      ...
    }:
    let
      # radicle-node 1.10.3 spins a core on any peer that resets or half-closes
      # its connection, until the stale-peer reaper drops that peer about two
      # minutes later (fixed by heartwood commit 2f930e3561, in no release yet).
      # Only the units are dropped: services.radicle stays enabled because it
      # creates the radicle user that owns the vars key below.
      nodeRuns = config.services.radicle.package.version != "1.10.3";
    in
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
            externalAddresses = [ "radicle.${domain}:8776" ];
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

      systemd.services.radicle-node.enable = nodeRuns;
      systemd.services.radicle-httpd.enable = nodeRuns;
    };

  flake.secretRotation.secrets."vars:radicle" = {
    origin = "generated";
    place = "clan";
    procedure = "regenerate";
    class = "host-identity";
  };
}
