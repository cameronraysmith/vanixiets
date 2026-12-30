{ config, ... }:
let
  inherit (config.flake.lib)
    fleet
    hosts
    meshInterfaces
    publishedServices
    ;
  inherit (hosts) cinnabar magnetite;
in
{
  flake.modules.nixos.caddy =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # Each site's caddy configuration, given its own name.
      sites = {
        matrix = _: ''
          tls internal
          reverse_proxy [::1]:8008
        '';
        ntfy = _: ''
          tls internal
          reverse_proxy [::1]:2586
        '';
        # The 0.14+ CLI refuses a token over plain HTTP to anything but
        # loopback, so magnetite's omnigraph-server is reached through this
        # TLS front. The original Host passes through, which /mcp admits
        # only for the names magnetite lists in --mcp-allowed-host. The
        # server has nothing at "/" and neither the CLI nor Studio asks for
        # it, so a browser there gets a sentence instead of a JSON error.
        omnigraph = _: ''
          tls internal
          @bareAddress {
            method GET
            path /
          }
          respond @bareAddress "This is the Omnigraph graph server. It has no web page: open it with Omnigraph Studio or the omnigraph command."
          reverse_proxy [${magnetite.address}]:8090
        '';
        radicle =
          name:
          let
            explorer = pkgs.radicle-explorer.withConfig {
              preferredSeeds = [
                {
                  hostname = name;
                  port = 443;
                  scheme = "https";
                }
              ];
            };
          in
          ''
            tls internal
            handle /api/* {
              reverse_proxy [::1]:8080
            }
            handle /raw/* {
              reverse_proxy [::1]:8080
            }
            handle {
              root * ${explorer}
              try_files {path} /index.html
              file_server
            }
          '';
        # hermes-agent dashboard binds 127.0.0.1 (see clan-service module's
        # hermes-agent-dashboard unit, commit 810777f2); target loopback IPv4
        # to match the bind. Port 18790 mirrors the wrapper's dashboardPort
        # default (loopback-only, reverse-proxied here).
        hermes = _: ''
          tls internal
          reverse_proxy 127.0.0.1:18790 {
            header_up -X-Forwarded-For
            header_up -X-Forwarded-Proto
            header_up -X-Forwarded-Host
            header_up Host 127.0.0.1:18790
            # Dashboard WS guard (web_server.py) checks Origin against the loopback bind; rewrite it so /api/events + /api/pty WS upgrades from the site's name aren't refused as origin_mismatch.
            header_up Origin http://127.0.0.1:18790
          }
        '';
      };
    in
    {
      services.caddy = {
        enable = true;
        # One site per service label cinnabar publishes. Its further names are
        # aliases of the one site, because Caddy refuses a name that two sites
        # have on one address. hermes and radicle have only the first name.
        virtualHosts = lib.listToAttrs (
          map (
            label:
            let
              names = fleet.namesOf label;
              name = lib.head names;
            in
            lib.nameValuePair name {
              serverAliases = lib.optionals (
                !lib.elem label [
                  "hermes"
                  "radicle"
                ]
              ) (lib.tail names);
              listenAddresses = [ cinnabar.address ];
              extraConfig = sites.${label} name;
            }
          ) publishedServices.cinnabar
        );
      };

      # Caddy binds the mesh address, which tincr configures
      # asynchronously and which is briefly tentative during IPv6 Duplicate
      # Address Detection (present in `ip addr show` yet unbindable, so bind()
      # returns EADDRNOTAVAIL). Permit binding addresses that are not yet
      # present/ready rather than racing their lifecycle; the mesh firewall
      # below remains the access boundary. This is the canonical pattern for
      # binding addresses managed by a separate daemon (cf. keepalived/HAProxy
      # floating IPs).
      boot.kernel.sysctl = {
        "net.ipv6.ip_nonlocal_bind" = 1;
        "net.ipv4.ip_nonlocal_bind" = 1;
      };

      # Over plain http Caddy only sends a reader on to https, for each site.
      networking.firewall.interfaces = lib.genAttrs meshInterfaces (_: {
        allowedTCPPorts = [
          80
          443
        ];
      });
    };
}
