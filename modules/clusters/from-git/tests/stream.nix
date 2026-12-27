# A program that serves an event log as server-sent events, and two clients: one
# names the last event it saw when it connects again, as a browser does, the
# other does not and shows what that loses. The test asks for an event of the
# old pod more than 3 s after it was told to stop. That moment is known in whole
# seconds, rounded down, so what the test shows is more than 2 s.
#
# Limits: the clients
# are stream-client.py's own loop, the event log is a file with one writer that is
# never pruned, and both revisions are the same program under another number.
_: {
  flake.modules.kubernetes.vm-test-stream =
    {
      config,
      lib,
      pkgs,
      writeObjects,
      ...
    }:
    let
      cfg = config.testStream;

      # A Deployment of one pod whose container runs a command from the Nix store,
      # mounted by nixkube into an empty image. nixkube also mounts every store path
      # that the pod's text names.
      deployment =
        {
          name,
          package,
          command,
          labels,
          container ? { },
          pod ? { },
        }:
        {
          apiVersion = "apps/v1";
          kind = "Deployment";
          metadata = {
            inherit name;
            namespace = "default";
          };
          spec = {
            replicas = 1;
            selector.matchLabels = labels;
            strategy = {
              type = "RollingUpdate";
              rollingUpdate = {
                maxUnavailable = 0;
                maxSurge = 1;
              };
            };
            template = {
              metadata = { inherit labels; };
              spec = {
                containers = [
                  (
                    {
                      inherit name command;
                      image = "ghcr.io/nixidae/nixkube/scratch:1.0.2";
                      imagePullPolicy = "IfNotPresent";
                      volumeMounts = [
                        {
                          name = "nix";
                          mountPath = "/nix";
                          subPath = "nix";
                          readOnly = true;
                        }
                      ];
                    }
                    // container
                  )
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
              }
              // pod;
            };
          };
        };
      python = lib.getExe pkgs.python3;

      client =
        name: mode:
        deployment {
          inherit name;
          package = pkgs.python3;
          labels.client = name;
          command = [
            python
            "${./stream-client.py}"
            "http://stream.default.svc.cluster.local/events"
            mode
          ];
          pod = {
            nodeSelector."node-role.kubernetes.io/control-plane" = "true";
            terminationGracePeriodSeconds = 1;
          };
        };
    in
    {
      options.testStream = {
        eventsUrl = lib.mkOption {
          type = lib.types.str;
          description = "Where the program reads the event log.";
        };
        revision = lib.mkOption {
          type = lib.types.str;
          default = "1";
          description = "The revision that the program reports with each event.";
        };
      };
      config.units.apps.files = {
        "stream.yaml" = writeObjects "stream.yaml" [
          {
            apiVersion = "v1";
            kind = "Service";
            metadata = {
              name = "stream";
              namespace = "default";
            };
            spec = {
              selector.app = "stream";
              ports = [
                {
                  port = 80;
                  targetPort = 8000;
                }
              ];
            };
          }
          (deployment {
            name = "stream";
            package = pkgs.python3;
            labels.app = "stream";
            command = [
              python
              "${./stream-server.py}"
              cfg.eventsUrl
            ];
            container = {
              env = [
                {
                  name = "POD";
                  valueFrom.fieldRef.fieldPath = "metadata.name";
                }
                {
                  name = "REVISION";
                  value = cfg.revision;
                }
              ];
              readinessProbe = {
                httpGet = {
                  path = "/health";
                  port = 8000;
                };
                periodSeconds = 2;
              };
              lifecycle.preStop.sleep.seconds = 5;
            };
            # Each revision runs on the agent that does not run the one before.
            pod.affinity = {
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
              podAntiAffinity.requiredDuringSchedulingIgnoredDuringExecution = [
                {
                  labelSelector.matchLabels.app = "stream";
                  topologyKey = "kubernetes.io/hostname";
                }
              ];
            };
          })
        ];
        "stream-clients.yaml" = writeObjects "stream-clients.yaml" [
          (client "resuming" "resume")
          (client "forgetful" "forget")
        ];
      };
    };
}
