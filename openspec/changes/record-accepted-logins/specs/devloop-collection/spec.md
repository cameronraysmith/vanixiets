## ADDED Requirements

### Requirement: Every accepted login on a collecting NixOS host is stored off that host

Every login a collecting NixOS host's SSH server accepts SHALL be stored off that host within 3 minutes of the store receiving it as one row naming the host, the account, the method, the key's type and fingerprint, the source address and port, the process, the time of the login and the time the store received it, and kept for 365 days.

**Discharged by**: `devloop-collection-interface` requirements `Each collecting NixOS host reads its SSH server's accepted logins from the journal` and `login_event keeps one row per accepted login with the store's receive time`, resting on world assumptions `A732` and `A733`.

#### Scenario: A login with a key

- **WHEN** pyrite's SSH server accepts a login by `crs58` with an Ed25519 key
- **THEN** within 3 minutes of the store receiving it, `login_event` holds one row for it with host `pyrite`, account `crs58`, method `publickey`, key type `ED25519`, the fingerprint `ssh-keygen -l` prints for that key, the client's address and port, the logging process and both times

#### Scenario: A host comes back after a day off the mesh

- **WHEN** pyrite accepted logins while it could not reach magnetite for a day, and then reaches it again
- **THEN** each of those logins is stored once, with its login time a day old and its receive time the time the store wrote it

### Requirement: An accepted-login line is stored as columns only, even when it cannot be taken apart

A line of a collecting NixOS host's SSH server that announces an accepted login and that the host cannot take apart SHALL still be stored, as a row whose method says it was not taken apart, and no row SHALL hold the line itself.

**Discharged by**: `devloop-collection-interface` requirement `The receiver takes each line apart on the host`.

#### Scenario: sshd changes the wording of the line

- **WHEN** a new sshd writes an accepted-login line whose wording the host cannot take apart
- **THEN** a row is still stored for it, its method marking it as not taken apart, and no column holds the line
