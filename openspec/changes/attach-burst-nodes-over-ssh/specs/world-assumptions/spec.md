## ADDED Requirements

### Requirement: A640 — A Namespace instance runs as root, reached through Namespace's SSH endpoint, until its deadline

It is true of a Namespace `nsc create` instance, independent of what this fleet builds, that it runs as root, is reachable as `ssh <instance-id>@ssh.<region>.namespace.so` with a key injected by `--ssh_key`, and lives until a deadline set by `--duration` and extended by `nsc extend`.
Whether that endpoint terminates SSH or forwards it to the instance is not determined.
Requirements relying on this SHALL name it, and SHALL lose their discharge once the violation below is observed.

#### Scenario: Read on 2026-12-05

- **WHEN** Namespace's `reference/cli/create.md` and `architecture/compute/ssh-remote-display.md` were read
- **THEN** they documented `--ssh_key`, `ssh <instance-id>@ssh.<region>.namespace.so`, `--duration` and `--ephemeral`, and the Nix guide described bare instances as running as root

#### Scenario: The platform changes access or lifetime

- **WHEN** an instance runs as another user, the endpoint changes, or an instance outlives its deadline
- **THEN** this assumption is void, and the requirements relying on it lose their discharge

### Requirement: A641 — A devbox runs as an unprivileged user from an image built from a Dockerfile

It is true of a Namespace devbox, independent of what this fleet builds, that its remote user is `devbox`, uid 1001, not root, and that custom images are built from a Dockerfile with `devbox image build`.
Whether the builtin image grants sudo and whether systemd runs are not documented.
Requirements relying on this SHALL name it, and SHALL lose their discharge once the violation below is observed.

#### Scenario: Read on 2026-12-05

- **WHEN** Namespace's devbox image documentation and its agent skill were read
- **THEN** they named the unprivileged `devbox` user, uid 1001, and the Dockerfile build, and said nothing of sudo in the builtin image or of systemd

#### Scenario: The user or image model changes

- **WHEN** a devbox runs as another user, or boots an image not built from a Dockerfile
- **THEN** this assumption is void, and the profile's account and the image option lose their discharge

### Requirement: A642 — A devbox keeps its disk across stops, and re-reads its secrets only at start

It is true of a Namespace devbox, independent of what this fleet builds, that it keeps its disk when it stops, snapshots the disk at each stop, deletes the disk at stop when ephemeral, and injects vault secrets as environment variables when it starts, re-reading them only on a later start.
Requirements relying on this SHALL name it, and SHALL lose their discharge once the violation below is observed.

#### Scenario: Read on 2026-12-05

- **WHEN** Namespace's `devbox/persistence.md` and `devbox/secrets.md` were read
- **THEN** they documented files kept after a stop, one snapshot per stop, ephemeral devboxes losing their disk, and secrets injected at start

#### Scenario: Persistence changes

- **WHEN** a stopped devbox's disk is not kept, or secrets change without a restart
- **THEN** this assumption is void, and the resumed-disk option and the secret delivery lose their discharge

### Requirement: A643 — A devbox stops after 15 idle minutes unless a connection keeps it awake

It is true of a Namespace devbox, independent of what this fleet builds, that it stops after an idle timeout of 15 minutes by default, that CPU load does not count as activity, and that an open SSH connection keeps it awake while open.
Whether herdr's connection through the devbox SSH tunnel counts is not determined.
Requirements relying on this SHALL name it, and SHALL lose their discharge once the violation below is observed.

#### Scenario: Read on 2026-12-05

- **WHEN** Namespace's `devbox/lifecycle.md` and `devbox/ssh.md` were read
- **THEN** they gave a 15-minute default, said CPU load does not keep a devbox awake, and said `devbox ssh` keeps it awake while the connection is open

#### Scenario: Idle accounting differs from the documentation

