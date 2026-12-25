# A cluster that takes everything after Flux and its network from a Git branch
# and runs programs from the Nix store. The directory's name is the cluster's.
{ config, lib, ... }:
let
  inherit (config.flake.modules) kubernetes;
in
{
  flake.modules.kubernetes."clusters/${baseNameOf ./.}" = {
    imports = [
      kubernetes.flux
      kubernetes.cilium
      kubernetes.nixkube
      kubernetes.greptimedb
    ];
    cache = {
      url = lib.mkDefault "https://cache.nixos.org";
      publicKey = lib.mkDefault "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY=";
    };
  };
}
