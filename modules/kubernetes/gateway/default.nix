# The way into the cluster: one gateway, run by Cilium, with an HTTP and an HTTPS
# listener for each name. cert-manager reads the annotation and orders each
# name's certificate, which no unit of Flux waits for. HTTP serves the check of
# the name. Needs the parts gateway-api and cilium.
{ config, inputs, ... }:
let
  inherit (config.flake.lib) checkPins pinnedImages;
  ciliumValues = "${inputs.cilium-src}/install/kubernetes/cilium/values.yaml";
in
{
  flake.modules.kubernetes.gateway =
    {
      config,
      lib,
      writeObjects,
      ...
    }:
    let
      cfg = config.gateway;
      constant =
        value:
        lib.mkOption {
          type = lib.types.str;
          default = value;
          readOnly = true;
        };
      listeners =
        host: secret:
        let
          common = {
            hostname = "${host}.${cfg.domain}";
            allowedRoutes.namespaces.from = "All";
          };
        in
        [
          (
            common
            // {
              name = "http-${host}";
              protocol = "HTTP";
              port = 80;
            }
          )
          (
            common
            // {
              name = "https-${host}";
              protocol = "HTTPS";
              port = 443;
              tls = {
                mode = "Terminate";
                certificateRefs = [ { name = secret; } ];
              };
            }
          )
        ];
    in
    {
      options.gateway = {
        name = constant "main-gateway";
        namespace = constant "gateway-system";
        issuer = constant "step-ca-acme";
        domain = lib.mkOption {
          type = lib.types.str;
          example = "192.168.1.2.sslip.io";
          description = "The parent domain of all host names, which must resolve to a node.";
        };
        hosts = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
          example = {
            greptimedb = "greptimedb-tls";
          };
          description = "The first DNS label of each host name, mapped to the name of the Secret for its TLS certificate.";
        };
      };

      config = {
        cilium.values = {
          gatewayAPI = {
            enabled = true;
            # Helm cannot see the definitions in a build; the unit below has it.
            gatewayClass.create = "false";
          };
          l7Proxy = true;
          envoy = {
            enabled = true;
            image.useDigest = false;
          };
        };

        units.gateway = {
          timeout = "2m";
          dependsOn = [ "issuer" ];
          files."gateway.yaml" = checkPins ciliumValues ./images.json (
            writeObjects "gateway.yaml" [
              {
                apiVersion = "v1";
                kind = "Namespace";
                metadata.name = cfg.namespace;
              }
              {
                apiVersion = "gateway.networking.k8s.io/v1";
                kind = "GatewayClass";
                metadata.name = "cilium";
                spec.controllerName = "io.cilium/gateway-controller";
              }
              {
                apiVersion = "gateway.networking.k8s.io/v1";
                kind = "Gateway";
                metadata = {
                  inherit (cfg) name namespace;
                  annotations."cert-manager.io/cluster-issuer" = cfg.issuer;
                };
                spec = {
                  gatewayClassName = "cilium";
                  listeners = lib.concatLists (lib.mapAttrsToList listeners cfg.hosts);
                };
              }
            ]
          );
        };
      };
    };

  flake.modules.nixos.cluster-gateway =
    { pkgs, ... }:
    {
      services.k3s.images = pinnedImages pkgs ./images.json;
      # Hands a connection to Cilium's proxy.
      boot.kernelModules = [ "xt_TPROXY" ];
    };
}
