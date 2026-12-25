# GreptimeDB behind the gateway: https://greptimedb.<domain>/dashboard is its page.
_: {
  flake.modules.kubernetes.greptimedb-route =
    { config, writeObjects, ... }:
    {
      gateway.hosts.greptimedb = "greptimedb-tls";
      units.route = {
        timeout = "1m";
        dependsOn = [
          "apps"
          "gateway"
        ];
        files."greptimedb.yaml" = writeObjects "greptimedb-route.yaml" [
          {
            apiVersion = "gateway.networking.k8s.io/v1";
            kind = "HTTPRoute";
            metadata = {
              name = "greptimedb";
              namespace = "default";
            };
            spec = {
              parentRefs = [ { inherit (config.gateway) name namespace; } ];
              hostnames = [ "greptimedb.${config.gateway.domain}" ];
              rules = [
                {
                  backendRefs = [
                    {
                      name = "greptimedb";
                      port = 4000;
                    }
                  ];
                }
              ];
            };
          }
        ];
      };
    };
}
