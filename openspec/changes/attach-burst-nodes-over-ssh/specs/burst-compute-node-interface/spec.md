## ADDED Requirements

### Requirement: Trust boundary of the burst-node interface

These properties SHALL be read as guaranteeing only what the repository builds and what the create command and client block do on the person's machine.

**Trust boundary**: they do not guarantee that the platform isolates nodes, keeps vault values from its staff, enforces the limits it is given, carries SSH end to end or refrains from running commands on a node; that the person's machine is free of hostile agents; or anything about what an agent does with what a node holds (A651).

#### Scenario: A guarantee is claimed end to end

- **WHEN** a document or report states that a burst node's credentials or session are confidential from the platform
- **THEN** it contradicts this boundary and is corrected

### Requirement: The policy is one literal every consumer reads

`flake.lib.burstNodes` SHALL be the only place that sets a burst node's kind, shape, region, lifetime, idle stop, store option, name pattern, rebuild period, host-identity mode and secret route; the create command, the client block, the setup profile entry and every portal SHALL take these from it.
Until it names a kind, the create command SHALL refuse to run.

#### Scenario: A consumer carries its own value

- **WHEN** a consumer of the policy sets a lifetime, idle stop, shape or name pattern of its own
- **THEN** the policy-consumer check fails naming the consumer

#### Scenario: The kind is not yet decided

- **WHEN** `burst-node create` runs while the policy names no kind
- **THEN** it exits non-zero with one line saying the policy names no kind, having called no platform

### Requirement: The node profile is a published home configuration on the sandbox seam

`homeConfigurations."burst-node@x86_64-linux"` SHALL take `base-sops`, `sandbox`, `flake.lib.agentSandboxAggregates` and `flake.lib.interactiveAggregates` whole, then `herdr`, `omp`, `claude-code-hooks` and upstream `programs.claude-code` with the fleet's package, declare no signing key, and build as `checks.x86_64-linux.home-manager-burst-node`; its `sandboxSetupProfiles` entry SHALL name its user, home, log directory and `platformPathFiles`.

**Relies on**: A640 or A641.

#### Scenario: The profile is evaluated

- **WHEN** the profile's activation package is evaluated
- **THEN** it builds, it imports no `ai-claude-code`, and `herdr`, `omp`, `claude` and `fish` are on its PATH

### Requirement: The node profile passes the sandbox posture rules

The node profile SHALL define every secret in `modules/home/users/burst-node/` and no user service, timer or socket other than sops-nix's while `vanixiets.sandbox.userServiceManager` is false, and SHALL reach neither `development-gui` nor `linux-workstation`.

#### Scenario: A secret from another directory

- **WHEN** a part the profile takes defines a sops secret outside `modules/home/users/burst-node/`
- **THEN** the profile's evaluation fails with the sandbox secret rule's message naming the secret and its file

#### Scenario: The graphical check

- **WHEN** `checks.x86_64-linux.sandbox-graphical-aggregates` runs over the setup profiles
- **THEN** it includes `burst-node` and reports no graphical aggregate for it

### Requirement: The node profile sets the sandbox platform facts for a node

The node profile SHALL set `userServiceManager` false, `handOverShell` null, `rewriteRootNixProfiles` to the value the chosen kind's measurement supports, and `startupFile` to `"none"` unless a direct login is shown to be a surface the person works in and the platform is shown not to rewrite his shell files; any `startupFile` value the `sandbox` aggregate lacks SHALL be added there first.

**Relies on**: A659.

#### Scenario: A new pane

- **WHEN** a person opens a new herdr pane on a started node
- **THEN** it runs fish with the profile's configuration and no bash hand-over

### Requirement: Create refuses a node whose profile is not published

`burst-node create` and `burst-node resume` SHALL read the setup marker the node's start wrote and SHALL report the node as not ready, without printing an attach command, when the marker records no published closure or a failed activation.

#### Scenario: Offline test of an unpublished profile

