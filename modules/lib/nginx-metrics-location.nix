# nginx location restricting a vhost's Prometheus endpoint to loopback and the
# mesh, for services whose vhost otherwise proxies `/` publicly.
# The regex covers /metrics, /metrics/ and anything under /metrics/ without
# shadowing sibling paths such as /metricsfoo.
{ config, ... }:
let
  inherit (config.flake.lib) mesh;
in
{
  flake.lib.nginxMetricsLocation =
    let
      accessRules = ''
        allow 127.0.0.0/8;
        allow ::1;
        allow ${mesh.prefixOf mesh.instance};
        deny all;
      '';
    in
    # Proxies exactly as the vhost's `/` location does, plus accessRules.
    vhost: {
      "~ ^/metrics(/|$)" = {
        inherit (vhost.locations."/") proxyPass;
        extraConfig = vhost.locations."/".extraConfig + accessRules;
      };
    };
}
