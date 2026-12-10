## ADDED Requirements

### Requirement: A701 — Tern builds are reached only through a signed-in Stencil account

It is true of Tern 0.9.44, independent of what this fleet builds, that a build is obtained by a request made with a signed-in Stencil account, redirected to a download address that names a build id and itself needs no authentication, and that Stencil's release page publishes each archive's sha256.
Whether Stencil's terms permit redistributing a build is not established.
A requirement relying on this assumption SHALL name it.

**Evidence**: `logs/tern-w424-design-20261210.md`, "Facts established": the three 0.9.44 archives and their sha256, verified against the release page, and the signed-in redirect to an address needing no authentication.

#### Scenario: Stencil publishes builds openly

- **WHEN** Stencil serves Tern builds without sign-in, or states terms that permit redistribution
- **THEN** this assumption is void, and the `tern-session-hosting` requirement `No closed-beta build is published by the fleet` loses its motivation, though not its discharge

#### Scenario: The release page stops publishing hashes

- **WHEN** a Tern release page gives no hash for an archive
- **THEN** this assumption is void for that release, and a pinned version cannot be checked against the vendor's statement

### Requirement: A702 — Tern's remote server uses Stencil's relay unless told not to

It is true of Tern 0.9.44, independent of what this fleet builds, that `tern remote serve` routes sessions through Stencil's relay at `my.omp.sh` when no relay is named, and through no relay when given `--relay none`.
What `tern remote serve --relay none` still contacts outside the host, such as for an update check, is not established.
A requirement relying on this assumption SHALL name it.

**Evidence**: `logs/tern-w424-design-20261210.md`, "Facts established": `--relay none` is required, serve otherwise falling back to `my.omp.sh`; the remaining outbound contacts are unobserved.

#### Scenario: The relay flag changes meaning

- **WHEN** a Tern release ignores `--relay none`, renames it, or reaches Stencil's relay with it set
- **THEN** this assumption is void, and the `tern-session-hosting` requirement `Attaching is confined to the mesh` loses its discharge until the flag's behaviour is re-observed

### Requirement: A703 — Tern checks the attaching key itself and opens a shell as the serving account

It is true of Tern 0.9.44, independent of what this fleet builds, that a session host started with `tern remote serve --user` checks an attaching viewer's SSH key itself against the file `--authorized-keys` names (by default `~/.ssh/authorized_keys`), that PAM only opens the session, and that an attached viewer then gets interactive sessions running as the account the server runs under, which keep running when the viewer detaches.
A requirement relying on this assumption SHALL name it.

**Evidence**: `logs/tern-w424-design-20261210.md`, "Facts established": Tern checks the SSH key itself against `--authorized-keys` (default `~/.ssh/authorized_keys`) and PAM only opens the session; that sessions run as the serving account and outlive a detach is unobserved, and nothing of this is observed between two hosts; a part 2 task records that observation, its commands and their output, in a log before the session module is written.

#### Scenario: Key checking moves to sshd or PAM

- **WHEN** a Tern release checks attaching keys anywhere other than the named authorized-keys file, or accepts an attach without a key
- **THEN** this assumption is void, and the `tern-session-hosting` requirements `An attached viewer acts only as the session account` and `Sessions outlive the viewer` lose their discharge

### Requirement: A704 — Tern rewrites its settings file by rename and adds keys of its own

It is true of Tern 0.9.44, independent of what this fleet builds, that it rewrites `settings.json` in its configuration directory when a setting changes in its window, writing a new file and renaming it over the old one, and that it may add keys the file did not hold.
A requirement relying on this assumption SHALL name it.

**Evidence**: `logs/tern-w424-design-20261210.md`, "Facts established": Tern rewrites settings.json and saves files by rename; that it adds keys of its own is unobserved.

#### Scenario: Tern stops rewriting the file or writes in place

- **WHEN** a Tern release stops rewriting `settings.json`, or writes it in place
- **THEN** this assumption is void, and the `tern-session-hosting` requirement `Viewer settings stay as declared` loses its motivation, though not its discharge

### Requirement: A705 — A session host makes its Tern host key on first start

It is true of Tern 0.9.44, independent of what this fleet builds, that a host serving Tern sessions creates its Tern host key (`host_key`, with `host_cert.der`) in its state directory on first start, so its fingerprint cannot be known before that start, and that a viewer attaching to a host whose fingerprint it holds nothing for accepts the first one it is shown.
Where and in what form a viewer reads a pinned fingerprint is not established.
A requirement relying on this assumption SHALL name it.

**Evidence**: `logs/tern-w424-design-20261210.md`: `host_key` and `host_cert.der` listed in the macOS Tern directory ("Facts established") and Tern making the host key on first start ("Design", part 2); the viewer's acceptance of a first fingerprint and its pinning are unobserved.

