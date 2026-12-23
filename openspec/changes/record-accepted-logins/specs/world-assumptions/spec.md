## ADDED Requirements

### Requirement: Designations for accepted logins

The corpus SHALL provide one designation record for each term the `record-accepted-logins` requirements introduce, recording the term, the phenomenon it denotes and whether that phenomenon is world-only, shared or machine-only, in addition to the records of the requirement `Grounded vocabulary for behavioral requirements`.

#### Scenario: The added designation records are read

- **WHEN** the designation records this requirement adds are read
- **THEN** they are the rows of this table

| Term | Sense | Phenomenon it denotes | Status |
|---|---|---|---|
| accepted login | — | a session a host's SSH server admitted after authenticating it, announced by that server in one journal line | shared |
| declared login key | — | a key line the repository's registries place on an account of a host, by which that account may be logged in to | shared |

#### Scenario: A term resolves to two phenomena

- **WHEN** a term in this table is found to denote two phenomena in the repository's vocabulary
- **THEN** it is split into two rows with senses, as the requirement `Grounded vocabulary for behavioral requirements` requires

### Requirement: A732 — sshd announces each accepted login in one journal line of its own unit

It is true of OpenSSH's sshd as the fleet's NixOS hosts run it, with `LogLevel INFO`, independent of what this fleet builds, that each login it accepts is announced by one line from its `sshd-session` process under the unit `sshd.service`, beginning `Accepted <method> for <account> from <address> port <port> ssh2`, followed for a key by its type and its SHA256 fingerprint as `ssh-keygen -l` prints them.
A requirement relying on this assumption SHALL name it.

#### Scenario: Read on the three servers

- **WHEN** the journals of cinnabar, magnetite and pyrite were read on 2026-12-21
- **THEN** every accepted login was such a line, under `_SYSTEMD_UNIT=sshd.service` and `_COMM=sshd-session`

#### Scenario: sshd rewords the line

- **WHEN** a new sshd announces an accepted login in other words
- **THEN** this assumption is void; the host still stores the line's row with its method marking it unparsed, which the alert names

### Requirement: A733 — journald sets a line's unit itself

It is true of systemd's journald, independent of what this fleet builds, that it sets a line's `_SYSTEMD_UNIT` from the cgroup of the process that wrote it, so a process outside `sshd.service` cannot write a line that `journalctl --unit sshd.service` selects by that field.
A requirement relying on this assumption SHALL name it.

#### Scenario: A user writes a lookalike line

- **WHEN** an unprivileged account runs `logger -t sshd-session 'Accepted publickey for root …'`
- **THEN** the line carries that account's own unit and the receiver does not read it

#### Scenario: journald trusts a field a client sets

- **WHEN** journald lets a client set `_SYSTEMD_UNIT`
- **THEN** this assumption is void, and any local account could add rows to `login_event`

### Requirement: A734 — Gitea writes the keys of magnetite's gitea account from its own database

It is true of Gitea as magnetite runs it, independent of what this fleet builds, that it writes `/var/lib/gitea/.ssh/authorized_keys` from the keys its users register, each under Gitea's forced command, and that, with `DISABLE_REGISTRATION = true` and `ENABLE_AUTO_REGISTRATION = false`, only its administrator creates accounts, a GitHub sign-in reaching only a linked account (read in the deployed 28.5.0's source, not observed).
A requirement relying on this assumption SHALL name it.

#### Scenario: A Gitea user adds a key

- **WHEN** a person with an account the administrator created on `git.scientistexperience.net` adds an SSH key there
- **THEN** sshd on magnetite accepts that key for the account `gitea`, under Gitea's forced command, and the login is recorded and exempt from the alert

### Requirement: A735 — sshd accepts a key only from the sources its configuration names

It is true of OpenSSH's sshd, independent of what this fleet builds, that it accepts a public key for an account only from the `AuthorizedKeysFile`, `AuthorizedKeysCommand` and `TrustedUserCAKeys` sources its effective configuration names for that account, as `sshd -T -C user=<account>,…` prints them.
A requirement relying on this assumption SHALL name it.

#### Scenario: Read with sshd -T

- **WHEN** `sshd -T -C user=<account>,…` is read for each account with declared keys on a collecting NixOS host
- **THEN** it prints `/etc/ssh/authorized_keys.d/%u` as the only authorized keys file, and `%h/.ssh/authorized_keys` alone for `gitea` on magnetite

#### Scenario: A key only in a home file

- **WHEN** a login to an account other than Gitea's offers a key present only in that account's `~/.ssh/authorized_keys`
- **THEN** sshd refuses it, as `vmTests.x86_64-linux.sshd-declared-keys` shows; a release of sshd that read an unnamed file would void this assumption
