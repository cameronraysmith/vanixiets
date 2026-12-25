# Cilium in the place of k3s's own network and of kube-proxy: its objects, which
# k3s applies itself because Flux needs a network, and what a node needs. Helm
# renders the chart in a build; easykubenix would read the result back during
# evaluation, which is import-from-derivation.
{ config, inputs, ... }:
let
  flake = config.flake;
in
{
  flake.modules.kubernetes.cilium =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      chart = "${inputs.cilium-src}/install/kubernetes/cilium";
    in
    {
      options.cilium.values = lib.mkOption {
        inherit (pkgs.formats.json { }) type;
        description = "Values of Cilium's chart; a cluster sets those that differ from these defaults.";
      };
      config.cilium.values = lib.mapAttrsRecursive (_: lib.mkDefault) {
        kubeProxyReplacement = true;
        routingMode = "tunnel";
        tunnelProtocol = "geneve";
        ipam.mode = "kubernetes";
        bpf.masquerade = true;
        ipv6.enabled = false;
        operator.replicas = 1;

        # Without kube-proxy the API's Service address does not work yet when
        # Cilium starts. On every k3s node, server or agent, this port leads to it.
        k8sServiceHost = "127.0.0.1";
        k8sServicePort = 6444;

        # Without flannel, k3s's containerd reads these two directories.
        cni.binPath = "/opt/cni/bin";
        cni.confPath = "/etc/cni/net.d";

        # NixOS mounts cgroup2 and the module below sets the sysctls.
        cgroup.autoMount.enabled = false;
        cgroup.hostRoot = "/sys/fs/cgroup";
        sysctlfix.enabled = false;

        # A preloaded image has a tag; images.json holds the digests.
        image.useDigest = false;
        operator.image.useDigest = false;

        hubble.enabled = false;
        envoy.enabled = false;
        l7Proxy = false;
        healthChecking = false;
        endpointHealthChecking.enabled = false;
      };
      config.bootstrap.cilium = flake.lib.checkPins "${chart}/values.yaml" ./images.json (
        pkgs.runCommand "cilium.yaml"
          {
            nativeBuildInputs = [ pkgs.kubernetes-helm ];
            values = builtins.toJSON config.cilium.values;
            passAsFile = [ "values" ];
          }
          ''
            HOME=$TMPDIR helm template cilium ${chart} --namespace kube-system \
              --kube-version ${lib.head (lib.splitString "+" pkgs.k3s.version)} --values "$valuesPath" > $out
          ''
      );
    };

  flake.modules.nixos.cluster-cilium =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      services.k3s.images = flake.lib.pinnedImages pkgs ./images.json;
      # An agent rejects these flags and takes its settings from the server.
      services.k3s.extraFlags = lib.mkIf (config.services.k3s.role == "server") [
        "--flannel-backend=none"
        "--disable-network-policy"
        "--disable-kube-proxy"
      ];
      # NixOS has no /lib/modules, so Cilium's container cannot load a module.
      boot.kernelModules = [
        "overlay"
        "br_netfilter"
        "nf_conntrack"
        "geneve"
        "sch_ingress"
        "cls_bpf"
        "xt_socket"
        "xt_CT"
      ];
      boot.kernel.sysctl = {
        "net.ipv4.ip_forward" = 1;
        "net.ipv4.conf.all.rp_filter" = 0;
        "net.ipv4.conf.lxc*.rp_filter" = 0;
        "net.ipv4.conf.cilium_*.rp_filter" = 0;
      };
      networking = {
        # dhcpcd would give Cilium's interfaces link-local addresses.
        dhcpcd.denyInterfaces = [
          "cilium_*"
          "lxc*"
        ];
        firewall = {
          allowedUDPPorts = [ 6081 ];
          trustedInterfaces = [
            "cilium_+"
            "lxc+"
          ];
          # The firewall's reverse-path rule drops what Cilium redirects.
          checkReversePath = false;
        };
      };
    };
}