- **WHEN** a devbox with an open, quiet herdr attach stops at its idle timeout, or one with no connection stays up past it
- **THEN** this assumption is void, and the idle-stop requirement is re-argued from the observation

### Requirement: A644 — Namespace limits devboxes by count and duration, and instances by vCPU

It is true of Namespace, independent of what this fleet builds, that a devbox plan caps devboxes per user and per workspace, counting stopped ones (Team: 3 and 30), and their duration (3 to 24 hours by plan), that instances are capped by concurrent vCPU (Team: 64), and that both cost about $0.004 a minute at 4 vCPU and 8 GB.
Requirements relying on this SHALL name it, and SHALL lose their discharge once the violation below is observed.

#### Scenario: Read on 2026-12-05

- **WHEN** Namespace's billing, lifecycle, resource-limit and pricing pages were read
- **THEN** they gave those caps and prices

#### Scenario: Limits or prices change

- **WHEN** a plan's caps or prices differ from these
- **THEN** this assumption is void, and the policy's shape and lifetime are reconsidered

### Requirement: A645 — A Namespace cache volume is forked per machine and committed by any clean exit

It is true of a Namespace cache volume, independent of what this fleet builds, that each machine requesting a tag gets its own fork of the newest committed generation its node holds, possibly a stale one, that a machine whose main process exits 0 commits its writes as a new generation, and that writer restriction is documented only for GitHub runner labels.
Requirements relying on this SHALL name it, and SHALL lose their discharge once the violation below is observed.

#### Scenario: Read on 2026-12-05

- **WHEN** Namespace's `architecture/storage/cache-volumes.md` and the runner caching reference were read
- **THEN** they documented per-machine forks, commit on a clean exit, last write wins, stale forks, and branch-based commit restriction for runner labels only

#### Scenario: Commit rules change

- **WHEN** an instance's writes are committed without a clean exit, or a writer restriction becomes available to instances
- **THEN** this assumption is void, and the store-integrity decision is revisited

### Requirement: A646 — A Namespace persistent volume has its own identity, and sharing it is undocumented

It is true of Namespace, independent of what this fleet builds, that a persistent volume is a block volume with its own identity, site and attachment, attached by `--volume persistent:<tag>:<mount>:<size>`.
Whether two machines can attach one at once is not documented.
Requirements relying on this SHALL name it, and SHALL lose their discharge once the violation below is observed.

#### Scenario: Read on 2026-12-05

- **WHEN** Namespace's `reference/cli/create.md` and storage SDK reference were read
- **THEN** they documented the `persistent` volume type and fields `id`, `tag`, `sizeMb`, `site` and `attachedTo`, and nothing on concurrent attachment

#### Scenario: Sharing is observed or documented

- **WHEN** two machines are observed or documented to attach one persistent volume
- **THEN** this assumption is replaced by the observation

### Requirement: A647 — Namespace's vault injects secrets into a devbox at start, and a devbox login is a full user credential

It is true of Namespace, independent of what this fleet builds, that a vault value is unreadable after `nsc vault add` unless `--revealable` and is injected into a devbox's environment at start, and that a devbox CLI login is a full user credential stored in the operating system's user configuration directory.
Bare-instance injection and on-disk copies are not determined.
Requirements relying on this SHALL name it, and SHALL lose their discharge once the violation below is observed.

#### Scenario: Read on 2026-12-05

- **WHEN** `nsc vault add --help`, Namespace's secrets documentation and `reference/devbox-cli/auth.md` were read
- **THEN** they documented `--from_file` and `--revealable`, injection at devbox start, and the login's storage, and nothing on bare-instance injection or on-disk copies

#### Scenario: Injection leaves the value on disk

- **WHEN** a node's disk or snapshot is found to hold an injected value
- **THEN** this assumption is void, and the vault-delivered route is not used on that kind

### Requirement: A648 — Namespace's Tailscale integration works only with Tailscale's hosted service

