# The Gateway API's definitions. Cilium's operator looks for them once, when it
# starts, and runs no gateway without them. k3s applies its files one after
# another in the order of their names, and `cilium-gateway-api.yaml` comes
# before `cilium.yaml`.
{ inputs, ... }:
{
  flake.modules.kubernetes.gateway-api =
    { lib, pkgs, ... }:
    let
      directory = "${inputs.gateway-api-src}/config/crd/standard";
    in
    {
      bootstrap.cilium-gateway-api = pkgs.runCommand "gateway-api.yaml" { } ''
        for file in ${directory}/*.yaml; do
          echo ---
          cat "$file"
        done > $out
        grep -q 'name: gatewayclasses.gateway.networking.k8s.io' $out
      '';
    };
}
