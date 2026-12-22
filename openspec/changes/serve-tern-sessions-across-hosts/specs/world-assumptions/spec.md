## ADDED Requirements

### Requirement: A701 — Tern is MIT-licensed and its builds download without an account

It is true of Tern 1.0.1, independent of what this fleet builds, that Stencil licenses it under the MIT licence, that its prebuilt archives download from `build.stencil.so` without signing in, from an address that names a build id as well as the version, and that Stencil's record of each version gives that build id and each archive's sha256.
A requirement relying on this assumption SHALL name it.

**Evidence**: read on 2026-12-22: `https://build.stencil.so/api/products/tern/versions/1.0.1/linux-x86_64`, answered without credentials, gives build id `20261220-234644-5803524`, the file names, their sha256 and their addresses; `LICENSE` in Tern's source at commit fd4e077 is the MIT licence, and `tools/build/package-tern.sh` there puts it in every archive. Up to 0.9.58 a download needed a signed-in Stencil account (`logs/tern-w424-design-20261210.md`, "Facts established").

#### Scenario: Stencil closes its downloads or changes the licence

- **WHEN** a Tern release needs an account to download, or its licence does not permit redistribution
- **THEN** this assumption is void for that release, and the `tern-session-hosting-interface` requirement `The Tern package is Stencil's published Linux build, pinned` loses its discharge for it

#### Scenario: The version record stops giving the hash

- **WHEN** Stencil's record of a version gives no sha256 for an archive
- **THEN** this assumption is void for that release, and a pinned version cannot be checked against the vendor's statement

### Requirement: A702 — Tern's remote server uses Stencil's relay unless told not to

It is true of Tern 1.0.1, independent of what this fleet builds, that `tern remote serve` offers its sessions through Stencil's relay at `my.omp.sh` when no relay is named, and through no relay when given `--relay none`.
What `tern remote serve --relay none` still contacts outside the host is not established.
A requirement relying on this assumption SHALL name it.

**Evidence**: the argument parser in `app/tern/src/daemon/remote/serve.rs` at commit fd4e077, where `none` clears the relay; `~/Library/Logs/tern-remote.log` on stibnite, read on 2026-12-22, where the service started without the argument logs `relay link up (https://my.omp.sh/)`. A service with the relay off, and its remaining outbound contacts, are unobserved.

#### Scenario: The relay flag changes meaning

- **WHEN** a Tern release ignores `--relay none`, renames it, or reaches Stencil's relay with it set
- **THEN** this assumption is void, and the `tern-session-hosting` requirement `Attaching is confined to the mesh` loses its discharge until the flag's behaviour is re-observed

### Requirement: A703 — Tern checks the attaching key itself and opens a shell as the serving account

It is true of Tern 1.0.1, independent of what this fleet builds, that `tern remote serve --user` serves only the account it runs under, checks an attaching viewer's SSH key itself against the file `--authorized-keys` names (by default `~/.ssh/authorized_keys`), opens no PAM session, and gives the viewer sessions running as that account, which outlast its detaching.
A requirement relying on this assumption SHALL name it.

**Evidence**: Tern's source at commit fd4e077: `app/tern/src/daemon/remote/serve/auth.rs` (a key must be let in by the policy and listed in the account's authorized keys), `serve/tests.rs` (refusals) and `pam.rs` (only the root system service opens PAM sessions). Observed on stibnite in `~/Library/Logs/tern-remote.log`: the phone's key logged in as the serving account. Observed from stibnite to pyrite with 1.0.1 (`logs/serve-tern-sessions-across-hosts/pyrite-a703-keys-20261222-021226.log`): a key the file does not list was refused and the listed one opened a shell as the serving account; pyrite's journal names each key's fingerprint, the source address and the account.

#### Scenario: Key checking moves to sshd or PAM

- **WHEN** a Tern release checks attaching keys anywhere other than the named authorized-keys file, or accepts an attach without a key
- **THEN** this assumption is void, and the `tern-session-hosting` requirements `An attached viewer acts only as the session account` and `Sessions outlive the viewer` lose their discharge

### Requirement: A704 — Tern rewrites its settings file by rename and adds keys of its own

It is true of Tern 0.9.44, independent of what this fleet builds, that it rewrites `settings.json` in its configuration directory when a setting changes in its window, writing a new file and renaming it over the old one, and that it may add keys the file did not hold.
A requirement relying on this assumption SHALL name it.

