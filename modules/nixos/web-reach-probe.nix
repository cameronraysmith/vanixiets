# What visitors get from each web service, and strangers from each `mesh` one,
# asked every minute by a host that serves none of them, is a mesh member and
# has public addresses of its own. The front page is the exception: the host's
# own Caddy answers it, so a good answer shows that Caddy and magnetite work, not
# that another device gets there. WebSiteUnreachable, WebCertificateEnding,
# MeshServiceOpen and MeshServiceUnproven (./fleet-alert/rules.nix) read it.
{ config, lib, ... }:
let
  inherit (config.flake.lib)
    homepage
    hosts
    mesh
    meshWebServices
    vars
    webReach
    webServices
    ;

  # The public resolvers belong to two operators, so that the outage of one
  # does not look like the loss of every site.
  probeConfig =
    {
      publicResolvers ? [
        "9.9.9.9"
        "1.1.1.1"
      ],
      meshResolvers ? map (name: hosts.${name}.address) mesh.resolvers,
      sites,
      meshOnly,
    }:
    {
      inherit publicResolvers meshOnly;
      inherit (webReach) refusal;
      sites = lib.mapAttrsToList (name: site: {
        inherit name;
        inherit (site.visit) path text;
        authority = site.authority or null;
        resolvers = if site.reach == "mesh" then meshResolvers else publicResolvers;
      }) sites;
    };

  # The front page, which cinnabar's Caddy answers with a certificate of the
  # fleet's own root.
  homepageSites =
    lib.genAttrs ([ homepage.stage ] ++ lib.optional (homepage.released != null) homepage.production)
      (_: {
        reach = "mesh";
        authority =
          vars.path {
            machine = "cinnabar";
            generator = "caddy-root-ca";
            file = "root.crt";
          }
          + "/value";
        inherit (homepage) visit;
      });

  meshOnly = lib.mapAttrsToList (name: service: {
    inherit name;
    publicName = lib.head hosts.${service.host}.endpoints;
    publicIPv6 =
      if hosts.${service.host}.publicIPv6 != null then
        hosts.${service.host}.publicIPv6
      else
        throw "flake.fleet.hosts.${service.host}.publicIPv6 is unset, so the web-reach probe cannot try `${name}` over it";
  }) meshWebServices;

  writer = "web-reach";
in
{
  flake.lib.webReachProbe = {
    config = probeConfig;
    seriesNames = [
      "vanixiets_web_visit_success"
      "vanixiets_web_certificate_expiry_timestamp_seconds"
      "vanixiets_web_reach"
      "vanixiets_web_reach_record"
    ];
  };

  flake.modules.nixos.web-reach-probe =
    { config, pkgs, ... }:
    let
      node = config.services.prometheus.exporters.node;
      directory = config.vanixiets.nodeExporter.textfileDirectory;
      configFile = pkgs.writeText "web-reach-probe.json" (
        builtins.toJSON (probeConfig {
          sites = webServices // homepageSites;
          inherit meshOnly;
        })
      );
    in
    {
      config = {
        assertions = [
          {
            assertion = lib.all (service: service.host != config.networking.hostName) (
              lib.attrValues webServices
            );
            message = "web-reach-probe: ${config.networking.hostName} serves a web service itself, so its connections do not come the way a visitor's do; import the probe on another host.";
          }
        ];

        vanixiets.nodeExporter.textfileWriters = [ writer ];

        systemd.services.web-reach-probe = {
          description = "Probe each web service as a visitor and from outside the mesh";
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${lib.getExe pkgs.web-reach-probe} ${configFile} ${directory}/${writer}.prom";
            TimeoutStartSec = "5min";
            User = node.user;
            Group = node.group;
            ReadWritePaths = [ directory ];
            UMask = "0022";
            MemoryMax = "128M";
            NoNewPrivileges = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            PrivateTmp = true;
          };
        };

        systemd.timers.web-reach-probe = {
          description = "Every minute: probe each web service as a visitor and from outside the mesh";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "1min";
            OnUnitActiveSec = "60s";
            AccuracySec = "5s";
          };
        };
      };
    };
}
