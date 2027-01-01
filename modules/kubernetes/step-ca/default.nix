# step-ca, the cluster's certificate authority, which issues over ACME. The two
# certificates are public. The repository holds the private halves encrypted, in
# the unit `step-ca`, as two Secrets:
#   step-ca-step-certificates-ca-password: `password`
#   step-ca-step-certificates-secrets: `intermediate_ca_key`
{ config, inputs, ... }:
let
  inherit (config.flake.lib) pinnedImages renderChart;
in
{
  flake.modules.kubernetes.step-ca =
    {
      config,
      lib,
      pkgs,
      writeObjects,
      ...
    }:
    let
      namespace = "step-ca";
      # What the chart calls its objects, the Service among them.
      fullName = "step-ca-step-certificates";
      certificate =
        what:
        lib.mkOption {
          type = lib.types.path;
          description = "The ${what} certificate, as PEM.";
        };
    in
    {
      options.step-ca = {
        rootCertificate = certificate "root";
        intermediateCertificate = certificate "intermediate";
        directory = lib.mkOption {
          type = lib.types.str;
          readOnly = true;
          default = "https://${fullName}.${namespace}.svc.cluster.local/acme/acme/directory";
          description = "URL of the ACME directory for ACME clients.";
        };
      };

      config.units.step-ca = {
        timeout = "5m";
        decrypt = true;
        files = {
          "namespace.yaml" = writeObjects "namespace.yaml" [
            {
              apiVersion = "v1";
              kind = "Namespace";
              metadata.name = namespace;
            }
          ];
          "certificates.yaml" = writeObjects "certificates.yaml" [
            {
              apiVersion = "v1";
              kind = "ConfigMap";
              metadata = {
                name = "${fullName}-certs";
                inherit namespace;
              };
              data = {
                "root_ca.crt" = builtins.readFile config.step-ca.rootCertificate;
                "intermediate_ca.crt" = builtins.readFile config.step-ca.intermediateCertificate;
              };
            }
          ];
          "config.yaml" = writeObjects "config.yaml" [
            {
              apiVersion = "v1";
              kind = "ConfigMap";
              metadata = {
                name = "${fullName}-config";
                inherit namespace;
              };
              data."ca.json" = builtins.toJSON {
                root = "/home/step/certs/root_ca.crt";
                federateRoots = [ ];
                crt = "/home/step/certs/intermediate_ca.crt";
                key = "/home/step/secrets/intermediate_ca_key";
                address = ":9000";
                insecureAddress = "";
                # The names in step-ca's own certificate, which its clients check.
                dnsNames = [
                  "${fullName}.${namespace}.svc.cluster.local"
                  "${fullName}.${namespace}.svc"
                ];
                logger.format = "json";
                db = {
                  type = "badgerv2";
                  dataSource = "/home/step/db";
                };
                authority = {
                  enableAdmin = false;
                  provisioners = [
                    {
                      type = "ACME";
                      name = "acme";
                      forceCN = true;
                      claims = {
                        maxTLSCertDuration = "2160h";
                        defaultTLSCertDuration = "720h";
                      };
                    }
                  ];
                };
                tls = {
                  cipherSuites = [
                    "TLS_ECDHE_ECDSA_WITH_CHACHA20_POLY1305_SHA256"
                    "TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256"
                  ];
                  minVersion = 1.2;
                  maxVersion = 1.3;
                  renegotiation = false;
                };
              };
            }
          ];
          "step-ca.yaml" = renderChart {
            inherit pkgs namespace;
            name = "step-ca";
            chart = "${inputs.step-ca-src}/step-certificates";
            images = ./images.json;
            values = {
              # The chart's own registry forwards to this one and refuses often.
              image.repository = "docker.io/smallstep/step-ca";
              bootstrap = {
                enabled = false;
                # Empty ones under the names of those above.
                configmaps = false;
                secrets = false;
              };
              inject.enabled = false;
              existingSecrets = {
                enabled = true;
                ca = true;
              };
              service = {
                type = "ClusterIP";
                port = 443;
                targetPort = 9000;
              };
              ca.db = {
                enabled = true;
                persistent = true;
                accessModes = [ "ReadWriteOnce" ];
                size = "1Gi";
              };
              resources = {
                requests = {
                  cpu = "100m";
                  memory = "128Mi";
                };
                limits = {
                  cpu = "500m";
                  memory = "256Mi";
                };
              };
              replicaCount = 1;
            };
          };
        };
      };
    };

  flake.modules.nixos.cluster-step-ca =
    { pkgs, ... }:
    {
      services.k3s.images = pinnedImages pkgs ./images.json;
    };
}
