## MODIFIED Requirements

### Requirement: flake.fleet.hosts holds one typed entry per fleet member

The flake SHALL declare `options.flake.fleet.hosts` in `modules/lib/hosts.nix` as `attrsOf (submodule …)`, with one entry for each of the twelve fleet members.
Each entry SHALL carry the declared fields `system`, `endpoints`, `deployUser`, `services`, `zerotier`, `primaryUser`, `memory`, `nixClassic`, `machineCheck` and `stateVersion`, with the types and default given in this requirement's scenarios.

#### Scenario: The option's entries are listed

- **WHEN** `nix eval .#fleet.hosts --apply builtins.attrNames` runs
- **THEN** it lists argentum, blackphos, cinnabar, electrum, galena, magnetite, pixel11, pixel7, pyrite, rosegold, scheelite and stibnite

#### Scenario: The declared fields have their types

- **WHEN** the option's submodule is read
- **THEN** `system` is `nullOr (enum [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ])`, `endpoints` and `services` are `listOf str`, `deployUser` is `nullOr str`, `zerotier` is `nullOr { address : str; memberId : str; }` with default `null`, `primaryUser` is `nullOr (enum (attrNames flake.users))`, `memory` is `nullOr (either ints.positive (enum [ "unknown" ]))`, `nixClassic` is `bool`, `machineCheck` is `enum [ "build" "evaluate" ]` with default `"build"`, and `stateVersion` is `nullOr (either ints.positive str)`

#### Scenario: A reserved name is no ZeroTier member

- **WHEN** `flake.lib.hosts.blackphos.zerotier` is evaluated while no machine has taken the name
- **THEN** it is null, and no `blackphos.zt` name appears in `flake.lib.ztRecords`, in any host's `programs.ssh.knownHosts` or in any home's ssh blocks

### Requirement: The ZeroTier controller's allowedIps is derived from class

The cinnabar controller's `allowedIps` SHALL be the `zerotier.address` of every `flake.fleet.hosts` entry whose class is `darwin` or `android` and whose `zerotier` is not null, in attribute-name order.

#### Scenario: The admitted addresses are the same six

- **WHEN** the setting is read before and after the registry was typed, while blackphos still carried a ZeroTier address
- **THEN** the two lists hold the same six addresses, and differ only in order

#### Scenario: Only the declared derivations change

- **WHEN** `just drv-diff <parent> <tip> openspec/changes/type-the-fleet-host-registry/drv-delta.txt` runs
- **THEN** it exits 0: `nixos.cinnabar`, `checks.x86_64-linux.nixos-cinnabar`, `checks.x86_64-linux.eval-fleet-topology`, `checks.x86_64-linux.fleet-topology-fresh` and `checks.x86_64-linux.fleet-alert` changed, every check that builds or consumes the docs package changed on each system it is declared for, `checks.x86_64-linux.eval-inventory-members` was added, and no other dumped attribute differs outside the oracle's base allow-list

#### Scenario: A non-member is not admitted

- **WHEN** the setting is read with blackphos's `zerotier` null
- **THEN** it holds the addresses of argentum, pixel11, pixel7, rosegold and stibnite, and cinnabar's `zerotier-autoaccept-zerotier` script differs from the one with blackphos's former address only by that address's allow line
