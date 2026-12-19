## MODIFIED Requirements

### Requirement: The correspondence check runs on public data at static cost

`checks.x86_64-linux.sops-correspondence` SHALL exist on x86_64-linux only, under an attribute name that depends on no evaluated host configuration, SHALL read only `.sops.yaml`, `sops/users/*/key.json`, `sops/machines/*/key.json`, sops metadata of files under `secrets/` and user `meta.sshKeys`, and SHALL fail when it finds no anchor, no rule or no file.

#### Scenario: The check runs on the repository as it is
- **WHEN** `nix build .#checks.x86_64-linux.sops-correspondence` runs on a tree satisfying every invariant
- **THEN** it succeeds and its log names the count of anchors, rules and files compared

#### Scenario: The scan is emptied
- **WHEN** a control case runs the scan against a tree with no `secrets/` files
- **THEN** that case fails with the empty-scan message

### Requirement: The correspondence check accounts for every anchor

The check SHALL fail when a `.sops.yaml` anchor is not classified in its static table as user, machine, runner or recovery, or when a classified name has no anchor.

#### Scenario: An unclassified anchor is added
- **WHEN** a mutant case adds an anchor `&stranger` with a valid age key
- **THEN** that case fails naming `stranger`

### Requirement: Darwin host keys are static flake data

The darwin host keys the fleet pins SHALL be defined once as a flake-level attribute of literal strings, `flake.lib.darwinHostKeys`, naming exactly the enrolled darwin hosts, and read by `modules/system/ssh-known-hosts.nix` and by `checks.x86_64-linux.host-list-keys`, so that reading them evaluates no host configuration.

#### Scenario: The known-hosts entries are evaluated after the hoist
- **WHEN** `programs.ssh.knownHosts."stibnite.zt".publicKey` is evaluated for a host
- **THEN** it equals `flake.lib.darwinHostKeys.stibnite`

#### Scenario: A reserved name has no pinned key
- **WHEN** `host-list-keys` runs while blackphos is a darwin host that is not enrolled
- **THEN** it passes only if `flake.lib.darwinHostKeys` has no `blackphos` entry, and no host's known_hosts has a `blackphos.zt` entry

## REMOVED Requirements

### Requirement: The correspondence check compares host-key anchors with pinned darwin host keys

**Reason**: `&blackphos` was the only host-key anchor, and the Mac whose host key it was derived from was erased. No darwin host reads the legacy tree through a key derived from its host key; the enrolled Macs read through their clan machine keys.

**Migration**: none. A darwin host that needs a reader gets a clan machine key, which the machine-anchor comparison covers.
