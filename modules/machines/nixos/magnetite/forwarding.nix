# This host routes nothing: it forwards no packet between its networks and
# follows no ICMP redirect.
{ ... }:
{
  flake.modules.nixos."machines/nixos/magnetite" =
    { config, lib, ... }:
    let
      forwards = lib.filterAttrs (
        name: value:
        builtins.match "net[./]ipv[46][./].*forward(ing)?" name != null
        && !(lib.elem value [
          null
          false
          0
          "0"
        ])
      ) config.boot.kernel.sysctl;
      forwardingNetworks = lib.filterAttrs (
        _: network:
        network.enable
        && lib.any (key: network.networkConfig ? ${key}) [
          "IPForward"
          "IPMasquerade"
          "IPv4Forwarding"
          "IPv6Forwarding"
        ]
      ) config.systemd.network.networks;
    in
    {
      # A host that does not forward follows a redirect if either `all` or the
      # interface says so (IPv6: the interface alone), hence every interface.
      # The kernel turns redirects on again as it turns forwarding off, so they
      # come second: NixOS writes the keys sorted, and `/` sorts after `.`.
      boot.kernel.sysctl = {
        "net.ipv4.conf.all.forwarding" = 0;
        "net.ipv4.conf.default.forwarding" = 0;
        "net/ipv4/conf/*/accept_redirects" = 0;
        "net/ipv6/conf/*/accept_redirects" = 0;
      };

      # A module that needs forwarding sets it at a priority above a plain
      # definition, and would win without a word.
      assertions = [
        {
          assertion = forwards == { } && forwardingNetworks == { };
          message = "magnetite routes nothing, but forwarding is set by ${
            lib.concatStringsSep ", " (lib.attrNames forwards ++ lib.attrNames forwardingNetworks)
          }";
        }
      ];
    };
}
