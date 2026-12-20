## MODIFIED Requirements

### Requirement: The clan user instances' machine lists are generated

`flake.clan.inventory.instances.user-{cameron,crs58}.roles.default.machines` SHALL each be `lib.genAttrs (flake.lib.hostsOfAccount "<user>") (_: { })`, with no host named literally in those two files.

#### Scenario: The instances name the same machines

- **WHEN** the two instances' `roles.default.machines` names are read before and after
- **THEN** they are equal, and `rg -n 'roles.default.machines\."' modules/clan/inventory/services/users` finds nothing
