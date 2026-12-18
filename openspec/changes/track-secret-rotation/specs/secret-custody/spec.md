## MODIFIED Requirements

### Requirement: A workstation's personal key is derived from the person's SSH key in the key store

There SHALL be exactly one convention for a person's personal key on a workstation: it is a copy of the person's identity file, whose public half is the recipient that `flake.secretRotation.readerKeys` records for that person, so the same personal key is on every workstation the person uses.
No maintenance tool or documented procedure SHALL derive a person's personal key from an SSH key, or generate a personal key that the registry does not record for that person.

**Reason**: each person gets an independent post-quantum key, and ssh-to-age makes only classical keys.

#### Scenario: A person sets up a second workstation
- **WHEN** the person follows the documented procedure on a new workstation
- **THEN** the personal key on it equals the one on their first workstation, and its public half equals the recipient the registry records for them

#### Scenario: A personal key the registry does not record
- **WHEN** a `.sops.yaml` anchor or a `sops/users/<u>/key.json` names a recipient that no `readerKeys` entry records for it
- **THEN** the change is reported as failing when pushed, naming the anchor or the clan user
