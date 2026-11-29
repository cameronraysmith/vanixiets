## MODIFIED Requirements

### Requirement: A302 — clan's inventory makes a machine a member of a service role when it is named in the role or carries one of its tags, and the tag all matches every machine

It is true of clan-core's inventory at the revision this repository locks, independent of what this fleet runs, that an instance's role has as members the machines named under its `machines` and every inventory machine carrying any tag listed under its `tags`, with the tag `all` matching every inventory machine.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: clan-core's own inventory tests declare `roles.peer.tags.all = { }` to place every machine in a role (`lib/inventory/distributed-service/tests/default.nix:267,321`, read 2026-11-26); `modules/lib/fleet-topology.nix:89-98` restates the rule and its committed topology files agree with the deployed roles. clan-core resolves each role with `clanLib.inventory.resolveTags` (`lib/inventory/default.nix:15`), called from `modules/clan/distributed-services.nix:46` at the locked revision `78d5de23`, which unions the role's named machines with the inventory machines carrying each of its tags. `checks.x86_64-linux.inventory-members-agree` compares that resolution with the repository's restatement for every inventory instance and role, and is this assumption's monitor.

#### Scenario: Read on 2026-11-26

- **WHEN** clan-core's inventory tests and fleet-topology's rule were read on 2026-11-26
- **THEN** both agreed with the rule as stated

#### Scenario: clan changes role resolution

- **WHEN** a clan-core update adds a membership source (for example tags matched by pattern), drops `all`, or lets a role exclude a tagged machine
- **THEN** this assumption is void; the `fleet-host-registry` requirement `Membership in a service role is decided by one rule` loses its discharge until the resolver is restated against clan's new rule

#### Scenario: the equivalence check fails on the fleet

- **WHEN** `checks.x86_64-linux.inventory-members-agree` reports a mismatch in its `fleet` case after a clan-core update, with the repository's restatement unchanged
- **THEN** this assumption is void for the new revision; the `fleet-host-registry` requirement `Membership in a service role is decided by one rule` loses its discharge until the restatement agrees with clan's resolution again
