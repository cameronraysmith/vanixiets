# Ports an upstream module opens on every interface that a host keeps closed;
# modules/nixos/README.md, "Cloud servers", says how to add one. This is the only
# definition of allInterfaces: a second restatement of its default would
# double the port ranges. Read a host's opened ports from it, because
# allowedTCPPorts and allowedUDPPorts still hold the closed ones.
_: {
  flake.modules.nixos.closed-ports =
    {
      config,
      lib,
      options,
      ...
    }:
    let
      closed = config.vanixiets.closedPorts;
      inherit (config.networking) firewall;
      unopened =
        option: ports:
        map (port: {
          assertion = lib.elem port firewall.${option};
          message = "${config.networking.hostName}: networking.firewall.${option} does not hold ${toString port}, so vanixiets.closedPorts closes nothing; delete the entry";
        }) ports;
      reopened =
        option: ports:
        map (
          port:
          let
            covers = range: range.from <= port && port <= range.to;
            opens =
              opened:
              lib.elem port opened.${option} || lib.any covers opened."${lib.removeSuffix "s" option}Ranges";
            interfaces = lib.attrNames (lib.filterAttrs (_: opens) firewall.allInterfaces);
          in
          {
            assertion = interfaces == [ ];
            message = "${config.networking.hostName}: vanixiets.closedPorts closes ${toString port}, but networking.firewall.${option} or its ranges open it on ${lib.concatStringsSep ", " interfaces}";
          }
        ) ports;
      portList =
        description:
        lib.mkOption {
          type = lib.types.listOf lib.types.port;
          default = [ ];
          inherit description;
        };
    in
    {
      options.vanixiets.closedPorts = {
        tcp = portList "TCP ports to remove from the ports that the firewall opens on every interface.";
        udp = portList "UDP ports to remove from the ports that the firewall opens on every interface.";
      };

      config = {
        assertions =
          lib.concatMap (check: check "allowedTCPPorts" closed.tcp ++ check "allowedUDPPorts" closed.udp)
            [
              unopened
              reopened
            ];

        networking.firewall.allInterfaces = lib.mkMerge [
          options.networking.firewall.allInterfaces.default
          {
            default = {
              allowedTCPPorts = lib.mkForce (lib.subtractLists closed.tcp firewall.allowedTCPPorts);
              allowedUDPPorts = lib.mkForce (lib.subtractLists closed.udp firewall.allowedUDPPorts);
            };
          }
        ];
      };
    };
}