It is true of Namespace, independent of what this fleet builds, that its Tailscale integration registers a machine by exchanging a Namespace-issued identity token with Tailscale's hosted control server, with no field for another control server, and headscale does not implement that exchange.
Requirements relying on this SHALL name it, and SHALL lose their discharge once the violation below is observed.

#### Scenario: Read on 2026-12-05

- **WHEN** Namespace's Tailscale integration page, Tailscale's client source and headscale's issue #3303 were read
- **THEN** the integration offered no control-server field, the client's exchange used its control URL defaulting to Tailscale's, and headscale listed the feature as missing

#### Scenario: Another control server becomes possible

- **WHEN** Namespace accepts a control-server URL, or headscale implements the token exchange
- **THEN** this assumption is void, and the network decision is revisited

### Requirement: A649 — Neither Namespace machine kind boots a custom NixOS system

It is true of Namespace, independent of what this fleet builds, that an instance boots Namespace's own image and attaches extra flattened public container images only as disks under `/disk/<name>`, and that a devbox boots an image built from a Dockerfile; neither documents booting a NixOS system closure.
Requirements relying on this SHALL name it, and SHALL lose their discharge once the violation below is observed.

#### Scenario: Read on 2026-12-05

- **WHEN** `nsc create`'s experimental `disks` and the devbox image documentation were read
- **THEN** they documented those mechanisms and no way to boot a NixOS system

#### Scenario: Custom boot becomes possible

- **WHEN** either kind boots a NixOS closure
- **THEN** this assumption is void, and a NixOS image for nodes may be proposed

### Requirement: A650 — herdr's remote attach runs panes on the server and bridges a few desktop features

It is true of herdr 0.9.5, independent of what this fleet builds, that `herdr --remote` runs the first `ssh` on its PATH with a generated `-F` file including `~/.ssh/config`, never forwards the agent itself, opens a Ctrl-clicked `http(s)` link locally, shows server notifications locally only when delivery is `terminal` or `system`, and sends a clipboard image on its paste key.
Requirements relying on this SHALL name it, and SHALL lose their discharge once the violation below is observed.

#### Scenario: Read and observed on 2026-12-05

- **WHEN** herdr's v0.9.5 documentation was read and `herdr --remote` was run against an `ssh` stub on stibnite that printed its arguments
- **THEN** the documentation described each behaviour, the stub received `-C -F <herdr's temporary config> -S <control socket> -o ControlMaster=auto -o ControlPersist=600 -T <target> /bin/sh -s`, and nothing documented OSC 52 clipboard writes from a pane

#### Scenario: herdr changes what it bridges or how it calls ssh

- **WHEN** a later herdr enables forwarding, opens links without a click, bridges another local feature, or calls `ssh` by another path
- **THEN** this assumption is void, and the attach requirements and the measurement's `ssh` wrapper are re-read against it

### Requirement: A651 — Namespace's operator can read and act on what runs on its machines

It is assumed of Namespace, independent of what this fleet builds, that its operator can read any value in a machine's memory or environment and any value it injects, and can run commands on its machines and answer for them on its SSH paths, as the operator of the hardware, the vault and the endpoints can.
Requirements relying on this SHALL name it, and SHALL lose their discharge once the violation below is observed.

#### Scenario: Assumed on 2026-12-05

- **WHEN** the trust placed in Namespace is stated
- **THEN** no confidential-computing or attestation guarantee is found in its documentation, so this is assumed

#### Scenario: The platform offers attestation

- **WHEN** Namespace offers attested confidential machines
- **THEN** this assumption may be narrowed, and the trust boundary restated

### Requirement: A652 — A one-year Anthropic token is a 365-day bearer credential without refresh

It is true, independent of what this fleet builds, that `claude setup-token` creates a long-lived token on a Claude subscription and prints it, that omp's 1-year login asks for `user:inference user:profile` for 365 days with no refresh token and stores it in omp's own database, and that omp reads `ANTHROPIC_OAUTH_TOKEN`.
Early revocation is not determined.
Requirements relying on this SHALL name it, and SHALL lose their discharge once the violation below is observed.

