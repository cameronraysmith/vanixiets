# Flux, installed by the Flux Operator from one FluxInstance, and the objects by
# which Flux follows the cluster's repository: one source, one Kustomization over
# cluster/, which holds one Kustomization per unit.
#
# The Flux Operator is an administrator of the cluster, so its web server stays
# off; ./flux-page.nix runs the page as a program that may only read. It takes
# Flux's manifests from its own image, and asks the internet for nothing as long
# as the FluxInstance names no `distribution.artifact`.
_: {
  flake.modules.kubernetes.flux =
    {
      config,
      lib,
      pkgs,
      writeObjects,
      ...
    }:
    let
      namespace = "flux-system";
      operator = "flux-operator";
      operatorProgram = pkgs.flux-web-ui;
      # One that flux-operator's image holds. How to move it: modules/clusters/README.md,
      # the paragraph that begins "To move Flux".
      # renovate: datasource=github-releases depName=fluxcd/flux2
      version = "2.10.2";
      components = [
        "source-controller"
        "kustomize-controller"
        "notification-controller"
      ];

      pins = lib.importJSON ./images.json;
      image =
        name:
        let
          pin = lib.findFirst (
            pin: pin.imageName == name
          ) (throw "${name} is not in modules/kubernetes/images.json") pins;
        in
        "${name}:${pin.finalImageTag}";
      operatorImage = image "ghcr.io/controlplaneio-fluxcd/flux-operator";

      kustomization = name: spec: {
        apiVersion = "kustomize.toolkit.fluxcd.io/v1";
        kind = "Kustomization";
        metadata = { inherit name namespace; };
        spec = {
          interval = "1m";
          retryInterval = "20s";
          prune = true;
          sourceRef = {
            kind = "GitRepository";
            name = "fleet";
          };
        }
        // spec;
      };

      unit =
        name: u:
        kustomization name (
          {
            path = "./${name}";
            wait = true;
            inherit (u) timeout;
          }
          // lib.optionalAttrs (u.dependsOn != [ ]) {
            dependsOn = map (dependency: { name = dependency; }) u.dependsOn;
          }
          // lib.optionalAttrs u.decrypt {
            decryption = {
              provider = "sops";
              secretRef.name = "sops-age";
            };
          }
        );

      # A patch whose target matches nothing is ignored without an error, so each
      # says what holds of its Deployment's container afterwards, and the judge asks.
      patches =
        # The operator names an image by tag and digest. A preloaded image has only
        # the tag, so a node would ask the registry for the digest.
        map (name: rec {
          inherit name;
          operation = {
            op = "replace";
            path = "/spec/template/spec/containers/0/image";
            value = image "ghcr.io/fluxcd/${name}";
          };
          holds = ".image == ${builtins.toJSON operation.value}";
        }) components
        ++ [
          # A unit looks again at one it depends on after 5 s, not 30.
          rec {
            name = "kustomize-controller";
            operation = {
              op = "add";
              path = "/spec/template/spec/containers/0/args/-";
              value = "--requeue-dependency=5s";
            };
            holds = ".args | index(${builtins.toJSON operation.value})";
          }
        ];
      instance = {
        apiVersion = "fluxcd.controlplane.io/v1";
        kind = "FluxInstance";
        metadata = {
          name = "flux";
          inherit namespace;
        };
        spec = {
          distribution = {
            inherit version;
            registry = "ghcr.io/fluxcd";
          };
          inherit components;
          kustomize.patches = map (patch: {
            target = {
              kind = "Deployment";
              inherit (patch) name;
            };
            patch = builtins.toJSON [ patch.operation ];
          }) patches;
        };
      };

      operatorObjects = [
        {
          apiVersion = "v1";
          kind = "Namespace";
          metadata.name = namespace;
        }
        {
          apiVersion = "v1";
          kind = "ServiceAccount";
          metadata = {
            name = operator;
            inherit namespace;
          };
        }
        {
          apiVersion = "rbac.authorization.k8s.io/v1";
          kind = "ClusterRoleBinding";
          metadata.name = operator;
          roleRef = {
            apiGroup = "rbac.authorization.k8s.io";
            kind = "ClusterRole";
            name = "cluster-admin";
          };
          subjects = [
            {
              kind = "ServiceAccount";
              name = operator;
              inherit namespace;
            }
          ];
        }
        {
          apiVersion = "apps/v1";
          kind = "Deployment";
          metadata = {
            name = operator;
            inherit namespace;
          };
          spec = {
            replicas = 1;
            selector.matchLabels.app = operator;
            template = {
              metadata.labels.app = operator;
              spec = {
                serviceAccountName = operator;
                securityContext = {
                  runAsNonRoot = true;
                  seccompProfile.type = "RuntimeDefault";
                };
                containers = [
                  {
                    name = "manager";
                    image = operatorImage;
                    imagePullPolicy = "IfNotPresent";
                    args = [ "--web-server-port=0" ];
                    env = [
                      {
                        name = "RUNTIME_NAMESPACE";
                        value = namespace;
                      }
                    ];
                    ports = [
                      {
                        name = "http-metrics";
                        containerPort = 8080;
                      }
                      {
                        name = "http";
                        containerPort = 8081;
                      }
                    ];
                    livenessProbe = {
                      httpGet = {
                        path = "/healthz";
                        port = "http";
                      };
                      initialDelaySeconds = 15;
                      periodSeconds = 20;
                    };
                    readinessProbe.httpGet = {
                      path = "/readyz";
                      port = "http";
                    };
                    resources = {
                      requests = {
                        cpu = "10m";
                        memory = "64Mi";
                      };
                      limits.memory = "1Gi";
                    };
                    securityContext = {
                      allowPrivilegeEscalation = false;
                      readOnlyRootFilesystem = true;
                      capabilities.drop = [ "ALL" ];
                    };
                    # It renders Flux's manifests there.
                    volumeMounts = [
                      {
                        name = "temp";
                        mountPath = "/tmp";
                      }
                    ];
                  }
                ];
                volumes = [
                  {
                    name = "temp";
                    emptyDir = { };
                  }
                ];
              };
            };
          };
        }
        # Deleting the FluxInstance deletes Flux and its definitions, and with those
        # every unit and the source: what the units hold stays and follows nothing.
        # A FluxInstance that is disabled goes alone. This stops an accident: a
        # `kubectl delete`, or k3s when its file no longer holds the object. It
        # does not stop who deletes the kind's definition or this policy, which
        # every administrator can, the Flux Operator among them. A deleted
        # namespace flux-system loses Flux all the same and stays "Terminating".
        {
          apiVersion = "admissionregistration.k8s.io/v1";
          kind = "ValidatingAdmissionPolicy";
          metadata.name = "keep-flux";
          spec = {
            matchConstraints.resourceRules = [
              {
                apiGroups = [ "fluxcd.controlplane.io" ];
                apiVersions = [ "*" ];
                operations = [ "DELETE" ];
                resources = [ "fluxinstances" ];
              }
            ];
            validations = [
              {
                expression = "oldObject.metadata.?annotations[?'fluxcd.controlplane.io/reconcile'].orValue('') == 'disabled'";
                message = "deleting the FluxInstance removes Flux; annotate it with fluxcd.controlplane.io/reconcile=disabled first, and Flux stays";
              }
            ];
          };
        }
        {
          apiVersion = "admissionregistration.k8s.io/v1";
          kind = "ValidatingAdmissionPolicyBinding";
          metadata.name = "keep-flux";
          spec = {
            policyName = "keep-flux";
            validationActions = [ "Deny" ];
          };
        }
      ];
    in
    {
      installs = lib.listToAttrs (
        map (
          patch:
          lib.nameValuePair "Deployment ${patch.name}: ${patch.operation.value}" ''
            any(.[]; .kind == "Deployment" and .metadata.name == "${patch.name}"
              and (.spec.template.spec.containers[0] | ${patch.holds}))
          ''
        ) patches
      );

      # k3s applies its files one after another in the order of their names, and
      # again after 15 s those that name a kind it does not know yet.
      bootstrap = {
        # The program that judges what the operator makes is pkgs.flux-web-ui, so
        # it has to be the image's version.
        flux-operator =
          lib.throwIf (!lib.hasSuffix ":v${operatorProgram.version}" operatorImage)
            "modules/kubernetes/images.json pins ${operatorImage}, and pkgs.flux-web-ui is ${operatorProgram.version}"
            (
              pkgs.runCommand "flux-operator.yaml" { } ''
                for file in ${operatorProgram.src}/config/crd/bases/*.yaml; do
                  echo ---
                  cat "$file"
                done > $out
                [ "$(grep -c '^kind: CustomResourceDefinition$' $out)" = 4 ]
                echo --- >> $out
                cat ${writeObjects "flux-operator-objects.yaml" operatorObjects} >> $out
              ''
            );
        # The build fails unless the pinned images are those that the operator's
        # release names for this version of Flux, by tag and digest.
        flux =
          pkgs.runCommand "flux.yaml"
            {
              nativeBuildInputs = [
                pkgs.jq
                pkgs.yq-go
              ];
              components = builtins.toJSON components;
            }
            ''
              yq -o json .images ${operatorProgram.src}/config/data/flux-images/v${version}/upstream-alpine.yaml > released
              jq -r --argjson components "$components" --slurpfile released released '
                map("\(.imageName):\(.finalImageTag)@\(.imageDigest)") as $pinned
                | $components[] as $component | "ghcr.io/fluxcd/\($component)" as $name
                | ([$released[0][] | select(.name == $name) | "\($name):\(.newTag)@\(.digest)"][0] // $name) as $image
                | select($pinned | index($image) | not) | "\($image) is not in images.json"' ${./images.json} | tee missing
              [ ! -s missing ]
              cp ${writeObjects "flux.yaml" [ instance ]} $out
            '';
        flux-sync = writeObjects "flux-sync.yaml" [
          {
            apiVersion = "source.toolkit.fluxcd.io/v1";
            kind = "GitRepository";
            metadata = {
              name = "fleet";
              inherit namespace;
            };
            spec = {
              inherit (config.git) interval url;
              ref.branch = config.git.branch;
            };
          }
          (kustomization "fleet" { path = "./cluster"; })
        ];
      };
      extraFiles."cluster/units.yaml" = writeObjects "units.yaml" (lib.mapAttrsToList unit config.units);
    };
}
