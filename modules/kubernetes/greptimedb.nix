# GreptimeDB as a program from the Nix store, without an image of its own. Its
# users come from the Secret `greptimedb-users`, whose key `users` holds lines
# of `name=password`; the repository holds it encrypted, in the unit `apps`.
_: {
  flake.modules.kubernetes.greptimedb =
    {
      config,
      lib,
      pkgs,
      writeObjects,
      ...
    }:
    {
      options.greptimedb = {
        package = lib.mkPackageOption pkgs "greptimedb" { };
        moveOnUpdate = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Whether a new version must start on a different k3s agent node from the old one. With this enabled, a cluster with a single agent node cannot update.";
        };
      };
      config.units.apps = {
        timeout = "2m";
        dependsOn = [ "nixkube" ];
        decrypt = true;
        files."greptimedb.yaml" = writeObjects "greptimedb.yaml" [
          {
            apiVersion = "v1";
            kind = "Service";
            metadata = {
              name = "greptimedb";
              namespace = "default";
            };
            spec = {
              selector.app = "greptimedb";
              ports = [ { port = 4000; } ];
            };
          }
          {
            apiVersion = "apps/v1";
            kind = "Deployment";
            metadata = {
              name = "greptimedb";
              namespace = "default";
            };
            spec = {
              replicas = 1;
              selector.matchLabels.app = "greptimedb";
              strategy = {
                type = "RollingUpdate";
                rollingUpdate = {
                  maxUnavailable = 0;
                  maxSurge = 1;
                };
              };
              template = {
                metadata.labels.app = "greptimedb";
                spec = {
                  affinity = {
                    nodeAffinity.requiredDuringSchedulingIgnoredDuringExecution.nodeSelectorTerms = [
                      {
                        matchExpressions = [
                          {
                            key = "node-role.kubernetes.io/control-plane";
                            operator = "DoesNotExist";
                          }
                        ];
                      }
                    ];
                  }
                  // lib.optionalAttrs config.greptimedb.moveOnUpdate {
                    podAntiAffinity.requiredDuringSchedulingIgnoredDuringExecution = [
                      {
                        labelSelector.matchLabels.app = "greptimedb";
                        topologyKey = "kubernetes.io/hostname";
                      }
                    ];
                  };
                  containers = [
                    {
                      name = "greptimedb";
                      # nixkube's empty image.
                      image = "ghcr.io/nixidae/nixkube/scratch:1.0.2";
                      imagePullPolicy = "IfNotPresent";
                      command = [
                        "${config.greptimedb.package}/bin/greptime"
                        "standalone"
                        "start"
                        "--http-addr"
                        "0.0.0.0:4000"
                        "--data-home"
                        "/data"
                        "--user-provider"
                        "static_user_provider:file:/secrets/users"
                      ];
                      # GreptimeDB ends when it finds no certificates, and
                      # the empty image has none. nixkube also mounts the
                      # store paths that the pod's text names.
                      env = [
                        {
                          name = "SSL_CERT_FILE";
                          value = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
                        }
                      ];
                      readinessProbe = {
                        httpGet = {
                          path = "/health";
                          port = 4000;
                        };
                        periodSeconds = 2;
                      };
                      # The nodes go on sending connections to an ended
                      # pod until their service rules change. The pod
                      # serves them meanwhile.
                      lifecycle.preStop.sleep.seconds = 5;
                      volumeMounts = [
                        {
                          name = "nix";
                          mountPath = "/nix";
                          subPath = "nix";
                          readOnly = true;
                        }
                        {
                          name = "users";
                          mountPath = "/secrets";
                          readOnly = true;
                        }
                        {
                          name = "data";
                          mountPath = "/data";
                        }
                        {
                          name = "tmp";
                          mountPath = "/tmp";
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
                        volumeAttributes.${pkgs.stdenv.hostPlatform.system} = "${config.greptimedb.package}";
                      };
                    }
                    {
                      name = "users";
                      secret.secretName = "greptimedb-users";
                    }
                    {
                      name = "data";
                      emptyDir = { };
                    }
                    {
                      name = "tmp";
                      emptyDir = { };
                    }
                  ];
                };
              };
            };
          }
        ];
      };
    };
}