#### Scenario: Tern provides keys ahead of first start or refuses unknown hosts

- **WHEN** a Tern release lets a host key be supplied before first start, or refuses a host whose fingerprint the viewer does not hold
- **THEN** this assumption is void, and the `tern-session-hosting` requirement `A session host's identity is checked against a fingerprint read out of band` must be re-stated against the new behaviour

### Requirement: A706 — A mesh link is post-quantum only where both ends are

It is true of the fleet's tincr mesh, independent of what this change builds, that a link between two hosts uses the post-quantum key exchange only when both hosts are configured for it, and that pyrite is and stibnite is not, so the link between them is protected by a classical exchange only.
A requirement relying on this assumption SHALL name it.

**Evidence**: `meshCrypto` in `modules/lib/hosts.nix` read on 2026-12-10, and `logs/tern-w424-design-20261210.md`, "Facts established": pyrite is `pq` and stibnite is not.

#### Scenario: stibnite's link becomes post-quantum

- **WHEN** stibnite is configured for the post-quantum mesh exchange and deployed
- **THEN** this assumption is void for the stibnite-to-pyrite path, and the `tern-session-hosting` requirement `The protection of each attach path is stated` must restate that path's protection

### Requirement: A707 — OpenSSH's default exchange is post-quantum and Tern's is classical

It is true of the OpenSSH versions the fleet runs, independent of what this change builds, that their default key exchange combines a post-quantum method with a classical one; and it is assumed of Tern 0.9.44 that its QUIC transport uses a classical key exchange only, which is not established.
A requirement relying on this assumption SHALL name it.

**Evidence**: `logs/tern-evidence-openssh-kex-20261210-152223.log`, the command and its output: stibnite's OpenSSH_10.5p1 connecting to pyrite's OpenSSH_10.6 negotiated `kex: algorithm: mlkem768x25519-sha256` at 2026-12-10 20:22 UTC; Tern's exchange is unobserved, so its being classical is assumed.

#### Scenario: Tern's transport is found post-quantum

- **WHEN** Tern's QUIC transport is observed to use a post-quantum key exchange
- **THEN** this assumption is void for Tern's own layer, and the `tern-session-hosting` requirement `The protection of each attach path is stated` must restate each path's protection

### Requirement: A708 — The fleet's binary cache is public and receives everything the build service builds

It is true of the fleet, independent of what this change builds, that its binary cache is readable by anyone, and that the build service builds every host and home closure and every package not on its per-package exclusion list and sends what it builds to that cache.
A requirement relying on this assumption SHALL name it.

**Evidence**: `logs/tern-w424-design-20261210.md`, "Facts established": the cache is public, and nixbot builds every host and home closure and every package not on the `modules/checks/packages.nix` exclusion list.

#### Scenario: The cache becomes private

- **WHEN** the binary cache requires authentication to read, or the build service stops sending what it builds there
- **THEN** this assumption is void, and the `tern-session-hosting` requirement `No closed-beta build is published by the fleet` loses its motivation, though not its discharge

### Requirement: A709 — Where Tern keeps its files on each platform

It is true of Tern 0.9.44, independent of what this fleet builds, that on macOS it keeps configuration and state, host key and Carly's data included, in `~/Library/Application Support/Tern/` and its cache in `~/Library/Caches/Tern/`, and on Linux configuration under `$XDG_CONFIG_HOME/tern` and state under `$XDG_STATE_HOME/tern`.
Unobserved on Linux; its Linux cache and Carly paths are unknown.
A requirement relying on this assumption SHALL name it.

**Evidence**: `logs/tern-w424-design-20261210.md`, "Facts established": the macOS directories and their contents (`settings.json`, `plugins/`, `host_key`, `host_cert.der`, `carly/`; Carly's transcripts under the cache's `carly/main/sessions/`); the Linux paths are recorded there but unobserved on a Linux host.

#### Scenario: A path moves

- **WHEN** a Tern release keeps any of these in another place, or pyrite shows a different Linux path
- **THEN** this assumption is void for that path, and the `tern-session-hosting` requirement `Viewer settings stay as declared` loses its discharge until the path is re-observed

### Requirement: A710 — A Tern pane is held by macOS privacy, and a session's host is chosen in a window

It is true of Tern 0.9.44 on macOS, independent of what this fleet builds, that a program run in a Tern pane cannot read `~/Downloads` without a Files and Folders grant to Tern, and that `tern new` takes no host argument, a session on another host being started from a window's "New session on host…".
A requirement relying on this assumption SHALL name it.

**Evidence**: `logs/tern-w424-design-20261210.md`, "Facts established": macOS privacy refused `tar` in `~/Downloads` from a Tern pane, and `tern new` has no host argument.

#### Scenario: The pane gains access or `tern new` gains a host