#### Scenario: Read on 2026-12-05

- **WHEN** `claude setup-token --help` and omp's `docs/provider-quirks.md` and `hooks/env.ts` at `142a6b685f` were read
- **THEN** they described the long-lived token, the 365-day scope-limited grant without refresh, and the environment variable

#### Scenario: Token terms change

- **WHEN** such a token expires sooner, gains refresh, or is found revocable or not
- **THEN** this assumption is replaced by the observed terms, and the token procedure is updated

### Requirement: A655 — sops-nix's home install decrypts a file with a post-quantum reader

It is assumed, not yet run, of the sops-nix revision this repository locks, that its `sops-install-secrets`, run by a home profile with a post-quantum hybrid identity in its key file, decrypts a file whose readers include that identity beside classical ones.
Requirements relying on this SHALL name it, and SHALL lose their discharge once the violation below is observed.

**Evidence**: sops-nix builds against sops 3.13.3, which parses hybrid identities, and copies the key file verbatim; sops itself was probed with a hybrid key; the install path was not run.

#### Scenario: The install is run

- **WHEN** a fixture file with a hybrid and a classical reader is installed by `sops-install-secrets` with the hybrid identity
- **THEN** a success replaces this assumption with the observation, and a failure voids it, so the node key is made classical until it holds

### Requirement: A656 — A cache-volume fork attached to an instance ended by destroy or deadline is not committed

It is assumed, not determined, of a Namespace cache volume, independent of what this fleet builds, that an instance whose life ends by `nsc destroy` or by its deadline, rather than by its main process exiting 0, does not commit what it wrote to the volume.
Requirements relying on this SHALL name it, and SHALL lose their discharge once the violation below is observed.

#### Scenario: The commit rule is measured

- **WHEN** a later instance on the same tag reads a marker written by an instance ended by destroy or by deadline
- **THEN** this assumption is void, and no agent-run node may attach a shared store as a cache volume

### Requirement: A657 — A Namespace revocable token is scoped by resource and action, and kept apart from the keychain login

It is true of `nsc` 0.0.595, independent of what this fleet builds, that `nsc token create --grant` makes a revocable token scoped by resource type and actions, expiring within 365 days, read through `NSC_TOKEN_FILE`, and that `--keychain <name>` names a stored login and bypasses `NSC_TOKEN_FILE`.
Grant enforcement, and storing such a token by keychain name, are not determined.
Requirements relying on this SHALL name it, and SHALL lose their discharge once the violation below is observed.

#### Scenario: Read on 2026-12-05

- **WHEN** `nsc token create --help`, `nsc auth --help` and crs58's home configuration were read
- **THEN** they documented `--grant`, `--expires_in`, `--token_file` and `--keychain`, and the home configuration's comment that `--keychain` bypasses `NSC_TOKEN_FILE`

#### Scenario: A scoped token acts outside its grant

- **WHEN** a token granted only one resource type creates a machine of another
- **THEN** this assumption is void, and the create command's credential is reconsidered

### Requirement: A658 — A devbox runs its services at each start; an instance documents no start hook

It is true of Namespace, independent of what this fleet builds, that a devbox starts its services with an on-boot policy and its image's `--on_startup` command at each start without a client attached, and that `nsc create` documents no command run at an instance's start.
Requirements relying on this SHALL name it, and SHALL lose their discharge once the violation below is observed.

#### Scenario: Read on 2026-12-05

- **WHEN** Namespace's `devbox/services.md`, `devbox/persistence.md`, `reference/devbox-cli/image-build.md` and `reference/cli/create.md` were read
- **THEN** they documented on-boot services and `--on_startup` for devboxes and no start command for instances

#### Scenario: Start hooks change

