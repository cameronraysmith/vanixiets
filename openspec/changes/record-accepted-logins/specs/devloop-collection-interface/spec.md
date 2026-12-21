## ADDED Requirements

### Requirement: Each collecting NixOS host reads its SSH server's accepted logins from the journal

The agent role of every collecting NixOS host that runs sshd SHALL run the receiver `journald/sshd-login`, selecting the unit `sshd.service` and the lines matching `^Accepted `, through the all-boots `journalctl` wrapper, with its cursor in the collector's storage and retry without an elapsed limit.

**Discharged by**: the `loginRecord` case of `vmTests.x86_64-linux.fleet-ingress`, with its mutant test `fleet-ingress-login-fingerprint-uncaptured`.

#### Scenario: The receiver on the three servers

- **WHEN** cinnabar's, magnetite's and pyrite's collector settings are evaluated
- **THEN** each holds `journald/sshd-login` with that unit, that match and the wrapper

### Requirement: The receiver takes each line apart on the host

`flake.lib.sshLoginRecord`'s operators SHALL take each line apart into `account`, `method`, `key_type`, `fingerprint`, `source_address`, `source_port` and `detail`, take `pid` and `boot_id` from the journal's `_PID` and `_BOOT_ID` and the record's time from `_SOURCE_REALTIME_TIMESTAMP`, set `method` to `unparsed` for a line they cannot take apart, keep no other attribute and drop the body.

**Discharged by**: `checks.x86_64-linux.login-record-parser`, which runs the operators over recorded lines, with a mutant.

#### Scenario: Recorded lines of every kind

- **WHEN** the operators run over recorded entries of an RSA, an Ed25519, an Ed25519 security-key, an IPv6, a certificate, a password and a garbled `Accepted ` line
- **THEN** the records equal the expected literal, and with the fingerprint capture removed they equal it without the fingerprint

### Requirement: A host whose sshd the receiver cannot read fails evaluation

Evaluation SHALL fail on a collecting NixOS host whose sshd is socket-activated, or whose collector lacks the `systemd-journal` group.

**Discharged by**: the agent role's assertions, which the machine checks evaluate.

#### Scenario: A container host with socket-activated sshd

- **WHEN** a collecting host's configuration sets `services.openssh.startWhenNeeded`
- **THEN** its evaluation fails, naming the unit the receiver selects

### Requirement: login_event keeps one row per accepted login with the store's receive time

`devloop.login_event` SHALL have the columns `host`, `account`, `method`, `key_type`, `fingerprint`, `source_address`, `source_port`, `pid`, `detail`, `boot_id`, `received_at` and `ts`, the primary key `host`, `account`, `method`, `key_type`, `fingerprint`, `source_address`, `source_port`, `pid`, and the time index `ts`.
`host` SHALL be the sending collector's `host.name`, and `received_at` the store's clock when its ingest pipeline writes the row, whatever the record carries.

**Discharged by**: the `loginRecord` case of `vmTests.x86_64-linux.fleet-ingress`, which logs in with an Ed25519, an RSA and an ECDSA key made in the test.

#### Scenario: Two collectors, three logins

- **WHEN** the test container's sshd accepts three logins, and both its own collector and electrum's read its journal
- **THEN** `login_event` holds exactly six rows, three for each host name, each with the key type and fingerprint `ssh-keygen -l` prints, the client's address and port and the logging process, and `received_at` set and not before `ts`
