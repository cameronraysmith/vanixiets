## MODIFIED Requirements

### Requirement: The correspondence check runs on public data at static cost

`checks.x86_64-linux.sops-correspondence` SHALL exist on x86_64-linux only, under an attribute name that depends on no evaluated host configuration, and SHALL read only `.sops.yaml`, `sops/users/*/key.json`, `sops/machines/*/key.json`, the sops metadata of files under `secrets/`, `sops/secrets/` and `vars/`, `flake.secretRotation.readerKeys` and the static darwin host-key attribute.
It SHALL fail when it finds no anchor, no rule or no file, or a file whose metadata names no age recipient.

#### Scenario: The check runs on the repository as it is
- **WHEN** `nix build .#checks.x86_64-linux.sops-correspondence` runs on a tree satisfying every invariant
- **THEN** it succeeds and its log names the count of anchors, rules and files compared

#### Scenario: The scan is emptied
- **WHEN** a control case runs the scan against a tree with no `secrets/` files
- **THEN** that case fails with the empty-scan message

### Requirement: The correspondence check compares user anchors and clan user keys with login keys

The check SHALL fail when a `.sops.yaml` anchor differs from the `recipient` of the `flake.secretRotation.readerKeys` entry it is named after, or when `sops/users/<u>/key.json` does not list exactly the recipients of the entries whose `clanUsers` name `<u>`.
`sops/users/fleet-deployer/key.json` SHALL instead equal `flake.lib.fleetDeployer.keys.age`.
Any other `sops/users/<u>` that no entry names, and an entry naming a clan user with no `sops/users/<u>`, SHALL fail the check.

**Reason**: each person's key is an independent post-quantum key rather than an image of a login key, so the registry, not ssh-to-age, records what each anchor and clan user must name.

#### Scenario: A user anchor is changed
- **WHEN** a mutant case replaces the `&raquel-user` key with another valid age key
- **THEN** that case fails naming `raquel-user`

#### Scenario: A plugin recipient matches no record
- **WHEN** a mutant case adds an `age1tagpq1…` recipient that no `readerKeys` entry records to `sops/users/crs58/key.json`
- **THEN** that case fails naming `crs58`

#### Scenario: A clan user holds two keys
- **WHEN** two `readerKeys` entries name the same clan user in `clanUsers`, and that user's `key.json` lists both recipients
- **THEN** the check passes for that clan user

#### Scenario: The deployer's clan user key is changed
- **WHEN** a mutant case replaces `sops/users/fleet-deployer/key.json` with another valid age key
- **THEN** that case fails naming `fleet-deployer`

### Requirement: The correspondence check accounts for every anchor

The check SHALL fail when a `.sops.yaml` anchor is not named after a `flake.secretRotation.readerKeys` entry, or when an entry with the `root`, `home`, `ci` or `recovery` role, an enrolled NixOS machine, or a host-key anchor the check names has no anchor.

#### Scenario: An unclassified anchor is added
- **WHEN** a mutant case adds an anchor `&stranger` with a valid age key
- **THEN** that case fails naming `stranger`

#### Scenario: A registered reader has no anchor
- **WHEN** a mutant case adds a `readerKeys` entry with the `home` role and no anchor
- **THEN** that case fails naming the entry

## ADDED Requirements

### Requirement: The correspondence check compares post-quantum and plugin recipients as recorded

The check SHALL compare every anchor and clan user key with the registry as the recipient string is recorded, with no conversion, so a post-quantum (`age1pq1…`) or plugin (`age1tagpq1…`) recipient is judged as a classical one is.

#### Scenario: A post-quantum anchor matches no record
- **WHEN** a mutant case replaces the `&admin-user` key with an `age1pq1…` recipient that no `readerKeys` entry records
- **THEN** that case fails naming `admin-user`

### Requirement: The correspondence check holds a key to the files its entry declares

When a `flake.secretRotation.readerKeys` entry declares `reads`, a list of repository-relative paths, the check SHALL fail when an encrypted file under `secrets/`, `sops/secrets/` or `vars/` that the list does not name carries the entry's recipient in its sops metadata, or when a file the list names does not.

**Reason**: a key with a narrow role, such as a home key that also deploys one host, must read only the files that role needs, while the root and recovery keys read every file.

#### Scenario: The key is added to a third file
- **WHEN** a mutant case declares a key's `reads` as the files that name it and then adds its recipient to one more file
- **THEN** that case fails naming the key and that file

#### Scenario: A declared file does not name the key
- **WHEN** a mutant case adds to a key's `reads` a file whose metadata does not name it
- **THEN** that case fails naming the key and that file