- **WHEN** a Tern pane reads `~/Downloads` without a grant, or `tern new` accepts a host
- **THEN** this assumption is void, and the install recipe's instruction to keep the archive outside `~/Downloads`, and the need for a viewer's window to start a session on a headless session host, lose their motivation

### Requirement: A711 — A Tern session's shell runs either inside the serving process's sandbox or in a login session outside it

It is true of Tern 0.9.44, independent of what this fleet builds, a served session's shell runs either as a descendant of the serving process, inside its control group and its unit's sandbox, or in a login session PAM opens for the serving account, outside both.
Which one is not established; observation on pyrite settles it before the session unit is written.
A requirement relying on this assumption SHALL name it.

**Evidence**: unobserved. The observation records a session shell's control group (`/proc/self/cgroup`), whether it can write the serving account's home, and whether it can run `sudo`, with `tern remote serve --user` run by hand on pyrite.

#### Scenario: Sessions are found to run inside the serving process's sandbox

- **WHEN** the observation shows a session's shell in the serving unit's control group
- **THEN** a sandbox on the unit also confines every session, so the `tern-session-hosting` requirement `An attached viewer acts only as the session account` holds only if the unit carries no sandbox, and the requirement `A session host's sessions are held within a memory limit` is discharged by the unit's own limits

#### Scenario: Sessions are found to run in a login session outside it

- **WHEN** the observation shows a session's shell in a login scope under the serving account's user slice
- **THEN** the unit's own memory limits do not bind sessions, and the requirement `A session host's sessions are held within a memory limit` is discharged only by limits on that user slice

### Requirement: A712 — Tern reports its own version

It is assumed of Tern 0.9.44, independent of what this fleet builds, that `tern --version` exits zero and prints its version, `0.9.44`, in a form a script can compare with a declared version.
A requirement relying on this assumption SHALL name it.

**Evidence**: unobserved; observed with the installed binary on pyrite before the session unit is written.

#### Scenario: The version is not reported so

- **WHEN** `tern --version` fails, or prints no version that matches the release
- **THEN** this assumption is void, and the session unit's version check must use another source of the installed version before it is enabled

### Requirement: Designations for Tern sessions across hosts

The corpus SHALL provide one designation record for each term the `tern-session-hosting` requirements introduce, recording the term, the sense that separates it from another row of the same name, the phenomenon it denotes and whether that phenomenon is world-only, shared or machine-only, in addition to the records of the requirement `Grounded vocabulary for behavioral requirements`.

#### Scenario: The added designation records are read

- **WHEN** the designation records this requirement adds are read
- **THEN** they are the rows of this table

| Term | Sense | Phenomenon it denotes | Status |
|---|---|---|---|
| Tern | — | Stencil's terminal program, in closed beta, whose window shows terminal sessions a daemon keeps | world-only |
| closed-beta build | Tern | one archive of Tern that Stencil offers only to signed-in members of its beta | world-only |
| Tern session | — | one interactive terminal session Tern keeps running on a host, which a window may show or not | shared |
| viewer | Tern | a host on which a person uses Tern's window to show Tern sessions, its own or a session host's | shared |
| session host | Tern | a host that keeps Tern sessions which viewers on other hosts attach to | shared |
| session account | Tern | the account on a session host under which its Tern sessions run | shared |
| attach | Tern | to show, in a viewer's window, a Tern session kept on a session host, after the session host accepts the viewer's attach key | shared |
| attach key | — | the SSH key a person presents from a viewer to be allowed to attach, kept for Tern alone | shared |
| host key | Tern | the key a session host proves its identity with to an attaching viewer, distinct from its SSH host key | shared |
| fingerprint | Tern host key | the short digest of a Tern host key that a person compares to decide the host is the one they mean | shared |
| trust on first use | — | accepting a host's identity because it is the first one seen for that host, with nothing to compare it to | world-only |
| relay | Tern | Stencil's service that carries Tern sessions between hosts that do not reach each other directly | world-only |
| mesh | fleet | the private network that joins the fleet's hosts to one another, reachable by no host outside the fleet | shared |
| mesh link | — | the encrypted path the mesh keeps between two of its hosts, protected by a key exchange both ends agree on | shared |
| post-quantum key exchange | — | a key exchange that combines a method believed to resist a quantum computer with a classical one, so recovering the key needs both broken | world-only |
| record-now-decrypt-later | — | the threat that traffic recorded today is decrypted once its classical key exchange can be broken | world-only |
| settings | Tern | the values Tern reads from its settings file to decide its appearance and behaviour | shared |
| state directory | Tern | the directory on a host where Tern keeps what it creates for itself, its host key among it | shared |

#### Scenario: A term resolves to two phenomena

- **WHEN** a term in this table is found to denote two phenomena, as `host key`, `attach` and `session` already do
- **THEN** the designation table records each sense as its own row with the sense column naming it, rather than collapsing them