**Evidence**: `logs/tern-w424-design-20261210.md`, "Facts established": Tern rewrites settings.json and saves files by rename; that it adds keys of its own is unobserved, and neither was re-observed on 1.0.1.

#### Scenario: Tern stops rewriting the file or writes in place

- **WHEN** a Tern release stops rewriting `settings.json`, or writes it in place
- **THEN** this assumption is void, and the `tern-session-hosting` requirement `Viewer settings stay as declared` loses its motivation, though not its discharge

### Requirement: A705 — A session host makes its Tern host key itself, and a viewer pins its fingerprint

It is true of Tern 1.0.1, independent of what this fleet builds, that a session host creates its Tern host key in its state directory when none is there; that a viewer keeps the fingerprints it trusts in `known_hosts` in Tern's configuration directory; and that it asks before trusting a host it holds none for and refuses a host that shows another.
A requirement relying on this assumption SHALL name it.

**Evidence**: Tern's source at commit fd4e077, `app/tern/src/daemon/remote/client.rs` and `lib/net/src/pins.rs`, and its guide `docs/src/guide/remote.md`, which gives `tern remote trust` as the way to add a fingerprint; the refusal is unobserved here.

#### Scenario: Tern provides keys ahead of first start or stops pinning

- **WHEN** a Tern release takes a host key supplied before first start, or attaches to a host whose fingerprint differs from the one it holds
- **THEN** this assumption is void, and the `tern-session-hosting` requirement `A session host's identity is checked against a fingerprint read out of band` must be re-stated against the new behaviour

### Requirement: A706 — A mesh link is post-quantum only where both ends are

It is true of the fleet's tincr mesh, independent of what this change builds, that a link between two members uses the post-quantum key exchange only when both are configured for it; that stibnite, pyrite and magnetite are, so the links between them are post-quantum; and that the phone's mesh client cannot be, so each of its links is protected by a classical exchange only.
A requirement relying on this assumption SHALL name it.

**Evidence**: `meshCrypto` in `modules/lib/hosts.nix`, read on 2026-12-22: `pq` for the three hosts, and refused for a phone. Deployed since 2026-12-19: `logs/track-secret-rotation/mesh-window-20261219-171935.log` shows each of the three hosts holding the setting in its installed mesh files and pyrite and magnetite completing key exchanges with stibnite afterwards; stibnite's installed files under `/etc/tinc/vanixiets/hosts/`, read on 2026-12-22, name `x25519-mlkem768` for all three hosts and nothing for the phone.

#### Scenario: A link changes its exchange

- **WHEN** one of the three hosts is configured for the classical exchange, or the phone's mesh client gains the post-quantum one and is configured for it
- **THEN** this assumption is void for that member's links, and the `tern-session-hosting` requirement `The protection of each attach path is stated` must restate those paths' protection

### Requirement: A707 — OpenSSH's default exchange is post-quantum and Tern's is classical

It is true of the OpenSSH versions the fleet runs, independent of what this change builds, that their default key exchange combines a post-quantum method with a classical one; and it is true of Tern 1.0.1 that its QUIC transport uses a classical key exchange only, although its host keys are post-quantum signatures.
A requirement relying on this assumption SHALL name it.

**Evidence**: `logs/tern-evidence-openssh-kex-20261210-152223.log`, the command and its output: stibnite's OpenSSH_10.5p1 connecting to pyrite's OpenSSH_10.6 negotiated `kex: algorithm: mlkem768x25519-sha256` at 2026-12-10 20:22 UTC. For Tern, its source at commit fd4e077: `lib/net/src/tls.rs` takes the default provider of rustls's `ring` backend, which has no post-quantum exchange, and the source names no ML-KEM exchange; no Tern handshake was captured.

#### Scenario: Tern's transport is found post-quantum

- **WHEN** Tern's QUIC transport is observed to use a post-quantum key exchange
- **THEN** this assumption is void for Tern's own layer, and the `tern-session-hosting` requirement `The protection of each attach path is stated` must restate each path's protection

### Requirement: A708 — The fleet's binary cache is public and receives everything the build service builds

It is true of the fleet, independent of what this change builds, that its binary cache is readable by anyone, and that the build service builds every host and home closure and every package not on its per-package exclusion list and sends what it builds to that cache.
No requirement of this change relies on it for its discharge; it is recorded because it makes the fleet a redistributor of Tern, which A701's licence permits.
A requirement relying on this assumption SHALL name it.