- **WHEN** the package check runs `create` against a stubbed node whose marker reads `rev=none`
- **THEN** `create` exits non-zero naming the marker line and prints no attach command

### Requirement: The create command carries the policy's limits on every platform call

`burst-node create` and `burst-node resume` SHALL pass the policy's lifetime and idle values on every platform call that starts a node, SHALL run under the person's own platform credential, and SHALL start afresh from the clean image a node older than the rebuild period or one marked untrusted.

**Relies on**: A640 or A643, A657.

#### Scenario: Offline test of create

- **WHEN** the package check runs `create` and `resume` against stubbed platform CLIs
- **THEN** every recorded start call carries the policy's lifetime and idle values, and a node stubbed older than the rebuild period or marked untrusted is recreated rather than resumed

### Requirement: A start hook on the node runs setup and the secret install

At each node start, a hook the platform runs without a client SHALL run `sandbox-setup` with `SANDBOX_PROFILE=burst-node` and then the profile's secret install; the create command's own run of the same steps SHALL be only a fallback where the measured kind offers no such hook.

**Relies on**: A658.

#### Scenario: A start with no client

- **WHEN** a stopped node is started from the platform's dashboard while no client is connected
- **THEN** its setup marker and its secret-install line carry that start's time

### Requirement: The client block forbids forwarding and pins its own known hosts

The person's SSH configuration SHALL hold one block for the policy's name pattern with `ForwardAgent no`, `ForwardX11 no`, `ClearAllForwardings yes`, `StrictHostKeyChecking yes`, `IdentitiesOnly yes`, a known-hosts file and an identity used for nothing else, generated from the policy.

**Relies on**: A650.

#### Scenario: The generated block is read

- **WHEN** the person's home configuration is evaluated
- **THEN** the block carries each of these options, and its known-hosts file and identity appear in no other block

#### Scenario: herdr attaches

- **WHEN** a person runs `herdr --remote <node>`
- **THEN** herdr's SSH reads the block through its included `~/.ssh/config` and the node gets no forwarded agent

### Requirement: In certificate mode, create and resume sign the node's host key

In certificate mode, `create` and `resume` SHALL sign the host key the node generated at that start, read over the platform's authenticated channel, with an SSH authority used only for burst nodes, valid for that node's name and remaining lifetime, and the known-hosts file SHALL hold one `@cert-authority` line for the name pattern and any `@revoked` lines.

**Relies on**: A640, A651.

#### Scenario: A certificate from another authority

- **WHEN** a node presents a host certificate signed by the fleet's SSH authority or any other
- **THEN** SSH refuses the connection

#### Scenario: A resumed node

- **WHEN** a node resumes with a host key new at that boot
- **THEN** `resume` signs it before printing the attach command

### Requirement: In pinned mode, the known-hosts file pins the platform endpoint's key

In pinned mode, the known-hosts file SHALL hold the platform endpoint's host key, recorded once by the person from the platform's published fingerprint or a measured observation, and nothing else.

**Relies on**: A640, A651.

#### Scenario: The endpoint's key changes

- **WHEN** the endpoint presents a key other than the pinned one
- **THEN** SSH refuses the connection until the person re-pins it

### Requirement: In the sops route, the node secret file has one reader of its own

In the sops route, `secrets/home-manager/users/burst-node/secrets.yaml` SHALL be readable by `admin`, `admin-user` and the anchor `burst-node-user` only, `burst-node-user` SHALL be named by exactly that one creation rule, and `checks.x86_64-linux.sops-correspondence` SHALL fail when a runner-class anchor is named by more than one rule.

**Relies on**: A393, A394 and A589 of the secret-rotation assumptions; A655.

#### Scenario: The anchor is added to a second rule

- **WHEN** `burst-node-user` is added to another creation rule in `.sops.yaml`
- **THEN** `sops-correspondence` fails with the one-rule message naming the anchor and both rules

### Requirement: Node credentials reach only tmpfs

