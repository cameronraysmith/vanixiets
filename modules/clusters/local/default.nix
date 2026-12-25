# The cluster for work on one's own machines: names with certificates of a local
# authority, a gateway that leads to GreptimeDB's page, and all of it taken from
# Git by Flux. Its Secrets are in the repository, encrypted, and not here: those
# of GreptimeDB (unit `apps`) and step-ca (unit `step-ca`).
{ config, lib, ... }:
let
  inherit (config.flake.modules) kubernetes;
  authority = ../../../kubernetes/clusters/local/pki;
in
{
  flake.modules.kubernetes."clusters/${baseNameOf ./.}" = {
    imports = [
      kubernetes.flux
      kubernetes.gateway-api
      kubernetes.cilium
      kubernetes.sslip
      kubernetes.cert-manager
      kubernetes.step-ca
      kubernetes.acme-issuer
      kubernetes.gateway
      kubernetes.nixkube
      kubernetes.greptimedb
      kubernetes.greptimedb-route
      kubernetes.flux-page
    ];
    cache = {
      url = lib.mkDefault "https://cache.nixos.org";
      publicKey = lib.mkDefault "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY=";
    };
    step-ca = {
      rootCertificate = "${authority}/root_ca.crt";
      intermediateCertificate = "${authority}/intermediate_ca.crt";
    };
    gateway = {
      # The address of the node on its owner's machine.
      domain = lib.mkDefault "192.168.100.3.sslip.io";
      # A name that no route serves.
      hosts.test = "test-cert-tls";
    };
    # One agent has to hold the old pod and the new.
    greptimedb.moveOnUpdate = false;
    cilium.values = {
      healthChecking = true;
      endpointHealthChecking.enabled = true;
      # Hubble on each node's own socket, without its certificates, which Helm
      # would make anew at every rendering.
      hubble = {
        enabled = true;
        listenAddress = "";
        tls.enabled = false;
      };
    };
  };
}