- **WHEN** a devbox starts without running its services, or instances gain a start command
- **THEN** this assumption is void, and how a node installs its credentials without a client is reconsidered

### Requirement: A659 — herdr starts a new pane with its configured shell, as a non-login shell on Linux

It is true of herdr 0.9.5, independent of what this fleet builds, that a new interactive pane runs the executable `[terminal] default_shell` names in the server's configuration, else `$SHELL`, else `/bin/sh`, and that with the default `shell_mode = "auto"` it starts it as a non-login shell on Linux.
Requirements relying on this SHALL name it, and SHALL lose their discharge once the violation below is observed.

**Evidence**: herdr's v0.9.5 documentation, section "Terminal defaults", read on 2026-12-06; the fleet's `herdr` aggregate sets `default_shell = "fish"`.

#### Scenario: A pane runs another shell

- **WHEN** a new pane on a node whose herdr configuration names fish runs another shell, or a login shell
- **THEN** this assumption is void, and the hand-over decision for burst nodes is revisited

### Requirement: Designations for burst compute nodes

The corpus SHALL provide one designation record for each term the `burst-compute-node` requirements introduce, recording the term, the sense where a term carries more than one, the phenomenon it denotes and whether that phenomenon is world-only, shared or machine-only, in addition to the records of the requirement `Grounded vocabulary for behavioral requirements`.

#### Scenario: The added designation records are read

- **WHEN** the designation records this requirement adds are read
- **THEN** they are the rows of this table

| Term | Sense | Phenomenon it denotes | Status |
|---|---|---|---|
| burst node | — | a machine rented from the platform for a bounded time, on which a person's agents run, outside the fleet | shared |
| platform | burst node | the provider that rents burst nodes and enforces their limits (Namespace) | world-only |
| person | burst node | the human who starts burst nodes and attaches to them, under their own platform login | world-only |
| person's machine | burst node | the computer a person attaches from (one of their Macs) | shared |
| attach | burst node | to open, from the person's machine, an interactive session on a burst node through a portal | shared |
| portal | burst node | the program through which a person or service attaches to or drives a burst node (herdr now, omnigent later) | shared |
| pane | burst node | one terminal of a portal's session on a burst node, whose process runs on the node | shared |
| link | burst node | an address shown in a pane that a portal can open on the person's machine | shared |
| task | burst node | one piece of agent work a person gives a burst node | world-only |
| node profile | burst node | the agent environment a burst node runs: the tools, context and configuration the fleet builds and publishes for burst nodes | shared |
| node credential | — | a credential issued only for burst nodes: the model login, a provider key, a scoped repository token | shared |
| model login | burst node | the credential through which a node's agents reach a language-model provider | shared |
| host identity | burst node | the key by which a burst node proves to the person's machine that it is the node created for them | shared |
| lifetime limit | burst node | the longest a burst node may run before the platform stops it | shared |
| idle period | burst node | how long a burst node may go without activity before the platform stops it | shared |
| disk | burst node | the storage that belongs to one burst node and is kept, with what was written to it, when the node stops and resumes | shared |
| volume | burst node | storage the platform attaches to a burst node apart from its own disk, which may outlive the node or be attached to another | shared |
| clean image | burst node | the starting state of a burst node's disk, written by a step that ran no agent code | shared |
| store | burst node | the files from which a burst node runs its node profile, whether on its disk, an image or an attached volume | shared |
| rebuild period | — | the age past which a burst node's disk is replaced from the clean image rather than resumed | shared |
| fleet service | — | a service a fleet host offers only to fleet members (a cache writer, a builder, the telemetry receiver, the deployer) | world-only |
| fleet mesh | — | the fleet's private overlay network, ZeroTier until the tincr cutover and tincr after it, membership of which lets a machine reach mesh-only names and ports | world-only |
| interactive environment | burst node | the shell, prompt, tools and session variables a person's terminal has from the node profile | shared |
