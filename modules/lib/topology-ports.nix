# flake.lib.topologyPorts: the judge that holds the hand-written record of
# what a host opens (flake.lib.fleetTopology.model.opened, from
# topologyFacts and topologyRolePorts) to the host's evaluated firewall, in
# both directions, and topologyNotStarted to its units. It judges a host the
# record declares, and fails a rented server (a host with a cloud record)
# the record does not declare. It reads networking.firewall.allInterfaces
# .default, the ports opened on every interface; a port opened on one
# interface by its name is outside the comparison, and today those are mesh
# and container interfaces only, never an uplink.
# checks.x86_64-linux.topology-ports runs it over literal fixtures.
{ config, lib, ... }:
let
  rangeText = r: "${toString r.from}-${toString r.to}";

  # One message per element on one side only.
  compare =
    {
      name,
      kind,
      show,
      declared,
      evaluated,
    }:
    map (
      p:
      "${name}'s firewall opens ${kind} ${show p} on every interface, which flake.lib.topologyFacts and topologyRolePorts do not declare"
    ) (lib.subtractLists declared evaluated)
    ++ map (
      p:
      "flake.lib.topologyFacts or topologyRolePorts declares ${kind} ${show p} on ${name}, which its firewall does not open on every interface"
    ) (lib.subtractLists evaluated declared);

  problems =
    {
      name,
      opened,
      rented,
      firewall,
      declaredServices,
      notStarted,
      startedUnits,
    }:
    if opened == null then
      lib.optional rented "${name} is a rented server with no entry in flake.lib.topologyFacts; declare it, with `services = [ ]` when it serves nothing"
    else
      lib.concatMap compare [
        {
          inherit name;
          kind = "TCP";
          show = toString;
          declared = opened.tcp;
          evaluated = firewall.allowedTCPPorts;
        }
        {
          inherit name;
          kind = "UDP";
          show = toString;
          declared = opened.udp;
          evaluated = firewall.allowedUDPPorts;
        }
        {
          inherit name;
          kind = "TCP range";
          show = rangeText;
          declared = [ ];
          evaluated = firewall.allowedTCPPortRanges;
        }
        {
          inherit name;
          kind = "UDP range";
          show = rangeText;
          declared = opened.udpRanges;
          evaluated = firewall.allowedUDPPortRanges;
        }
      ]
      ++ lib.concatLists (
        lib.mapAttrsToList (
          label: units:
          lib.optional (lib.elem label declaredServices) "flake.lib.topologyNotStarted lists ${label} on ${name}, which flake.lib.topologyFacts also declares there"
          ++ map (
            unit:
            "${name} starts ${unit}, but flake.lib.topologyNotStarted lists ${label} as not started there; declare it in flake.lib.topologyFacts"
          ) (lib.intersectLists units startedUnits)
        ) notStarted
      );

  failures =
    name: hostConfig:
    let
      inherit (config.flake.lib.fleetTopology) model;
      notStarted = config.flake.lib.topologyNotStarted.${name} or { };
    in
    problems {
      inherit name notStarted;
      opened = model.opened.${name} or null;
      rented = (config.flake.lib.hosts.${name}.cloud or null) != null;
      firewall = hostConfig.networking.firewall.allInterfaces.default;
      declaredServices = map (s: s.name) (model.facts.${name} or { services = [ ]; }).services;
      startedUnits = lib.filter (unit: hostConfig.systemd.services.${unit}.enable or false) (
        lib.concatLists (lib.attrValues notStarted)
      );
    };
in
{
  flake.lib.topologyPorts = {
    inherit problems failures;
  };

  fleetObligations.topologyPorts = {
    classes = [ "nixos" ];
    inherit failures;
  };
}
