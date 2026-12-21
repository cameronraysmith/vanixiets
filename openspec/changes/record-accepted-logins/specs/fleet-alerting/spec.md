## ADDED Requirements

### Requirement: A login with an undeclared key or by another method reaches a person as a critical alert

A person SHALL be told by a critical alert naming the host, the account and the key's fingerprint when a host's accepted login, received by the telemetry store in the last 12 hours, was by a method other than a public key, or with a key the repository does not declare for that account on that host, whether or not that host still reports its metrics.

**Discharged by**: `fleet-alerting-interface` requirement `The undeclared-login rule judges rows by their receive time against the declared set`.

#### Scenario: A key accepted outside the declarations

- **WHEN** pyrite's sshd accepts a login with a key no declaration names for that account
- **THEN** one critical alert names pyrite, the account and the key's fingerprint, and it resolves 12 hours after the store received the last such login

#### Scenario: A backlog older than the window

- **WHEN** a host sends, after a day off the mesh, a login with an undeclared key made a day earlier
- **THEN** the alert fires, because the store received the row within the window

### Requirement: Gitea's account and logins before a declared start are not judged

Public-key logins to the `gitea` account on magnetite, the host that runs Gitea, SHALL be exempt from the undeclared-login alert, because Gitea, not the repository, decides its keys.
When the rule declares a start time, a login whose time precedes it SHALL NOT be judged; without one, every login in the window is.

**Discharged by**: `fleet-alerting-interface` requirement `The undeclared-login rule exempts Gitea's account and may declare a start`, resting on world assumption `A734 — Gitea writes the keys of magnetite's gitea account from its own database`.

#### Scenario: A Gitea user's key

- **WHEN** a user registered on Gitea logs in over SSH to magnetite's `gitea` account with a key Gitea holds
- **THEN** the login is recorded and no alert names it

#### Scenario: The journals' history before a declared start

- **WHEN** the rule declares a start time and a host's first start replays a login made before it with a key no longer declared
- **THEN** no alert names that login

### Requirement: A host whose login rows stop reaches a person as a warning

A person SHALL be told by a warning naming the host when a collecting NixOS host has sent metrics in the last 24 hours and no accepted-login row in the last 24 hours.

**Discharged by**: `fleet-alerting-interface` requirement `The login-silence rule compares each collecting NixOS host's metrics with its login rows`.

#### Scenario: The receiver stops while the collector runs

- **WHEN** cinnabar's collector keeps sending metrics but no login row reaches the store for 24 hours
- **THEN** one warning names cinnabar

### Requirement: The declared set comes from the repository alone

The set of declared keys the alert reads SHALL be computed when the evaluator's host is built, from the same declarations the hosts' accounts are built from, and from nothing a host reports.

**Discharged by**: `fleet-alerting-interface` requirements `The declared login keys are rendered from the registries alone` and `The declared fingerprints are computed at the evaluator's build`.

#### Scenario: A host reports a key

- **WHEN** a host's collector sends a row naming a fingerprint
- **THEN** the declared set is unchanged by it, and the row is judged against the set magnetite was built with

### Requirement: Every key a host accepts is declared

Every key a gated host's evaluated configuration authorizes SHALL be in the declared set for that host and account, and a configuration with a key source that cannot be read at evaluation SHALL fail its machine check.
sshd on every NixOS host reads only the declared files, so the declared set equals what sshd accepts there; Gitea's account on magnetite, which reads only the file Gitea writes (`A734`), is the one declared exception.

**Discharged by**: `fleet-alerting-interface` requirement `Each machine check binds the declared login keys to its host`, resting on world assumption `A735`.

#### Scenario: A configuration authorizes a key the registries do not list

- **WHEN** a host's configuration adds an authorized key outside the registries
- **THEN** that host's machine check fails, naming the host and the account

#### Scenario: A key added by hand to a home file

- **WHEN** a key is appended to an account's `~/.ssh/authorized_keys` on pyrite
- **THEN** sshd does not read that file for the account, and a login with the key is refused

#### Scenario: A configuration reads a home file

- **WHEN** a NixOS host's configuration makes sshd read `%h/.ssh/authorized_keys` for an account other than Gitea's on the host that runs Gitea
- **THEN** that host's machine check fails, naming the host and the source
