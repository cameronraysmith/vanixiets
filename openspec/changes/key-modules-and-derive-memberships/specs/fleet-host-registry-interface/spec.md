## ADDED Requirements

### Requirement: The membership resolver agrees with clan's own resolution

`checks.x86_64-linux.inventory-members-agree` SHALL fail evaluation, naming the instance, the role and both lists, when for any instance of `flake.clan.inventory.instances` and any role it declares `flake.lib.inventoryMembers instance role` differs from the machines clan-core resolves for that role in `flake.clan._services`, or when an instance has no resolved counterpart.

#### Scenario: The fleet's inventory agrees with clan

- **WHEN** `checks.x86_64-linux.inventory-members-agree` is built
- **THEN** it succeeds, and its `fleet` case reports no mismatch

#### Scenario: A mutated fixture fails

- **WHEN** the check judges clan's resolution with one member removed from one role, and separately a declared role given an extra tag that a non-member carries against clan's unchanged resolution
- **THEN** each case reports exactly one mismatch naming the instance and role, and a comparator that reported none would fail the check

#### Scenario: The check is sized and placed

- **WHEN** `testSizes.checks` and the check's systems are read
- **THEN** the check exists on x86_64-linux only and declares `inventory-members-agree = { class = "medium"; measured = false; }`

### Requirement: Registry-decided roles are computed

The wifi `default` role SHALL be the enrolled `flake.fleet.hosts` entries of class `nixos` tagged `laptop`; the p2p-ssh-iroh `server` role SHALL be the enrolled entries of class `nixos` whose `cloud` is null; the zerotier `controller` role SHALL select its members by the tag `controller`, with `allowedIps` set on the role. None of the three instance files SHALL name a host.

#### Scenario: The computed members are today's

- **WHEN** `flake.lib.inventoryMembers` is read for wifi `default`, iroh `server` and zerotier `controller` at the parent revision and after the change
- **THEN** they are `[ "pyrite" ]`, `[ "pyrite" ]` and `[ "cinnabar" ]` both times, and cinnabar's and pyrite's toplevel drvPaths are unchanged

#### Scenario: A host with the deciding facts joins without an edit to the instance

- **WHEN** a throwaway tree adds an enrolled NixOS registry entry tagged `laptop` with no cloud record
- **THEN** it is a member of wifi `default` and iroh `server`, and neither instance file changed

#### Scenario: An unenrolled host is not a member

- **WHEN** a throwaway tree adds a NixOS registry entry tagged `laptop` with no `sops/machines/<name>` directory
- **THEN** it is a member of neither wifi `default` nor iroh `server`

### Requirement: Single-host roles name their host

The hermes-agent `default`, omnigraph-access `server`, omnigent `server`, otel-collector `ingress` and nix-builders `dispatcher` roles SHALL name their hosts in their instance files rather than encode them as registry fields.

#### Scenario: The named roles are unchanged

- **WHEN** `flake.lib.inventoryMembers` is read for those five roles before and after the change
- **THEN** they are `[ "cinnabar" ]`, `[ "magnetite" ]`, `[ "magnetite" ]`, `[ "magnetite" ]` and the three dispatchers magnetite, pyrite and stibnite, both times
