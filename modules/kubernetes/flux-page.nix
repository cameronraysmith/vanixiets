# The Flux Operator's Web UI at https://flux.<domain>/: what Flux reconciles, and
# how it went. The operator itself does not run, and Flux stays as the part
# `flux` installs it.
#
# There is no sign-in: whoever reaches the gateway sees all that the rights below
# allow, the specifications of pods among it with the environment values written
# in them. A cluster whose gateway others reach needs a sign-in in front of the
# page first. The rights must not cover Secrets, and leave out ConfigMaps as
# well. The page changes nothing and shows no logs, neither of which it offers
# without a sign-in and neither of which the rights allow.
_: {
  flake.modules.kubernetes.flux-page =
    {
      config,
      lib,
      pkgs,
      writeObjects,
      ...
    }:
    let
      name = "flux-page";
      namespace = "default";
      package = pkgs.flux-web-ui;
      port = 9080;
      labels.app = name;
      read = apiGroup: resources: verbs: {
        apiGroups = [ apiGroup ];
        inherit resources verbs;
      };
      follow = [
        "get"
        "list"
        "watch"
      ];
      # The usage of pods would need a metrics server and the right to ask it.
      settings = pkgs.writeText "flux-page.yaml" (
        builtins.toJSON {
          apiVersion = "web.fluxcd.controlplane.io/v1";
          kind = "Config";
          spec.metrics.disabled = true;
        }
      );
    in
    {
      gateway.hosts.flux = "flux-tls";
      units.${name} = {
        timeout = "2m";
        dependsOn = [
          "gateway"
          "nixkube"
        ];
        files = {
          # The page lists the operator's kinds with Flux's own and shows nothing
          # when it cannot. No object of these kinds exists.
          "definitions.yaml" = pkgs.runCommand "flux-page-definitions.yaml" { } ''
            for file in ${package.src}/config/crd/bases/*.yaml; do
              echo ---
              cat "$file"
            done > $out
            [ "$(grep -c '^kind: CustomResourceDefinition$' $out)" = 4 ]
          '';
          "flux-page.yaml" = writeObjects "flux-page.yaml" [
            {
              apiVersion = "v1";
              kind = "ServiceAccount";
              metadata = { inherit name namespace; };
            }
            {
              apiVersion = "rbac.authorization.k8s.io/v1";
              kind = "ClusterRole";
              metadata = { inherit name; };
              rules = [
                # Flux's objects name Secrets. Two kinds can also hold what is as
                # good as one, and the page shows it: a Receiver's status has the
                # path that triggers it, and a Provider's address may have a token
                # in it. One kind that the page may not list leaves it empty.
                (read "source.toolkit.fluxcd.io" [ "*" ] follow)
                (read "kustomize.toolkit.fluxcd.io" [ "*" ] follow)
                (read "notification.toolkit.fluxcd.io" [ "*" ] follow)
                (read "fluxcd.controlplane.io" [ "*" ] follow)
                (read "apiextensions.k8s.io" [ "customresourcedefinitions" ] follow)
                (read "" [ "namespaces" "nodes" "pods" ] follow)
                (read "" [ "events" ] [ "list" ])
                (read "batch" [ "jobs" ] follow)
                (read "batch" [ "cronjobs" ] [ "get" ])
                (read "apps" [ "deployments" ] [ "get" "list" ])
                (read "apps" [ "daemonsets" "statefulsets" ] [ "get" ])
                # What else the units hold and may not work. The page names their
                # other objects without a state.
                (read "" [ "services" ] [ "get" ])
                (read "gateway.networking.k8s.io" [ "gatewayclasses" "gateways" "httproutes" ] [ "get" ])
                (read "cert-manager.io" [ "clusterissuers" ] [ "get" ])
              ];
            }
            {
              apiVersion = "rbac.authorization.k8s.io/v1";
              kind = "ClusterRoleBinding";
              metadata = { inherit name; };
              roleRef = {
                apiGroup = "rbac.authorization.k8s.io";
                kind = "ClusterRole";
                inherit name;
              };
              subjects = [
                {
                  kind = "ServiceAccount";
                  inherit name namespace;
                }
              ];
            }
            {
              apiVersion = "v1";
              kind = "Service";
              metadata = { inherit name namespace; };
              spec = {
                selector = labels;
                ports = [ { inherit port; } ];
              };
            }
            {
              apiVersion = "apps/v1";
              kind = "Deployment";
              metadata = { inherit name namespace; };
              spec = {
                replicas = 1;
                selector.matchLabels = labels;
                template = {
                  metadata = { inherit labels; };
                  spec = {
                    serviceAccountName = name;
                    securityContext = {
                      runAsNonRoot = true;
                      runAsUser = 65532;
                      runAsGroup = 65532;
                      seccompProfile.type = "RuntimeDefault";
                    };
                    containers = [
                      {
                        inherit name;
                        # nixkube's empty image.
                        image = "ghcr.io/nixidae/nixkube/scratch:1.0.2";
                        imagePullPolicy = "IfNotPresent";
                        command = [
                          (lib.getExe package)
                          "--web-server-only"
                          "--web-server-port=${toString port}"
                          "--web-config=${settings}"
                        ];
                        # Where Flux runs.
                        env = [
                          {
                            name = "RUNTIME_NAMESPACE";
                            value = "flux-system";
                          }
                        ];
                        ports = [ { containerPort = port; } ];
                        # Answers 503 until the page has read the cluster once.
                        readinessProbe = {
                          httpGet = {
                            path = "/api/v1/report";
                            inherit port;
                          };
                          periodSeconds = 5;
                        };
                        securityContext = {
                          allowPrivilegeEscalation = false;
                          readOnlyRootFilesystem = true;
                          capabilities.drop = [ "ALL" ];
                        };
                        volumeMounts = [
                          {
                            name = "nix";
                            mountPath = "/nix";
                            subPath = "nix";
                            readOnly = true;
                          }
                        ];
                      }
                    ];
                    volumes = [
                      {
                        name = "nix";
                        csi = {
                          driver = "nixkube";
                          readOnly = true;
                          volumeAttributes.${pkgs.stdenv.hostPlatform.system} = "${package}";
                        };
                      }
                    ];
                  };
                };
              };
            }
            {
              apiVersion = "gateway.networking.k8s.io/v1";
              kind = "HTTPRoute";
              metadata = { inherit name namespace; };
              spec = {
                parentRefs = [ { inherit (config.gateway) name namespace; } ];
                hostnames = [ "flux.${config.gateway.domain}" ];
                rules = [ { backendRefs = [ { inherit name port; } ]; } ];
              };
            }
          ];
        };
      };
    };
}
