## MODIFIED Requirements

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
