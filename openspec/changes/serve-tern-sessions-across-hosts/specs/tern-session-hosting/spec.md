## ADDED Requirements

### Requirement: Sessions outlive the viewer

A Tern session kept on a session host SHALL keep running when the viewer showing it closes its window, sleeps or leaves the mesh, and SHALL be attachable again from any viewer whose person holds an attach key that host lists.

**Discharged by**: `tern-session-hosting-interface` requirements `The session unit serves as the session account on the tincr mesh only`, `stibnite's declared agent serves on the tincr mesh only` and `The host records name each host's Tern roles`; undischarged for pyrite until it is enabled as a session host, and for magnetite, which a separate change enables.
**Relies on**: A703, A737.

#### Scenario: The viewer's laptop is closed

- **WHEN** a person closes stibnite with a Tern session attached from pyrite and later opens a viewer again
- **THEN** the Tern session is still running on pyrite and the person attaches to it again

### Requirement: Sessions outlive a deploy of their Linux session host

A deploy of a Linux session host that leaves the host running SHALL leave the Tern sessions kept there running, including a deploy that brings another version of Tern.

**Discharged by**: `tern-session-hosting-interface` requirement `Restarting the session unit leaves its sessions running`; undischarged until pyrite is enabled as a session host.
**Relies on**: A737.

#### Scenario: A deploy brings a new Tern

- **WHEN** a deploy brings another version of Tern to pyrite while a person's program runs in a Tern session there
- **THEN** the program is still running after the deploy and the person can attach to its session

### Requirement: An attached viewer acts only as the session account

A person attached to a session host SHALL act there only as that host's session account, with exactly that account's rights and the secrets it can read, and only after presenting an attach key that host lists; the person SHALL be told, before a host is made a session host, which account that is and what it can reach.

**Discharged by**: `tern-session-hosting-interface` requirements `The session unit serves as the session account on the tincr mesh only` and `stibnite's declared agent serves on the tincr mesh only` for acting as the session account; the statement to the person is discharged by no machine property and is made in writing before each host is enabled, for pyrite (the person's own account, with what a session can do there stated once A711 is settled), and is undischarged for magnetite, whose session account is not yet chosen.
**Relies on**: A703, A711.

#### Scenario: A viewer without a listed key tries to attach

- **WHEN** a viewer presents only keys the session host does not list
- **THEN** the session host refuses the attach and no Tern session is opened

#### Scenario: A session host's account changes

- **WHEN** a session host's session account is changed to another account
- **THEN** the person is told the new account and what it can reach before the change is deployed

### Requirement: Attaching is confined to the mesh

A session host SHALL accept an attach only over the mesh, and SHALL carry no Tern session through Stencil's relay.

**Discharged by**: `tern-session-hosting-interface` requirements `The session unit serves as the session account on the tincr mesh only`, `The session port opens on the tincr interface only` and `stibnite's declared agent serves on the tincr mesh only`; undischarged for stibnite until its declared agent replaces the hand-made one, which accepts attaches from any network and through the relay.
**Relies on**: A702.

#### Scenario: An attach arrives from outside the mesh

- **WHEN** a host outside the fleet tries to attach to a session host
- **THEN** the attempt reaches no Tern listener

### Requirement: Nothing on magnetite attaches to another session host

Magnetite SHALL be no viewer and SHALL hold no attach key.

**Reason**: magnetite is a server on the public internet, so a program that takes it over should find there no way into the person's laptops.
**Discharged by**: `tern-session-hosting-interface` requirement `The host records name each host's Tern roles` for its not being a viewer; the absence of an attach key is discharged by no machine property yet and is shown in the change that enables magnetite.

#### Scenario: A program on magnetite tries to attach

- **WHEN** a program running on magnetite tries to attach to stibnite or pyrite with the keys it finds on magnetite
- **THEN** the attach is refused

### Requirement: The person chooses when Tern is replaced on a Mac

On a Mac that is a viewer, no deploy SHALL replace the installed Tern or end the Tern sessions kept there; Tern SHALL be replaced there only when the person at that Mac restarts it to update, quits it with an update ready, or replaces it by hand.

**Reason**: replacing Tern on a Mac ends the program running in every one of its sessions.
**Discharged by**: `tern-session-hosting-interface` requirement `A darwin viewer takes Tern from Homebrew's cask`.
**Relies on**: A736, A739.

#### Scenario: A deploy runs while a newer Tern exists

- **WHEN** a Mac is deployed while Stencil offers a newer Tern than the one installed
- **THEN** the installed Tern and the programs in its sessions are unchanged by the deploy

### Requirement: A session host's identity is checked against a fingerprint read out of band

A viewer SHALL attach to a session host whose fingerprint is recorded only when the host shows that fingerprint, and a fingerprint SHALL be recorded only after a person reads it on that host's console or over an SSH session whose host key the fleet pins, never from a first Tern connection; until one is recorded, attaching to that host is trust on first use, and the person SHALL be told so.

**Discharged by**: `tern-session-hosting-interface` requirement `A Tern fingerprint is recorded only when read out of band` for the record; the viewer's check is discharged by no machine property of this repository: the person gives the recorded fingerprint to each viewer before its first attach, after which Tern refuses another.
**Relies on**: A705.

#### Scenario: A host shows a fingerprint other than the recorded one

- **WHEN** a viewer attaches to a session host whose shown fingerprint differs from the recorded one
- **THEN** the attach does not proceed

### Requirement: A session host's sessions are held within a memory limit

The Tern sessions of a Linux session host SHALL together be held under a memory limit, and SHALL be stopped on exceeding it, before they exhaust the memory the host's other services draw on.

**Scope**: stibnite is outside this requirement, because macOS offers no such limit on a group of programs.
**Discharged by**: `tern-session-hosting-interface` requirement `The session memory limit sits where sessions run`; undischarged until A711 is settled and pyrite is enabled.
**Relies on**: A711.

#### Scenario: A session runs away with memory

- **WHEN** a program in a Tern session grows past the session host's limit
- **THEN** the sessions are stopped and the host's other services keep running

### Requirement: Viewer settings stay as declared

A viewer's Tern settings SHALL equal the declared settings after each activation of its home, except for the settings left to Tern; a setting changed only in Tern's window and not left to Tern SHALL return to its declared value at the next activation, and each setting Tern added that is neither declared nor left to Tern SHALL be named to the person at that activation.

**Scope**: the viewers whose home the fleet configures, so not the phone.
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

**Discharged by**: no machine property; the statement is made in writing to the person before each session host is enabled, for the phone's paths first, which are the classical ones.
**Relies on**: A706, A707.

#### Scenario: A classical path is in use

- **WHEN** the phone, whose mesh links are classical, attaches to a session host
- **THEN** the person has been told this path is classical and weaker against record-now-decrypt-later than OpenSSH's default exchange
