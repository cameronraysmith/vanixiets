## MODIFIED Requirements

### Requirement: Operator credentials are readable only by the operator

Every secret file holding operator credentials SHALL have as its readers only the two root keys and the recovery key, which the operator alone holds.
No home key, no host and no automated runner SHALL be a reader of such a file.

#### Scenario: A person who is not the operator holds their personal key
- **WHEN** a person other than the operator tries to read a secret file holding operator credentials with their home key
- **THEN** the secret is not recovered

#### Scenario: The operator reads operator credentials
- **WHEN** the operator reads a secret file holding operator credentials with a root key or the recovery key
- **THEN** every credential in it is recovered

### Requirement: The operator identity can read every secret file

The two root keys and the recovery key SHALL be readers of every secret file, and no other key SHALL be a reader of every file.
No key other than those three and the keys of the homes, hosts and automated runners that use a file SHALL be a reader of it, every reader SHALL be post-quantum, and a switched-off machine's key SHALL have no reader besides those three.
The name is kept because the open change `delegate-fleet-deploys` modifies this requirement by name.

#### Scenario: The operator re-applies readers to another person's secrets
- **WHEN** the operator re-applies the reader rules to a secret file holding another person's secrets
- **THEN** the file is recovered with a root key or the recovery key alone, and the person still recovers it with their home key

#### Scenario: A classical key is tried on a current file
- **WHEN** a key that is not post-quantum, the earlier operator key among them, is used to read any secret file at the current revision
- **THEN** the secret is not recovered

#### Scenario: A switched-off machine is installed without a root key or the recovery key
- **WHEN** a process that holds neither a root key nor the recovery key starts the installation of a machine that is switched off
- **THEN** neither the machine's key nor the cloud account's credentials are recovered, so nothing is installed

### Requirement: A workstation's personal key is derived from the person's SSH key in the key store

There SHALL be exactly one convention for a home's key on a workstation: it is generated in that account on that workstation, as a post-quantum key, and `flake.secretRotation.readerKeys` records its public half, so no key is on two workstations.
No maintenance tool or documented procedure SHALL derive such a key from an SSH key, copy it between workstations, or generate one the registry does not record.

**Reason**: ssh-to-age makes only classical keys, and a key that never travels has one place to be stolen from.

#### Scenario: A person sets up a second workstation
- **WHEN** the person follows the documented procedure on a new workstation
- **THEN** the key on it is generated there and differs from the one on their first workstation, and the registry records its public half under that workstation's name before any file names it

#### Scenario: A personal key the registry does not record
- **WHEN** a `.sops.yaml` anchor or a `sops/users/<u>/key.json` names a recipient that no `readerKeys` entry records for it
- **THEN** the change is reported as failing when pushed, naming the anchor or the clan user

### Requirement: No maintenance tool rewrites readers or host identities from an external source

No maintenance tool SHALL rewrite the repository's reader rules, a workstation's personal-key file, or a host's host key from a key store, another machine or private key material.
A tool MAY write only public halves, only from a directory the procedure's own key-generation commands created, only for keys whose private half is already stored, and only what the correspondence check accepts at push.
Any other change of readers or keys SHALL be a documented procedure the operator performs.

**Reason**: readers are decided in the repository and reviewed there, not imported from wherever keys happen to be.

#### Scenario: The operator rotates a person's reader
- **WHEN** the operator follows the documented rotation procedure
- **THEN** the only changes are to the repository files the procedure names, and the change is not reported as failing correspondence

#### Scenario: Public halves from another source are offered
- **WHEN** the tool is given a directory that lacks a key its plan names, holds a file its plan does not name, or holds a private key
- **THEN** it writes nothing and names what it found

#### Scenario: A public half whose private half is not stored
- **WHEN** a public half is still under the `.new` name a key-generation step gives it until the private half is stored, or the repository's ciphertext of that private half is absent, older than the public half or encrypted to other readers than the planned ones
- **THEN** the tool writes nothing and names the key

#### Scenario: A write the correspondence check would refuse
- **WHEN** a place that names the key holds a recipient the tool does not expect, or an encrypted file would keep a reader that is not post-quantum
- **THEN** the tool writes nothing; and what it does write names each key by one recipient in `.sops.yaml`, its `key.json` and the registry, which the correspondence check judges when the change is pushed
