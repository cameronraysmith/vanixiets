# cameron's own omnigraph identity (clan/services/omnigraph-access/): magnetite
# serves it. The client role, the one list of where the token is delivered, is
# computed: the hosts holding an attachment of the person (its account or an
# alias of it, flake.fleet.hosts.<host>.users) marked `omnigraphClient`. The
# person's unmarked homes keep the secure-store source and get no token.
# flake.lib.omnigraphAccess.problems, asserted by the machine checks, fails a
# mark no instance's person holds, which this computation would drop.
{ config, lib, ... }:
let
  inherit (config.flake.lib) accountOf;
  person = "cameron";
  marksPerson =
    account: attachment: attachment.omnigraphClient && accountOf account == accountOf person;
  clients = lib.attrNames (
    lib.filterAttrs (_: host: lib.filterAttrs marksPerson host.users != { }) config.flake.fleet.hosts
  );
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
      machines = lib.genAttrs clients (_: { });
      settings = { inherit person; };
    };
  };

  flake.secretRotation.secrets."vars:crs58-omnigraph-token" = {
    origin = "generated";
    place = "clan";
    procedure = "regenerate";
    class = "service-shared";
  };
}
