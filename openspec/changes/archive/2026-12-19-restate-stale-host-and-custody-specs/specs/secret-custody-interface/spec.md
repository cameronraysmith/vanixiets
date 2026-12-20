## MODIFIED Requirements

### Requirement: The correspondence check runs on public data at static cost

`checks.x86_64-linux.sops-correspondence` SHALL exist on x86_64-linux only, under an attribute name that depends on no evaluated host configuration, and SHALL read only `.sops.yaml`, `sops/users/*/key.json`, `sops/machines/*/key.json`, sops metadata under `secrets/`, `sops/secrets/` and `vars/`, `flake.secretRotation.readerKeys`, the enrolled NixOS hosts and `flake.lib.fleetDeployer`.
It SHALL fail when it finds no anchor, no rule or no file.

#### Scenario: The check runs on the repository as it is
- **WHEN** `nix build .#checks.x86_64-linux.sops-correspondence` runs on a tree satisfying every invariant
- **THEN** it succeeds and its log names the count of anchors, rules and files compared

#### Scenario: The scan is emptied
- **WHEN** a control case runs the scan against a tree with no `secrets/` files
- **THEN** that case fails with the empty-scan message

### Requirement: The correspondence check compares user anchors and clan user keys with login keys

The check SHALL fail when a `.sops.yaml` anchor differs from the `recipient` of the `flake.secretRotation.readerKeys` entry it is named after, or when `sops/users/<u>/key.json` does not list exactly the recipients of the entries whose `clanUsers` name `<u>`; `sops/users/fleet-deployer/key.json` SHALL instead equal `flake.lib.fleetDeployer.keys.age`.
It compares no login key and no host key.

#### Scenario: A user anchor is changed
- **WHEN** a mutant case replaces the `&raquel-user` key with another valid age key
- **THEN** that case fails naming `raquel-user`

### Requirement: The correspondence check accounts for every anchor

The check SHALL fail when a `.sops.yaml` anchor is not named after a `flake.secretRotation.readerKeys` entry, or when an entry with the `root`, `home`, `ci` or `recovery` role or an enrolled NixOS machine has no anchor.

#### Scenario: An unclassified anchor is added
- **WHEN** a mutant case adds an anchor `&stranger` with a valid age key
- **THEN** that case fails naming `stranger`
