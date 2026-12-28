# What every rented server takes whatever its provider: the provider aspects
# import it. It keeps multicast DNS, UDP 5353, which clan-core's recommended
# defaults open on every NixOS host, out of the ports the firewall opens on
# every interface. A list definition cannot take an element out, so it
# restates the firewall's allInterfaces from that option's own default with
# the one list filtered, and asserts there is a 5353 to remove. Read a
# server's opened ports from allInterfaces.default, not allowedUDPPorts,
# which still holds 5353 (modules/nixos/README.md, "Rented servers").
_: {
  flake.modules.nixos.rented-server =
    {
      config,
      lib,
      options,
      ...
    }:
    let
      mdns = 5353;
      firewall = config.networking.firewall;
    in
    {
      assertions = [
        {
          assertion = lib.elem mdns firewall.allowedUDPPorts;
          message = "${config.networking.hostName}: networking.firewall.allowedUDPPorts does not hold ${toString mdns}, so modules/nixos/rented-server.nix removes nothing; delete its allInterfaces definition";
        }
      ];

      networking.firewall.allInterfaces = lib.mkMerge [
        options.networking.firewall.allInterfaces.default
        {
          default.allowedUDPPorts = lib.mkForce (lib.remove mdns firewall.allowedUDPPorts);
        }
      ];
    };
}
