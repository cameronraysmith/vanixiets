# Declared facts for the fleet map (flake.lib.fleetTopology): the services a
# host runs outside clan service roles, with the public hostnames and the
# ports opened for them on every interface (`ports` TCP, `udpPorts`,
# `udpPortRanges`). Written by hand and never computed from a host's
# configuration, so each entry is true only as of the edit that last touched
# it. Keys are flake.lib.hosts members; a member's class, public endpoints and
# overlay addresses are read from that registry and are not restated here.
# Mesh-only services carry no hostnames; their mesh names come from the
# registry's `services` labels, and a label parked on its host
# (flake.lib.parkedServices) is left out here too.
#
# Checked against the running hosts at its last edit (`ss -tulpn`, the firewall's
# rules, the active units, magnetite's nginx virtual hosts and cinnabar's
# Caddyfile). The topologyPorts fleet obligation holds the ports here and
# in topologyRolePorts to each declared host's evaluated firewall, and
# topologyNotStarted to its units. A module that is imported but disabled, such
# as the parked sso-gateway on magnetite, is not declared, and a
# name answered by Cloudflare, such as niks3's cache., is not declared on a
# host.
#
# Editing this file changes packages/docs/diagrams/topology/; run
# `just docs topology-generate` (checks.x86_64-linux.fleet-topology-fresh fails
# otherwise).
{ config, lib, ... }:
{
  flake.lib.topologyFacts =
    let
      # nginx answers 80 for each site too: the redirect and the ACME
      # challenge.
      https = name: hostnames: {
        inherit name hostnames;
        ports = [
          80
          443
        ];
      };
      meshOnly = name: {
        inherit name;
        hostnames = [ ];
        ports = [ ];
      };
    in
    {
      magnetite.services = [
        # modules/nixos/books.nix, reached through cinnabar's caddy.
        (meshOnly "books")
        # modules/nixos/gitea.nix
        (https "gitea" [ "git.scientistexperience.net" ])
        # modules/nixos/gitea-mq.nix; outside the mesh nginx answers only
        # GitHub's webhook.
        (https "gitea-mq" [ "mq.scientistexperience.net" ])
        # modules/nixos/greptimedb.nix
        (meshOnly "greptimedb")
        # The real ironstar; nginx refuses it to everybody outside the mesh.
        (https "ironstar" [ "ironstar.scientistexperience.net" ])
        # modules/machines/nixos/magnetite/ironstar-stage.nix, reached through
        # cinnabar's caddy.
        (meshOnly "ironstar-stage")
        # modules/nixos/homepage.nix, files that the server of the books shows,
        # reached through cinnabar's caddy.
        (meshOnly "homepage")
        # modules/nixos/kanidm.nix
        (https "kanidm" [ "accounts.scientistexperience.net" ])
        # modules/nixos/matrix.nix: the homeserver behind nginx, and its
        # LiveKit SFU, whose signalling port and UDP media range are open.
        (https "matrix" [ "matrix.scientistexperience.net" ])
        {
          name = "livekit";
          hostnames = [ ];
          ports = [ 7880 ];
          udpPortRanges = [
            {
              from = 50000;
              to = 51000;
            }
          ];
        }
        # modules/nixos/niks3.nix; cache. is served by Cloudflare, not here.
        (https "niks3" [ "niks3.scientistexperience.net" ])
        # modules/nixos/nixbot.nix
        (https "nixbot" [ "nixbot.scientistexperience.net" ])
        # flake.lib.omnigentDomain, the omnigent server role's domain
        # (modules/clan/inventory/services/omnigent.nix); declared here because
        # role settings are not read for public names.
        (https "omnigent" [ config.flake.lib.omnigentDomain ])
        # omnigraph-server on :8090, reached over the mesh through cinnabar's
        # omnigraph.sciexp.internal site.
        (meshOnly "omnigraph")
        # modules/nixos/perses.nix
        (https "perses" [ "obs.scientistexperience.net" ])
        # modules/machines/nixos/magnetite/rauthy.nix; nginx refuses it to
        # everybody outside the mesh.
        (https "rauthy" [ "auth.scientistexperience.net" ])
        # modules/nixos/renovate.nix, a timer-started job.
        (meshOnly "renovate")
        # The real totum; nginx refuses it to everybody outside the mesh.
        (https "totum" [
          "totum.scientistexperience.net"
          "files.totum.scientistexperience.net"
        ])
        # modules/machines/nixos/magnetite/totum-stage.nix, reached through
        # cinnabar's caddy.
        (meshOnly "totum-stage")
      ];

      cinnabar.services = [
        # modules/clan/services/headscale: the control server, its relay and
        # its STUN server, on cinnabar's public IPv4 address alone.
        {
          name = "headscale";
          hostnames = [ "headscale.scientistexperience.net" ];
          ports = [ 443 ];
          udpPorts = [ 3478 ];
        }
      ]
      # The mesh sites cinnabar's caddy serves for services that run on
      # cinnabar (modules/lib/hosts.nix labels; omnigraph's backend is
      # magnetite's). fleet-topology-fresh fails when one that is not parked
      # is not in flake.lib.publishedServices. `radicle` is in
      # topologyNotStarted below.
      ++ map meshOnly (
        lib.subtractLists config.flake.lib.parkedServices.cinnabar [
          "hermes"
          "matrix"
          "ntfy"
        ]
      );

      # The other rented servers serve nothing outside clan service roles.
      electrum.services = [ ];
      galena.services = [ ];
      scheelite.services = [ ];

      # Not rented, and declared so that topologyPorts judges its firewall.
      # clan-core's recommended defaults open multicast DNS on it.
      pyrite.services = [
        {
          name = "multicast-dns";
          hostnames = [ ];
          udpPorts = [ 5353 ];
        }
      ];
    };

  # What a clan service role opens on every interface of each host holding
  # it, by the role's module name. `tor` opens nothing: its server role
  # publishes the host's sshd as an onion service.
  flake.lib.topologyRolePorts = {
    sshd.tcp = [ 22 ];
    tincr = {
      tcp = [ 655 ];
      udp = [ 655 ];
    };
    tor.note = "sshd as an onion service; no port";
  };

  # Labels a host publishes whose units it does not start, so they are not
  # declared above: label -> the systemd services that would run it.
  # cinnabar's radicle site and name stay while its node and HTTP daemon are
  # off (modules/machines/nixos/cinnabar/radicle.nix says why).
  flake.lib.topologyNotStarted.cinnabar.radicle = [
    "radicle-node"
    "radicle-httpd"
  ];
}
