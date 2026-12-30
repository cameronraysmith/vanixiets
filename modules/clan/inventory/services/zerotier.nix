# The ZeroTier controller, on the host tagged `controller`. No other host runs
# ZeroTier; the fleet's network is tincr (tincr.nix).
{ config, lib, ... }:
let
  # What the controller takes beside clan's own module.
  memberModules = [
    config.flake.modules.nixos.zerotier-mss-clamp
    config.flake.modules.nixos.zerotier-control-port
  ];
in
{
  flake.clan.inventory.instances.zerotier = {
    module = {
      name = "zerotier";
      input = "clan-core";
    };
    # The controller is the one host carrying the `controller` tag (cinnabar);
    # see https://docs.zerotier.com/controller/. Deploy it first to create the
    # network secrets.
    roles.controller.extraModules = memberModules;
    roles.controller.tags.controller = { };
    roles.controller.settings = {
      # External members: every darwin host and phone that is a ZeroTier
      # member, none of which runs the clan zerotier service, in registry name
      # order; addresses and member ids live in flake.fleet.hosts.
      allowedIps = map (h: h.zerotier.address) (
        lib.attrValues (
          lib.filterAttrs (
            _: h:
            h.zerotier != null
            && lib.elem h.class [
              "darwin"
              "android"
            ]
          ) config.flake.fleet.hosts
        )
      );
    };
  };

  flake.secretRotation.secrets =
    let
      members = [
        "cinnabar"
        "electrum"
        "galena"
        "magnetite"
        "pyrite"
        "scheelite"
      ];
      identifier = {
        origin = "generated";
        place = "clan";
        class = "identifier";
      };
    in
    {
      "vars:zerotier-network-zerotier" = identifier;
    }
    // lib.genAttrs (map (m: "vars:zerotier-identity-${m}") members) (_: {
      origin = "generated";
      place = "clan";
      procedure = "unrecorded";
      class = "host-identity";
    })
    // lib.genAttrs (map (m: "vars:zerotier-ip-${m}-zerotier") members) (_: identifier);
}
