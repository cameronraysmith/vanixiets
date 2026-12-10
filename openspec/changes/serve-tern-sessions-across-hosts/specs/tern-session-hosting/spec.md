## ADDED Requirements

### Requirement: Sessions outlive the viewer

A Tern session kept on a session host SHALL keep running when the viewer showing it closes its window, sleeps or leaves the mesh, and SHALL be attachable again from any viewer whose person holds the attach key.

**Discharged by**: `tern-session-hosting-interface` requirements `The session unit serves as the session account on the tincr mesh only` and `The host records name each host's Tern roles`; undischarged until pyrite is enabled as a session host in part 2.
**Relies on**: A703.

#### Scenario: The viewer's laptop is closed

- **WHEN** a person closes stibnite with a Tern session attached from pyrite and later opens a viewer again
- **THEN** the Tern session is still running on pyrite and the person attaches to it again

### Requirement: An attached viewer acts only as the session account

A person attached to a session host SHALL act there only as that host's session account, with exactly that account's rights and the secrets it can read, and only after presenting the attach key; the person SHALL be told, before a host is made a session host, which account that is and what it can reach.

**Discharged by**: `tern-session-hosting-interface` requirement `The session unit serves as the session account on the tincr mesh only` for acting as the session account; the statement to the person is discharged by no machine property and is made in writing before each host is enabled, for pyrite (the person's own account, with what a session can do there stated once A711 is settled), and is undischarged for magnetite, whose session account is not yet chosen.
**Relies on**: A703, A711.

#### Scenario: A viewer without the attach key tries to attach

- **WHEN** a viewer presents any key other than the attach key
- **THEN** the session host refuses the attach and no Tern session is opened

#### Scenario: A session host's account changes

- **WHEN** a session host's session account is changed to another account
- **THEN** the person is told the new account and what it can reach before the change is deployed

### Requirement: Attaching is confined to the mesh

A session host SHALL accept an attach only over the mesh, and SHALL carry no Tern session through Stencil's relay.

**Discharged by**: `tern-session-hosting-interface` requirements `The session unit serves as the session account on the tincr mesh only` and `The session port opens on the tincr interface only`.
**Relies on**: A702.

#### Scenario: An attach arrives from outside the mesh

- **WHEN** a host outside the fleet tries to attach to a session host
- **THEN** the attempt reaches no Tern listener

### Requirement: No closed-beta build is published by the fleet

No closed-beta build of Tern, nor anything unpacked from one, SHALL be served by the fleet's binary cache.

**Discharged by**: `tern-session-hosting-interface` requirements `The Tern package is pinned and supplied by hand`, `Tern has no per-package check`, `No host's package list holds Tern`, `The session module names no Tern package`, `The install recipe carries no Tern input` and `The install recipe realises Tern on one host alone behind a profile link`; end to end, by the `requireFile` source, which no build service store holds (A708).
**Relies on**: A701, A708.

#### Scenario: A host takes Tern

- **WHEN** Tern is installed on a session host or a viewer
- **THEN** the binary cache holds no path of that Tern build afterwards

### Requirement: A session host's identity is checked against a fingerprint read out of band

A viewer SHALL attach to a session host whose fingerprint is recorded only when the host shows that fingerprint, and a fingerprint SHALL be recorded only after a person reads it on that host's console or over an SSH session whose host key the fleet pins, never from a first Tern connection; until one is recorded, attaching to that host is trust on first use, and the person SHALL be told so.

**Discharged by**: `tern-session-hosting-interface` requirement `The host records name each host's Tern roles` for the record; undischarged for the viewer's check until where a viewer reads a pinned fingerprint is established.
**Relies on**: A705.

#### Scenario: A host shows a fingerprint other than the recorded one

- **WHEN** a viewer attaches to a session host whose shown fingerprint differs from the recorded one
- **THEN** the attach does not proceed

### Requirement: A session host's sessions are held within a memory limit

The Tern sessions of a session host SHALL together be held under a memory limit, and SHALL be stopped on exceeding it, before they exhaust the memory the host's other services draw on.

**Discharged by**: `tern-session-hosting-interface` requirement `The session memory limit sits where sessions run`; undischarged until A711 is settled and pyrite is enabled.
**Relies on**: A711.

#### Scenario: A session runs away with memory

- **WHEN** a program in a Tern session grows past the session host's limit
- **THEN** the sessions are stopped and the host's other services keep running

### Requirement: Viewer settings stay as declared

A viewer's Tern settings SHALL equal the declared settings after each activation of its home, except for the settings left to Tern; a setting changed only in Tern's window and not left to Tern SHALL return to its declared value at the next activation, and each setting Tern added that is neither declared nor left to Tern SHALL be named to the person at that activation.

**Discharged by**: `tern-session-hosting-interface` requirements `Tern's settings are a managed file`, `A viewer's declared Tern settings are exactly the chosen keys`, `Two pane widths are left to Tern` and `The aspect delivers nothing to a home with no viewer record`.
**Relies on**: A704, A709.

#### Scenario: A person changes the theme in Tern's window

- **WHEN** a person changes `theme` in Tern's window and the home is activated again
- **THEN** `theme` is the declared value again

#### Scenario: Tern adds a setting

- **WHEN** Tern has added a setting that is neither declared nor left to Tern and the home is activated
- **THEN** the setting is dropped and named to the person by name

### Requirement: The protection of each attach path is stated

For each viewer-to-session-host path, the person SHALL be told before the session host is enabled whether the path's mesh link uses a post-quantum key exchange, and where it does not, that it is weaker than OpenSSH's default exchange against record-now-decrypt-later.

**Discharged by**: no machine property; the statement is made in writing to the person before each session host is enabled, for the stibnite-to-pyrite path first.
**Relies on**: A706, A707.

#### Scenario: A classical path is in use

- **WHEN** a viewer on stibnite attaches to pyrite while stibnite's mesh link is classical
- **THEN** the person has been told this path is classical and weaker against record-now-decrypt-later than OpenSSH's default exchange
