# checks.x86_64-linux.inventory-members-agree: flake.lib.inventoryMembers
# (modules/lib/inventory-members.nix) restates clan-core's role-membership
# rule so that readers need not force clan's evaluation. This check holds
# the restatement to clan-core's own resolution: for every instance of
# flake.clan.inventory.instances and every role it declares, the members
# the restatement gives must equal the machine names clan-core resolves at
# flake.clan._services.allServices.<input>-<module>.instances.<instance>
# .roles.<role>.machines, and every instance must have a resolved
# counterpart. clan-core resolves a role's machines with
# clanLib.inventory.resolveTags (lib/inventory/default.nix), which
# modules/clan/distributed-services.nix applies to each instance role's
# declared machines and tags.
# `_services` is clan-core's internal API: a clan bump that moves it fails
# this check at evaluation, as a bump that changes the rule fails its
# `fleet` case.
#
# The `fleet` case judges the fleet's declared inventory against clan's
# resolution and yields no mismatch. The `resolvedDropsMember` case judges it
# against clan's resolution with one member dropped from one role. The
# `declaredGainsTag` case gives a declared role an extra tag that a non-member
# carries and judges it against clan's unchanged resolution. These last two
# yield one mismatch each, so the comparator is shown to see a difference from
# either side.
#
# modules/lib/inventory-members.nix stays as it is: its nix-unit tests and
# fleet-topology's import it by store path, so editing it would change those
# checks' derivations too.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      inherit (self.clan.inventory) instances;
      resolved = self.clan._services.allServices;

      # clan-core's grouping key for an instance's service module.
      serviceId =
        instance:
        (if instance.module.input == null then "<clan-core>" else instance.module.input)
        + "-"
        + instance.module.name;

      sorted = names: lib.sort lib.lessThan names;

      mismatches =
        {
          instances,
          resolved,
          ...
        }:
        lib.concatLists (
          lib.mapAttrsToList (
            name: instance:
            let
              id = serviceId instance;
              counterpart = resolved.${id}.instances.${name} or null;
            in
            if counterpart == null then
              [ "instance ${name}: clan resolves no ${id} instance of that name" ]
            else
              lib.concatMap (
                role:
                let
                  ours = self.lib.inventoryMembers instance role;
                  clans = sorted (builtins.attrNames (counterpart.roles.${role}.machines or { }));
                in
                lib.optional (ours != clans)
                  "instance ${name} role ${role}: flake.lib.inventoryMembers gives ${builtins.toJSON ours}, clan resolves ${builtins.toJSON clans}"
              ) (builtins.attrNames (instance.roles or { }))
          ) instances
        );

      dropped = lib.updateManyAttrsByPath [
        {
          path = [
            "clan-core-emergency-access"
            "instances"
            "emergency-access"
            "roles"
            "default"
            "machines"
          ];
          update = machines: removeAttrs machines [ (builtins.head (builtins.attrNames machines)) ];
        }
      ] resolved;

      gainedTag = lib.recursiveUpdate instances {
        hermes-agent.roles.default.tags.laptop = { };
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.inventory-members-agree.class = "small";
      checks.inventory-members-agree = self.lib.mkJudgeCheck pkgs {
        name = "inventory-members-agree";
        judge = mismatches;
        cases = {
          fleet = {
            inherit instances resolved;
            problems = 0;
          };
          resolvedDropsMember = {
            inherit instances;
            resolved = dropped;
            problems = 1;
          };
          declaredGainsTag = {
            instances = gainedTag;
            inherit resolved;
            problems = 1;
          };
        };
      };
    };
}