In the sops route the node SHALL receive the private key of `burst-node-user` from the platform's vault as `SOPS_AGE_KEY` at start, and in the vault-value route each value SHALL arrive the same way; the profile SHALL write the key and every value only under its `sopsDir` on `/dev/shm`, nothing under its home, store or volumes.

**Relies on**: A642, A647.

#### Scenario: After a start

- **WHEN** a node has started and installed its secrets
- **THEN** the key and every value are under the `sopsDir` on tmpfs, and the paths consumers name under the home are symlinks into it

#### Scenario: Injection writes the value to disk

- **WHEN** a node's disk or snapshot is found to hold an injected value
- **THEN** neither vault-delivered route is used on that kind

### Requirement: The model login is read from the decrypted file

Claude Code on the node SHALL read `CLAUDE_CODE_OAUTH_TOKEN`, and omp `ANTHROPIC_OAUTH_TOKEN` or a command value, from the installed `anthropic-oauth-token` at run time; neither SHALL store it in its own state.

**Relies on**: A652.

#### Scenario: A model turn on the node

- **WHEN** Claude Code and omp each run one model turn on a started node
- **THEN** both succeed with the token from the installed file, and neither's state directory holds the token

### Requirement: Every start runs the sandbox setup for the node profile

Every node start or resume SHALL run `sandbox-setup` with `SANDBOX_PROFILE=burst-node`, activating `main`'s newest published closure substitute-only and installing secrets into tmpfs, and SHALL append its marker to the profile's log directory.

#### Scenario: A resume after the profile changed

- **WHEN** a node resumes after `main` published a newer profile
- **THEN** its marker records the newer closure and `activate=0`

### Requirement: A node is in no mesh, registry or inventory

The node profile SHALL declare no mesh membership, and no `flake.lib.hosts` record, clan inventory machine or nix-builders certificate SHALL name a burst node.

#### Scenario: The profile is checked

- **WHEN** the profile check evaluates the node profile and the registry
- **THEN** no tincr, ZeroTier or builder setting and no registry or inventory entry names a burst node

### Requirement: A shared store is written by a build step and verified before activation

A store volume or image shared among nodes SHALL be written only by a step that runs no agent code, SHALL be attached to agent nodes read-only or as a fork that is never committed back, and setup SHALL verify its paths against the fleet's and cache.nixos.org's keys with the clean image's own `nix` before activating.

**Relies on**: A645, A646, A656.

#### Scenario: An unsigned path in the shared store

- **WHEN** setup finds a path in a shared store that no trusted key signed
- **THEN** it activates nothing from that store and records the path in its marker

### Requirement: Destroy releases what create attached

`burst-node destroy` SHALL end the node and release every volume `create` attached to it, and `burst-node list` SHALL print every node and volume the person's credential can see.

#### Scenario: Offline test of destroy

- **WHEN** the package check runs `create` then `destroy` against stubbed platform CLIs
- **THEN** every volume the stubbed `create` attached has a recorded release

### Requirement: A portal reads only the policy and the node's name

A portal adapter SHALL take nothing from the node beyond its SSH name and SHALL take its limits only from `flake.lib.burstNodes`; the herdr adapter SHALL be the client block and `herdr --remote <name>`.

#### Scenario: The herdr adapter

- **WHEN** a person attaches with herdr
- **THEN** the command is `herdr --remote <name>` with `<name>` matching the policy's pattern

### Requirement: Node credentials are entered in the rotation registry

Each node credential and, in the sops route, the `burst-node-user` key SHALL have an entry in the fleet's secret rotation registry (`flake.secretRotation`) once that registry exists, the key under its reader keys with type `mlkem768-x25519`, role `home` and its custody.

**Relies on**: A393 and A394 of the secret-rotation assumptions.

#### Scenario: A value is added to the node store

- **WHEN** a node credential is added without a registry entry, after the registry exists
- **THEN** the registry's completeness check fails naming it