**Evidence**: `logs/tern-w424-design-20261210.md`, "Facts established": the cache is public, and nixbot builds every host and home closure and every package not on the `modules/checks/packages.nix` exclusion list.

#### Scenario: The cache becomes private

- **WHEN** the binary cache requires authentication to read, or the build service stops sending what it builds there
- **THEN** this assumption is void, and the fleet no longer redistributes Tern

### Requirement: A709 — Where Tern keeps its files on each platform

It is true of Tern, independent of what this fleet builds, that on macOS it keeps configuration and state, host key and Carly's data included, in `~/Library/Application Support/Tern/` and its cache in `~/Library/Caches/Tern/`, and on Linux configuration under `$XDG_CONFIG_HOME/tern`, state under `$XDG_STATE_HOME/tern`, its cache under `$XDG_CACHE_HOME/tern` and Carly's data in that cache's `carly/`.
A requirement relying on this assumption SHALL name it.

**Evidence**: macOS, on 0.9.44: `logs/tern-w424-design-20261210.md`, "Facts established": the directories and their contents (`settings.json`, `plugins/`, `host_key`, `host_cert.der`, `carly/`; Carly's transcripts under the cache's `carly/main/sessions/`). Linux, on pyrite: `logs/tern-pyrite-probe-20261211-015656.log` with 0.9.51 for the configuration, state and cache directories, and `logs/tern-pyrite-cache-marker-20261211-105531.log` with 0.9.52 for `carly/`. A Linux session host keeps its host key in the state directory as `host_key_v2`, observed on pyrite with 1.0.1.

#### Scenario: A path moves

- **WHEN** a Tern release keeps any of these in another place
- **THEN** this assumption is void for that path, and the `tern-session-hosting` requirement `Viewer settings stay as declared` loses its discharge until the path is re-observed

### Requirement: A710 — A Tern pane is held by macOS privacy, and a session's host is chosen in a window

It is true of Tern 0.9.44 on macOS, independent of what this fleet builds, that a program run in a Tern pane cannot read `~/Downloads` without a Files and Folders grant to Tern, and that `tern new` takes no host argument, a session on another host being started from a window's "New session on host…".
A requirement relying on this assumption SHALL name it.

**Evidence**: `logs/tern-w424-design-20261210.md`, "Facts established": macOS privacy refused `tar` in `~/Downloads` from a Tern pane, and `tern new` has no host argument; neither was re-observed on 1.0.1.

#### Scenario: The pane gains access or `tern new` gains a host

- **WHEN** a Tern pane reads `~/Downloads` without a grant, or `tern new` accepts a host
- **THEN** this assumption is void, and the need for a viewer's window to start a session on a headless session host loses its motivation

### Requirement: A711 — A Tern session's shell runs in the control group of whatever started the session daemon

It is true of Tern 1.0.1 on Linux, independent of what this fleet builds, that with `tern remote serve --user` a session's shell descends from the account's session daemon, which the serving process starts only if none runs; and that a daemon started by a system unit's process stays in that unit's control group, while one Tern's window started is in a scope of its own, `app-so.stencil.tern.daemon-<pid>.scope`, in the account's user slice.
A requirement relying on this assumption SHALL name it.

**Evidence**: Tern's source at commit fd4e077: `app/tern/src/daemon/remote/serve/attach.rs` (find or start the daemon), `app/tern/src/daemon/scope.rs` (a daemon started by a desktop launcher moves to a scope of its own, any other stays where it is), `app/tern/src/daemon/mod.rs` (the socket's path) and `pam.rs` (no PAM session with `--user`). Observed on pyrite with 1.0.1: with no daemon running, the session's shell was in `/system.slice/tern-probe.service`, the serving unit's group, wrote into the account's home and ran `sudo` (`logs/serve-tern-sessions-across-hosts/pyrite-a711-a737-unit-20261222-021305.log`); a daemon started the way Tern's window starts one was in its own scope under the user slice and survived the unit's processes being killed (`logs/serve-tern-sessions-across-hosts/pyrite-a711-outside-20261222-021324.log`).

#### Scenario: Sessions are found to run inside the serving unit

