# Kernel configuration for k3s server
#
# Flake-parts module contributing flake.modules.nixos.k3s-server-kernel
# Imported by k3s-server main module via deferred module composition.
{
  flake.modules.nixos.k3s-server-kernel =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf config.k3s-server.enable {
        # Held back: not nixpkgs' default kernel, because on ARM64 with 6.12
        # packets sent to the BPF "stack" never reached the kernel (ifindex 0,
        # flow 0x0 in cilium monitor).
        # Open: whether 6.18, the default now, has the fault. No result was
        # recorded, and no host enables this module.
        # Next: delete the module if it stays unused, else repeat the test with
        # the default kernel and Cilium's bpf.enableTCX on.
        boot.kernelPackages = pkgs.linuxPackages_latest;

        # Kernel modules for container networking and CNI operation
        boot.kernelModules = [
          "br_netfilter" # Bridge netfilter support for iptables rules on bridged traffic
          "nf_conntrack" # Connection tracking for stateful firewalling
          "overlay" # OverlayFS for container image layers
          "ip_tables" # IPv4 firewall rules
          "ip6_tables" # IPv6 firewall rules
          "ip6table_mangle" # IPv6 packet mangling (required by Cilium)
          "ip6table_raw" # IPv6 raw table access (required by Cilium)
          "ip6table_filter" # IPv6 filtering (required by Cilium)
        ];

        # Sysctl settings for Kubernetes networking
        boot.kernel.sysctl = {
          # IPv4 forwarding for pod networking
          "net.ipv4.ip_forward" = 1;

          # IPv6 forwarding for dual-stack support
          "net.ipv6.conf.all.forwarding" = 1;
          "net.ipv6.conf.default.forwarding" = 1;

          # Bridge traffic passes through iptables for CNI operation
          "net.bridge.bridge-nf-call-iptables" = 1;
          "net.bridge.bridge-nf-call-ip6tables" = 1;

          # Cilium-specific: disable reverse path filtering on lxc interfaces
          "net.ipv4.conf.lxc*.rp_filter" = 0;

          # Kubelet stability: commit memory to prevent OOM killer issues
          "vm.overcommit_memory" = 1;

          # Kubelet stability: auto-reboot on kernel panic after 10 seconds
          "kernel.panic" = 10;

          # Kubelet stability: trigger panic on oops to ensure node reboots
          "kernel.panic_on_oops" = 1;
        };
      };
    };
}
