## MODIFIED Requirements

### Requirement: Packages that drive clan act on a throwaway clone

A recipe package that runs clan, or any tool that writes into the flake it is given, SHALL pass it a `git clone --shared` of the repository checked out at origin's main as fetched when the command runs, in a temporary directory removed on exit, SHALL set `CLAN_NO_COMMIT=1`, and SHALL warn when the clone's status is non-empty afterwards.

**Trust boundary**: the flake reference the package passes; not what clan writes inside the clone.

#### Scenario: A vars generator runs during an update

- **WHEN** `clan-update-ask` updates a host and clan runs a vars generator or an inventory migration
- **THEN** the shared working copy's status is unchanged, and the tool prints the clone's changed paths as a warning

#### Scenario: The local origin/main is stale

- **WHEN** `just host update-ask <host>` runs in a repository whose `origin/main` is behind origin's main
- **THEN** clan updates the host from origin's main, and the repository's refs are unchanged

#### Scenario: Origin's main cannot be fetched

- **WHEN** `just host update-ask <host>` runs and the fetch from origin fails
- **THEN** it exits non-zero, saying that the local `origin/main` is not deployed instead, before the host's system is built or the host is reached