- **WHEN** the observation shows a session's shell in the serving unit's control group
- **THEN** a sandbox on the unit also confines every session, so the `tern-session-hosting` requirement `An attached viewer acts only as the session account` holds only if the unit carries no sandbox, and the requirement `A session host's sessions are held within a memory limit` is discharged by the unit's own limits for those sessions; this is what was observed for a daemon the unit starts

#### Scenario: Sessions are found to run outside the serving unit

- **WHEN** the observation shows a session's shell under the serving account's user slice
- **THEN** the unit's own memory limits do not bind that session, and the requirement `A session host's sessions are held within a memory limit` is discharged for it only by limits on the scope that daemon runs in; this is what was observed for a daemon Tern's window starts

#### Scenario: The serving process has no runtime directory in its environment

- **WHEN** `tern remote serve --user` runs without `XDG_RUNTIME_DIR` while a daemon Tern's window started is running
- **THEN** it looks for the daemon's socket in the configuration directory instead of `$XDG_RUNTIME_DIR/tern`, starts a second daemon, and a viewer elsewhere does not see the window's sessions

### Requirement: A712 — Tern reports its own version

It is true of Tern, independent of what this fleet builds, that `tern --version` prints `tern`, its version and, in parentheses, the commit it was built from.
No requirement of this change relies on it; the hand-over of a Mac's installed Tern to Homebrew reads the version this way.
A requirement relying on this assumption SHALL name it.

**Evidence**: observed on pyrite with 0.9.51 as `tern 0.9.51 (171dcb3)` (`logs/tern-pyrite-check-20261211-015644.log`, `logs/tern-w424-design-20261210.md`) and on stibnite on 2026-12-22 as `tern 1.0.1 (5803524)`.

#### Scenario: The version is not reported so

- **WHEN** `tern --version` fails, or prints no version that matches the release
- **THEN** this assumption is void, and the installed version is read from the app's own property list instead

### Requirement: A736 — Tern updates itself only where it can write, and swaps a Mac's app in one step

It is true of Tern 1.0.1, independent of what this fleet builds, that a Tern installed where its process can write updates itself, on a Mac when the person restarts it to update or quits it with an update ready; that one installed where it cannot write, such as the Nix store, takes no update; and that it swaps a Mac's app in one step, because an app path left empty even briefly makes macOS forget the app's Local Network permission.
A requirement relying on this assumption SHALL name it.

**Evidence**: Tern's source at commit fd4e077, `app/tern/src/update.rs` and `app/tern/src/daemon/remote/update.rs`. Observed on stibnite at the updates of 2026-12-20 and 2026-12-21: Tern restarted its session daemon by itself and restored every pane, restarting the programs in them. The loss of the permission was not observed.

#### Scenario: Tern changes how it updates

- **WHEN** a Tern release updates an installation it cannot write, or replaces a Mac's app while the person keeps it open
- **THEN** this assumption is void, and the `tern-session-hosting` requirement `The person chooses when Tern is replaced on a Mac` loses its discharge until the behaviour is re-observed

### Requirement: A737 — Tern's sessions belong to a session daemon separate from the service that lets viewers in

It is true of Tern 1.0.1, independent of what this fleet builds, that `tern remote serve` runs apart from the session daemon that keeps the sessions, so that a stop which signals only the serving process leaves every session running, and that a service manager which stops every process of the service's group ends the sessions of a daemon the service started.
A requirement relying on this assumption SHALL name it.

**Evidence**: `app/tern/dist/tern-remote-user.service` in Tern's source at commit fd4e077, which sets `KillMode=process` and says why. Observed on pyrite with 1.0.1: with `KillMode=process` a session's shell kept its pid across a restart of the unit (`logs/serve-tern-sessions-across-hosts/pyrite-a711-a737-unit-20261222-021305.log`), and `systemctl kill`, which signals the whole group, ended the session (`logs/serve-tern-sessions-across-hosts/pyrite-a711-outside-20261222-021324.log`).

#### Scenario: A restart ends a session

- **WHEN** a session ends because the serving process was restarted with only that process signalled
- **THEN** this assumption is void, and the `tern-session-hosting` requirements `Sessions outlive a deploy of their Linux session host` and `Sessions outlive the viewer` lose their discharge

### Requirement: A738 — Tern finds a Mac's remote service by its launch agent file

It is true of Tern 1.0.1, independent of what this fleet builds, that after an update on a Mac it restarts its remote service by reading `~/Library/LaunchAgents/so.stencil.tern.remote.plist`, where it looks for the program followed by the separate words `remote` and `serve`, and asking launchd for the job `so.stencil.tern.remote`.
A requirement relying on this assumption SHALL name it.

**Evidence**: `app/tern/src/daemon/remote/install.rs` in Tern's source at commit fd4e077; unobserved with a declared agent, which a part 2 task checks at the first update after it is in place.

#### Scenario: An update leaves the service on the replaced build

- **WHEN** Tern updates itself on a Mac and its remote service keeps running the build it replaced
- **THEN** this assumption is void, and the `tern-session-hosting-interface` requirement `stibnite's declared agent keeps what Tern and the phone rely on` must be re-stated against the new behaviour

