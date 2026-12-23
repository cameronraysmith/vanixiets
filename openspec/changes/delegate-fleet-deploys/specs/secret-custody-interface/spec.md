## MODIFIED Requirements

### Requirement: The correspondence check compares user anchors and clan user keys with login keys

The check SHALL fail when a `.sops.yaml` user anchor, or a `sops/users/<u>/key.json` public key, differs from `ssh-to-age` of the first `meta.sshKeys` entry of the flake user it is mapped to by the check's static table, except that `sops/users/fleet-deployer/key.json` SHALL instead equal `flake.lib.fleetDeployer.agePublicKey`; a `sops/users/<u>` mapped to neither SHALL fail the check.

#### Scenario: A user anchor is changed
- **WHEN** a mutant case replaces the `&raquel-user` key with another valid age key
- **THEN** that case fails naming `raquel-user`

#### Scenario: The deployer's clan user key is changed
- **WHEN** a mutant case replaces `sops/users/fleet-deployer/key.json` with another valid age key
- **THEN** that case fails naming `fleet-deployer`

## ADDED Requirements

### Requirement: The correspondence check compares the deployer's reach with the deploy targets

While `flake.lib.fleetDeployer.keys` is null, the check SHALL fail when `sops/users/fleet-deployer` or `sops/groups/fleet-deployers` exists. Once it is set, the check SHALL fail when:
- `sops/users/fleet-deployer/key.json` is not `keys.age`;
- `sops/groups/fleet-deployers/users/` holds anything but `fleet-deployer`;
- the sops header of any file under `secrets/`, `sops/secrets/` or `vars/` names `keys.age`.

In both states, any `groups/fleet-deployers` or `users/fleet-deployer` reader under `sops/secrets/` or `vars/` SHALL fail the check: a deploy uploads nothing, so the deployer reads no secret.

#### Scenario: the group reaches stibnite
- **WHEN** a mutant case adds `fleet-deployers` to `sops/secrets/stibnite-age.key/groups/`
- **THEN** that case fails naming `sops/secrets/stibnite-age.key/groups/fleet-deployers`

#### Scenario: the deployer reads a shared var
- **WHEN** a mutant case adds `fleet-deployer` as a reader of `vars/shared/ntfy-alerter/token`
- **THEN** that case fails naming that var

#### Scenario: the deployer's user appears before its keys
- **WHEN** a mutant case adds `sops/users/fleet-deployer` while `keys` is null
- **THEN** that case fails

#### Scenario: a target's machine key is encrypted to the deployer
- **WHEN** `keys` is set and a mutant case adds `keys.age` to the recipients of rosegold's machine key
- **THEN** that case fails naming that machine key

### Requirement: The correspondence check compares each vars file's recipients with its reading machine's key

The check SHALL fail when a secret file under `vars/` that a machine reads, through a `machines/<m>` link beside the file or through a group that holds the machine, lists among its sops recipients no key of `sops/machines/<m>/key.json`, naming the file and the machine. It SHALL judge every machine that has a `key.json`. A file linked to no machine is not judged.

**Built**: on 2026-12-22 (`converge-fleet-to-main-by-pull` task 2.10); this requirement states what `checks.x86_64-linux.sops-correspondence` already enforces.

**Relied on by**: the deployer's comparison of a target's key file with `key.json`, and `converge-fleet-to-main-by-pull`'s world assumption `A593 — A host's secrets at a commit open with the machine key that commit names for it`. Each proves that a host holds the key a commit names; this check is what ties the commit's secret files to that key.

#### Scenario: a target's key is dropped from one of its vars
- **WHEN** the mutant case `machine-key-dropped` removes a deploy target's key from the recipients of one secret file under `vars/` that the target reads
- **THEN** that case fails naming the file and the machine

#### Scenario: a machine that is no deploy target
- **WHEN** the mutant case `non-target-key-dropped` does the same for a machine that is not a deploy target
- **THEN** that case fails naming the file and the machine
