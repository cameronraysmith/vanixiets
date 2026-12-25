# cert-manager, which orders a certificate for every listener of a gateway that
# asks for one.
{ config, inputs, ... }:
let
  inherit (config.flake.lib) pinnedImages renderChart;
in
{
  flake.modules.kubernetes.cert-manager =
    { pkgs, writeObjects, ... }:
    let
      namespace = "cert-manager";
      # nixhelm's pin. Its own derivation would evaluate a second nixpkgs.
      pin = import "${inputs.nixhelm}/charts/jetstack/cert-manager";
      chart =
        pkgs.runCommand "cert-manager-chart-${pin.version}"
          {
            nativeBuildInputs = [
              pkgs.cacert
              pkgs.kubernetes-helm
            ];
            outputHashMode = "recursive";
            outputHash = pin.chartHash;
          }
          ''
            HOME=$TMPDIR helm pull --repo ${pin.repo} --version ${pin.version} ${pin.chart} --untar
            mv ${pin.chart} $out
          '';
    in
    {
      units.cert-manager = {
        timeout = "5m";
        files = {
          "namespace.yaml" = writeObjects "namespace.yaml" [
            {
              apiVersion = "v1";
              kind = "Namespace";
              metadata.name = namespace;
            }
          ];
          "cert-manager.yaml" = renderChart {
            inherit pkgs namespace chart;
            name = "cert-manager";
            images = ./images.json;
            values = {
              crds.enabled = true;
              replicaCount = 1;
              webhook = {
                replicaCount = 1;
                timeoutSeconds = 30;
              };
              cainjector.replicaCount = 1;
              # A hook that waits for the webhook. Flux tries a unit again.
              startupapicheck.enabled = false;
              extraArgs = [ "--cluster-resource-namespace=${namespace}" ];
              config = {
                apiVersion = "controller.config.cert-manager.io/v1alpha1";
                kind = "ControllerConfiguration";
                enableGatewayAPI = true;
              };
              resources = {
                requests = {
                  cpu = "50m";
                  memory = "64Mi";
                };
                limits = {
                  cpu = "200m";
                  memory = "256Mi";
                };
              };
            };
          };
        };
      };
    };

  flake.modules.nixos.cluster-cert-manager =
    { pkgs, ... }:
    {
      services.k3s.images = pinnedImages pkgs ./images.json;
    };
}
