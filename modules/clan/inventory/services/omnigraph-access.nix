# cameron's own omnigraph identity (clan/services/omnigraph-access/): magnetite
# serves it, and the hosts whose cameron or crs58 home reaches the server with
# it are the client role, the one list of where the token is delivered. The
# other hosts carrying that home (blackphos, cinnabar, electrum, galena,
# scheelite) keep the secure-store source and get no token.
# flake.lib.omnigraphAccess.problems, asserted by the machine checks, holds
# every client to a host of the person.
{ lib, ... }:
let
  person = "cameron";
in
{
  flake.clan.inventory.instances.omnigraph-access = {
    module = {
      name = "omnigraph-access";
      input = "self";
    };

    roles.server = {
      machines.magnetite = { };
      settings = { inherit person; };
    };

    roles.client = {
      machines = lib.genAttrs [
        "argentum"
        "magnetite"
        "pyrite"
        "rosegold"
        "stibnite"
      ] (_: { });
      settings = { inherit person; };
    };
  };
}
