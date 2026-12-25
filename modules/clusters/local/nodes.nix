# The cluster's machines: a server and any number of agents. The host that
# imports one says where the repository is (`vanixiets.cluster.git.url`), the
# names' domain (`vanixiets.cluster.gateway.domain`), k3s's token and, for an
# agent, the server's address.
{ config, ... }:
let
  inherit (config.flake) modules;
  name = baseNameOf ./.;
  node = {
    imports = map (part: modules.nixos."cluster-${part}") [
      "node"
      "cilium"
      "nixkube"
      "gateway"
      "cert-manager"
      "step-ca"
      "servicelb"
      "local-path"
    ];
    vanixiets.cluster.imports = [ modules.kubernetes."clusters/${name}" ];
    # Cilium's health checks between the nodes.
    networking.firewall.allowedTCPPorts = [ 4240 ];
  };
in
{
  flake.modules.nixos."cluster-${name}-server" =
    { pkgs, ... }:
    {
      imports = [ node ];
      environment = {
        systemPackages = [ pkgs.kubectl ];
        sessionVariables.KUBECONFIG = "/etc/rancher/k3s/k3s.yaml";
      };
      services.k3s = {
        role = "server";
        disable = [
          "metrics-server"
          "traefik"
        ];
      };
    };

  flake.modules.nixos."cluster-${name}-agent" = {
    imports = [ node ];
    services.k3s.role = "agent";
  };
}
