# The cluster's machines: a server and any number of agents. The host that
# imports one says where the repository is (`vanixiets.cluster.git.url`), k3s's
# token and, for an agent, the server's address.
{ config, ... }:
let
  inherit (config.flake) modules;
  name = baseNameOf ./.;
  node = {
    imports = [
      modules.nixos.cluster-node
      modules.nixos.cluster-cilium
      modules.nixos.cluster-nixkube
    ];
    vanixiets.cluster.imports = [ modules.kubernetes."clusters/${name}" ];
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
          "local-storage"
          "metrics-server"
          "servicelb"
          "traefik"
        ];
      };
    };

  flake.modules.nixos."cluster-${name}-agent" = {
    imports = [ node ];
    services.k3s.role = "agent";
  };
}
