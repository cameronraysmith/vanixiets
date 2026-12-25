# Two clients of the program, `steady` and `other`, and the policy that says which
# of them may ask it.
_: {
  flake.modules.kubernetes.vm-test-asking =
    {
      config,
      lib,
      pkgs,
      writeObjects,
      ...
    }:
    let
      cfg = config.testAsking;

      # One line each half second: the time, then the HTTP status or curl's exit
      # code. Cilium drops what a policy refuses, which curl reports as 28, no
      # answer in time; 7 is a program that does not listen, 6 a name not found.
      client = pkgs.writeShellScript "ask" ''
        while :; do
          code=$(${lib.getExe pkgs.curl} -s -m 2 -o /dev/null -w '%{http_code}' "$1") || code=exit-$?
          echo "$(${pkgs.coreutils}/bin/date +%s) $code"
          ${pkgs.coreutils}/bin/sleep 0.5
        done
      '';

      deployment = name: {
        apiVersion = "apps/v1";
        kind = "Deployment";
        metadata = {
          inherit name;
          namespace = "default";
        };
        spec = {
          replicas = 1;
          selector.matchLabels.client = name;
          template = {
            metadata.labels.client = name;
            spec = {
              # Never the program's node, which is an agent.
              nodeSelector."node-role.kubernetes.io/control-plane" = "true";
              terminationGracePeriodSeconds = 1;
              containers = [
                {
                  name = "ask";
                  image = "ghcr.io/nixidae/nixkube/scratch:1.0.2";
                  imagePullPolicy = "IfNotPresent";
                  command = [
                    "${client}"
                    "http://greptimedb.default.svc.cluster.local:4000/health"
                  ];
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
                    volumeAttributes.${pkgs.stdenv.hostPlatform.system} = "${client}";
                  };
                }
              ];
            };
          };
        };
      };
    in
    {
      options.testAsking.allowed = lib.mkOption {
        type = lib.types.nullOr (
          lib.types.listOf (
            lib.types.enum [
              "steady"
              "other"
            ]
          )
        );
        default = null;
        description = "The clients that the policy lets ask, or null for no policy.";
      };
      config.units.apps.files = {
        "clients.yaml" = writeObjects "clients.yaml" [
          (deployment "steady")
          (deployment "other")
        ];
      }
      // lib.optionalAttrs (cfg.allowed != null) {
        "policy.yaml" = writeObjects "policy.yaml" [
          {
            apiVersion = "cilium.io/v2";
            kind = "CiliumNetworkPolicy";
            metadata = {
              name = "who-may-ask";
              namespace = "default";
            };
            spec = {
              endpointSelector.matchLabels.app = "greptimedb";
              ingress = [
                {
                  fromEndpoints = map (name: { matchLabels.client = name; }) cfg.allowed;
                  toPorts = [
                    {
                      ports = [
                        {
                          port = "4000";
                          protocol = "TCP";
                        }
                      ];
                    }
                  ];
                }
                # The kubelet's probes, and the test driver's requests. A plain
                # NetworkPolicy cannot name the nodes under Cilium.
                {
                  fromEntities = [
                    "host"
                    "remote-node"
                  ];
                }
              ];
            };
          }
        ];
      };
    };
}