### Requirement: A739 — Homebrew's removal of Tern ends its sessions

It is true of Homebrew's cask `stencil-tern`, independent of what this fleet builds, that when Homebrew uninstalls it or upgrades it, Homebrew unloads Tern's session daemon and quits Tern, which ends the sessions kept on that Mac, and that Homebrew upgrades it only when told to include apps that update themselves.
A requirement relying on this assumption SHALL name it.

**Evidence**: the cask's record at `https://formulae.brew.sh/api/cask/stencil-tern.json`, read on 2026-12-22, which marks the app as updating itself and lists the uninstall steps; not observed.

#### Scenario: Homebrew replaces Tern unasked

- **WHEN** a plain Homebrew upgrade replaces Tern, or the cask's uninstall steps change
- **THEN** this assumption is void, and the `tern-session-hosting` requirement `The person chooses when Tern is replaced on a Mac` loses its discharge until the behaviour is re-observed

### Requirement: Designations for Tern sessions across hosts

The corpus SHALL provide one designation record for each term the `tern-session-hosting` requirements introduce, recording the term, the sense that separates it from another row of the same name, the phenomenon it denotes and whether that phenomenon is world-only, shared or machine-only, in addition to the records of the requirement `Grounded vocabulary for behavioral requirements`.

#### Scenario: The added designation records are read

- **WHEN** the designation records this requirement adds are read
- **THEN** they are the rows of this table

| Term | Sense | Phenomenon it denotes | Status |
|---|---|---|---|
| Tern | — | Stencil's MIT-licensed terminal program, whose window shows terminal sessions a daemon keeps | world-only |
| Tern session | — | one interactive terminal session Tern keeps running on a host, which a window may show or not | shared |
| viewer | Tern | a host or phone on which a person uses Tern's window to show Tern sessions, its own or a session host's | shared |
| session host | Tern | a host that keeps Tern sessions which viewers elsewhere attach to | shared |
| session account | Tern | the account on a session host under which its Tern sessions run | shared |
| attach | Tern | to show, in a viewer's window, a Tern session kept on a session host, after the session host accepts the viewer's attach key | shared |
| attach key | — | an SSH key a person presents from a viewer to be allowed to attach, which the session host lists | shared |
| host key | Tern | the key a session host proves its identity with to an attaching viewer, distinct from its SSH host key | shared |
| fingerprint | Tern host key | the short digest of a Tern host key that a person compares to decide the host is the one they mean | shared |
| trust on first use | — | accepting a host's identity because it is the first one seen for that host, with nothing to compare it to | world-only |
| relay | Tern | Stencil's service that carries Tern sessions between hosts that do not reach each other directly | world-only |
| mesh | fleet | the private network that joins the fleet's hosts and phones to one another, reachable by nothing outside the fleet | shared |
| mesh link | — | the encrypted path the mesh keeps between two of its members, protected by a key exchange both ends agree on | shared |
| post-quantum key exchange | — | a key exchange that combines a method believed to resist a quantum computer with a classical one, so recovering the key needs both broken | world-only |
| record-now-decrypt-later | — | the threat that traffic recorded today is decrypted once its classical key exchange can be broken | world-only |
| settings | Tern | the values Tern reads from its settings file to decide its appearance and behaviour | shared |
| state directory | Tern | the directory on a host where Tern keeps what it creates for itself, its host key among it | shared |

#### Scenario: A term resolves to two phenomena

- **WHEN** a term in this table is found to denote two phenomena, as `host key`, `attach` and `session` already do
- **THEN** the designation table records each sense as its own row with the sense column naming it, rather than collapsing them
