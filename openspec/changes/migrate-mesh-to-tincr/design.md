## Context

The fleet's private network today is one ZeroTier network, `db4344343b14b903`, whose controller runs on cinnabar under clan-core's `zerotier` service (`modules/clan/inventory/services/zerotier.nix`).
Six NixOS machines join through the clan service's `peer` tag (cinnabar, electrum, galena, scheelite, magnetite, pyrite); four darwin machines (stibnite, blackphos, argentum, rosegold) run the Homebrew cask `zerotier-one` and two Android phones (pixel7, pixel11) run the ZeroTier app, all six admitted by hand through the controller's `allowedIps`.
Names under `.zt` are served by a hand-written dnsmasq on cinnabar (6 service and 11 machine records, `modules/machines/nixos/cinnabar/zt-dns.nix`), which the controller pushes to members; NixOS clients route `~zt` to it through systemd-resolved on the `09-zerotier` network and darwin clients through `/etc/resolver/zt` (`modules/system/zt-dns.nix`).

The coupling to ZeroTier is spread across the tree (inventory re-verified on 2026-11-17 against the working copy):

- 15 Nix files under `modules/` hold a literal `fddb:4344:343b:14b9:` address, plus `zerotier-join.sh` and 8 vars files; 5 files hold `10.147.17.x`.
- 9 firewall openings in 8 files match `zt+`, two of them through `flake.lib.zerotierInterfaces`; `zerotier-mss-clamp` and `nginx-metrics-location`'s `allow fddb:…::/64` add two more.
- The otel ingress certificate carries `IP:${flake.lib.hosts.magnetite.zt},DNS:magnetite.zt` (`modules/clan/services/otel-collector/flake-module.nix:947`), and every nix-grpc builder certificate carries `DNS:<name>.zt` plus `IP:` for each literal builder address (`modules/clan/services/nix-builders/flake-module.nix:99-102`).
- All ten machines deploy through a literal `.zt` name: inventory `deploy.targetHost = "root@<host>.zt"` for the six NixOS machines, `clan.core.networking.targetHost = "<user>@<host>.zt"` for the four darwin machines.
- 10 ssh client blocks and 10 known-hosts entries restate the addresses (`modules/home/core/ssh.nix`, `modules/system/ssh-known-hosts.nix`), which is architectural-principles O07/O08.
- Matrix on cinnabar runs tuwunel with `server_name = "matrix.zt"`, and hermes's home room is `!Tthf05aI9YvVVsCF2d:matrix.zt`.
- About ten checks and VM tests name ZeroTier or `.zt` (`zerotier-mss-clamp`, `zerotierone-controller`, `ssh-identity`, `ntfy-tls-verification`, `obs-query`, `otel-collector-config`, `otel-collector-darwin`, `nix-builders-wiring`, `fleet-ingress`, `caddy-root-from-vars`, `devloop-ingest`).
- GCP's terranix firewall opens ZeroTier's port (`modules/terranix/gcp.nix:121`, `allow_zerotier`).

Two partial abstractions exist: `flake.lib.hosts` (one host, `magnetite.zt`, consumed by otel, cognee and `checks/fleet-alert.nix`) and `flake.lib.zerotierInterfaces` (2 of the 9 openings).
CAM-81 (`bind-mesh-writes-to-their-host`, Linear In Progress, tasks 1.1–1.3 done) plans in its Task 2 to grow `flake.lib.hosts.<host>.zt` to seven hosts and to pin magnetite's neighbour entries with MACs computed by ZeroTier's own algorithm.

The decision to leave is prospective (Q1, operator, 2026-11-17): vanixiets is not in violation of ZeroTier's controller licence, and the motivation is to follow the technology's trajectory rather than be forced off it later.
That trajectory is visible in the controller's move to a non-commercial licence at 1.16 (F1, F18), in clan's maintainers dropping ZeroTier during 2026 for meshes they already ran (F2, F13), and in clan moving deploy traffic to `p2p-ssh-iroh` (F3).
Performance is not a reason (F7).

tincr is Mic92's Rust implementation of tinc 1.1, at HEAD `fd92f216` (2026-11-17) with no release.
It ships `nixosModules.tincr` and `darwinModules.tincr` (aarch64-darwin only), relays through peers when no direct path exists, and punches UDP holes through observed addresses (F21).
Qubasa/infra's `services/tincr` (local clone `a00b9b1`, 2026-09-24; the GitHub repository returns 404) is a modern `clan.service` for it with hash-derived ULA addressing, a key generator, a host database from every peer's public key, `StrictSubnets`, and invitation hooks for non-clan devices; it has no darwin module, no `exports`, and hard-coded post-quantum crypto lines.
tincapp (`org.pacien.tincapp`, a C tinc 1.1 client) joins a tincr mesh provided every link it touches keeps tincr's default cipher and key exchange (F22); its Google Play build is installed on pixel11 (operator, 2026-11-17), which is the Android test device; pixel7 is mostly retired.

Stakeholders: the operator (crs58), who administers every host; christophersmith and janettesmith, the primary users of argentum and rosegold, whose laptops the operator administers remotely over the mesh; the agents that deploy and read the fleet.

## Goals / Non-Goals

**Goals:**

- Every fleet member (NixOS host, darwin host, Android device) reaches every fleet service and every other member by a canonical name `<name>.vanixiets.internal` over a tincr mesh with no single controller.
- One registry, `flake.lib.hosts`, is the only place a member's name or overlay address is written; the zone records, ssh blocks, known-hosts, certificate SANs, firewall interface keys and deploy targets are generated from it.
- The mesh is built in parallel task groups from one contract, mirrored alongside ZeroTier, and adopted at a single operator-approved cutover decision, after which ZeroTier is retired completely.
- Each host class has a stated recovery path that does not depend on the mesh, introduced where one is missing and warranted.
- The task groups decompose into a DAG of subagent tasks deliverable as stacked pull requests.

**Non-Goals:**

- A Headscale, NetBird or wireguard mesh; Headscale with self-hosted DERP is recorded as the fallback only.
- Kubernetes networking (ADR-009 D9.15's deferred wireguard admin overlay stays as decided there).
- Pinning ZeroTier's controller to 1.14.2 or changing the darwin ZeroTier package before retirement (Q1).
- Migrating Matrix history (D3).
- Post-quantum key exchange on a link to an Android client, which cannot carry it (D9).
- Changing what CAM-81 binds or how; only where its Task 2 reads addresses from (D5).

## The contract

Every task group builds against these names, and nothing else lands before them.
The table states the contract as it stands on `main`; a change to any row is designed and reviewed before it is built, and the sessions that read it are told before it lands.

| Kind | Name | Value or shape |
|---|---|---|
| Lib | `flake.lib.fleet.label` | `"vanixiets"` |
| Lib | `flake.lib.fleet.domain` | `"vanixiets.internal"` (`<label>.internal`) |
| Lib | `flake.lib.mesh.instance` | `"vanixiets"` (`fleet.label`): the clan instance name, the tincr network name and the hash seed |
| Lib | `flake.lib.mesh.prefixOf instance` | `fd` + sha256(`"tincr-" + instance`) hex 0–1, then three hextets from hex 2–13, as `/64`; for `vanixiets` this is `fd09:836d:82f8:3d7d::/64` |
| Lib | `flake.lib.mesh.addressOf instance name` | prefix plus the first four hextets of sha256(`name`), the same function the clan service and the invitation hook use |
| Lib | `flake.lib.mesh.port` | `655` (TCP and UDP) |
| Lib | `flake.lib.mesh.crypto` | `"default"`: the default of every member's `meshCrypto` (D9) |
| Lib | `flake.lib.mesh.resolvers` | `[ "cinnabar" "magnetite" ]`, each serving the zone on its own mesh address |
| Lib | `flake.lib.mesh.interface` | `{ nixos = "tinc-vanixiets"; darwin = "utun10"; }` (tincr's defaults: `tinc-<network>`, and unit `10 +` index) |
| Registry | `flake.fleet.hosts.<name>`, read through the alias `flake.lib.hosts.<name>` | one typed record per member, phones included; the mesh contract is the fields below, and the record's other fields (`memory`, `memoryGiB`, `nixClassic`, `machineCheck`, `stateVersion`, `tags`, `description`, `users`, `primaryUser`, `cloud`) are owned by the registry's other readers |
| Field | `system`, `class` | `system` is the Nix system or `null` for a phone; `class` is derived from it: `"nixos"`, `"darwin"` or `"android"` |
| Field | `fqdn` | `"<name>.${fleet.domain}"`, derived, never written |
| Field | `address` | `mesh.addressOf mesh.instance name`, derived, never written |
| Field | `endpoints` | `[ "<public name or address> [port]" ]` other peers dial; `[ ]` behind NAT (cinnabar and magnetite have one each) |
| Field | `meshCrypto` | `"default"` or `"pq"`, default `mesh.crypto`; `"pq"` writes `SPTPSCipher` and `SPTPSKex` into the member's host file on every peer; a phone's record refuses `"pq"`. Every NixOS and darwin member is `"pq"`, the phones `"default"` |
| Field | `deployUser` | `"root"` for NixOS, the admin account for darwin, `null` for android |
| Field | `targetHost` | `"<deployUser>@<name>.zt"`, derived, `null` without a `deployUser`: the one address every deploy path names (darwin `clan.core.networking.targetHost`, inventory `deploy.targetHost`, the fleet deployer's probe); D13 moves it to `fqdn` at the flip |
| Field | `enrolled` | derived: whether `sops/machines/<name>` exists in the committed flake source; only enrolled non-phone members are peers |
| Field | `services` | service labels this member declares; the canonical name `<label>.${fleet.domain}` of each one not parked (`flake.lib.publishedServices`) resolves to it |
| Field | `zerotier` | `{ address; memberId; }`, transitional, deleted at retirement; the only home of a ZeroTier address in the tree |
| Lib | `flake.lib.meshRecords` | list of `{ name; address; }` for every member's `fqdn` and every published service label, the zone's single source |
| Lib | `flake.lib.ztRecords` | cinnabar's `.zt` records, `{ name; address; }`, until retirement |
| Lib | `flake.lib.meshHostFiles` | every peer's and device's host file as each peer renders it, for the phones' bundles |
| Lib | `flake.lib.meshInterfaces config` | firewall interface keys: `[ (zerotier key) "tinc-vanixiets" ]` until retirement, `[ "tinc-vanixiets" ]` after; every opening on the mesh uses it |
| Module | `flake.modules.{nixos,darwin}.mesh-hosts`, darwin option `vanixiets.hosts` | each NixOS and darwin member's hosts entries from `meshRecords` and `ztRecords` (D19), held by `flake.lib.meshHostsObligations` on every machine check |
| Lib | `flake.lib.networkTargetObligations` | every machine's clan network resolution logs in as its `deployUser`, and clan's and the inventory's target is the registry's `targetHost` (D13), asserted on every machine check |
| Service | `modules/clan/services/tincr` | `clan.service` `tincr`, role `peer`, settings `endpoints`, `devices`, `crypto` (per peer); `nixosModule` and `darwinModule` per instance; `exports.networking.priority = 1100` and per-peer `peer.hosts` and `peer.user` (`deployUser`) |
| Inventory | `flake.clan.inventory.instances.vanixiets` | module `tincr`; every enrolled NixOS and darwin member in `peer` with its `endpoints` and `meshCrypto`; phones in `devices` with the public key they joined with (pixel11 today) |
| Certificates | SANs and principals | the otel ingress certificate (`otel-cert` on magnetite) and each builder's `nix-grpc-cert` carry the member's `fqdn` and address and its ZeroTier name and address until retirement, read from the registry; each NixOS host's `openssh-cert` names only `<name>.<domain>` for each sshd search domain, `[ "zt" fleet.domain ]`, read from `flake.lib.fleet` (`inventory/services/sshd.nix`), and no address |

Every address in the table is computable at evaluation time from a name, so no consumer reads a vars file to learn one.
A key change does not move an address; renaming a member does, and is a deliberate act.

## Task-group DAG

```mermaid
flowchart LR
  C[C contract: flake.lib.fleet, flake.lib.mesh, flake.lib.hosts schema, O07/O08] --> R[R registry consumers: zone generation, resolvers, split DNS, ssh blocks, known-hosts, meshInterfaces, gate hook]
  C --> T[T tincr clan service: NixOS + darwin modules, vars, host database, exports, crypto setting, terranix port]
  C --> A[A Android: tincapp enrolment and network.conf]
  C --> K[K CAM-81 Task 2 rewrite]
  C --> M[M Matrix as matrix.vanixiets.internal]
  C --> B[B break-glass analysis and paths]
  T --> S[S service mirroring: caddy names, listeners, SANs, sshd principals]
  R --> S
  T --> V[V mirror acceptance]
  R --> V
  S --> V
  A --> V
  M --> V
  B --> V
  R --> N[N mesh names on every node: hosts entries, darwin splice, partition test]
  T --> N
  N --> V
  V --> X{X cutover decision, operator}
  X -->|approve| F[F flip defaults: targetHost, ssh, agent endpoints, DNS, clan domain]
  F --> Z[Z retire ZeroTier]
  Z --> E[E close-out: specs rebase, docs, verify]
  X -->|reject| H[fallback: keep ZeroTier; Headscale + DERP as a new change]
```

C is a serial prefix of one small pull request.
R, T, A, K, M and B are authored in parallel by separate subagents, each owning disjoint files (plan.md lists them); S starts once R's helper names and T's interface name exist, which the contract already fixes, so S can be authored in parallel and only its deploy waits for T's deploy.
N (group 15, D19) was added after R and T landed: it reads R's records and the resolvers' modules and T's service, and its runtime evidence (15.6, 15.7) is read at V.
V is the integration point where every group's evidence is read together; X is the only operator decision; F and Z are sequential and Z is the only irreversible group.
Each group is one stacked pull request on top of C, except A and B, whose work is mostly runtime (A adds one package; B adds a module only if D4 warrants one).

## Decisions

### D1: One change with parallel task groups and one cutover decision

- **Choice**: a single change whose task groups (C, R, T, A, K, M, B, S) build the tincr mesh and mirror every name and service over it while ZeroTier stays untouched, followed by one operator-approved cutover decision (X) that gates flipping the defaults (F) and retiring ZeroTier (Z).
- **Rationale**: while ZeroTier runs unchanged the system is redundant, so nothing before X needs its own go/no-go; the one dependency between workstreams (the zone needs the mesh addresses) is fixed in the contract rather than by sequencing.
  CAM-106 already ran two phases inside one change.
- **Alternatives considered**: a staged series of four changes (groundwork, tincr pilot, iroh, retirement), rejected because it serialized work that redundancy makes safe to parallelize and put a go/no-go at every stage; a single big-bang switch, rejected because it gives no point at which the new mesh is proven before the old one is gone.

### D2: Canonical names `<name>.vanixiets.internal` from a transport-neutral `flake.lib.hosts`

- **Choice**: every member and service gets the canonical name `<name>.vanixiets.internal`; `flake.lib.hosts` is extended to every member with the fields in the contract, and the zone records, ssh blocks, known-hosts, certificate SANs, firewall interface keys and deploy targets are generated from it.
  No field is named after a transport except the transitional `zerotier` attribute, which is deleted at retirement together with every reader of it.
  O07 and O08 in `docs/notes/development/architectural-principles.md` are rewritten to name `flake.lib.hosts` and its fields and marked resolved by this change.
- **Rationale**: ICANN reserved `.internal` for private use in 2024, so it is never delegated and never collides with a public name; the fleet label lets a second fleet reuse the framework as `<name>.<fleet>.internal`.
  `flake.lib.hosts` already has consumers, so extending it moves them rather than adding a second registry (F17).
  Nesting the ZeroTier fields under one transitional attribute keeps a single registry (O07's intent) while making the retirement diff one attribute per member plus its readers.
- **Alternatives considered**: a new `flake.machines.<host>.meta` namespace as O07/O08 wrote, rejected because it would leave `flake.lib.hosts`'s consumers on a second registry; keeping `.zt` as an alias, rejected (operator) because it names the transport and is not reserved; a subdomain of an owned domain, rejected because public certificates would publish host names in certificate transparency logs and the names would depend on keeping the registration; `.vanixiets` and `home.arpa`, rejected as unreserved and residential-scoped respectively; a separate `flake.lib.zerotierHosts` table, rejected because it splits a member's identity across two registries for the life of the mirror.
- **Boundary**: first-party source; consumers read it at evaluation, so the delivered configuration of a host changes only when that host deploys (Migration Plan lists the waves).

### D3: Matrix is redeployed fresh as `matrix.vanixiets.internal`

- **Choice**: tuwunel on cinnabar gets `server_name = "matrix.vanixiets.internal"` on an emptied database; accounts are re-registered with the registration token, the hermes bot re-invited, and `hermes-agent.nix`'s `channelsAllowlist`, `homeRoom` and `homeRoomName` re-pointed to the new IDs; openclaw's two `matrix.zt` references are updated though openclaw stays disabled.
- **Rationale**: a homeserver's server name is the suffix of every user ID, room ID and alias it creates and the name its signing keys are bound to, so renaming it changes the identity of everything already stored; tuwunel's example configuration states the server name "CANNOT BE CHANGED AFTER WITHOUT A DATABASE WIPE" (`tuwunel-example.toml`, read 2026-11-17).
  The server was a test server and its history is not needed (operator), so a fresh start costs nothing a migration would save.
- **Alternatives considered**: keeping one `matrix.zt` record indefinitely, rejected because it keeps `.zt` alive for one host and the history it preserves is not wanted; a second homeserver beside the old one, rejected as needless.

### D4: Break-glass access is decided per host class

- **Choice**: a recovery path that does not depend on the mesh is required for every host the operator administers remotely, and is introduced only where none exists:

| Host class | Members | Path independent of the mesh | Action here |
|---|---|---|---|
| VPS with a public address | cinnabar, magnetite (Hetzner); galena, scheelite (GCP, when provisioned); electrum (disabled in terranix) | SSH on the public address (CAM-81's rollback already uses `root@magnetite.scientistexperience.net`), the provider console, and clan `emergency-access` for boot failures | record each host's public endpoint in `endpoints`; prove `clan machines update <host> --target-host root@<public>` once per VPS before Z |
| NixOS behind NAT | pyrite | none today besides ZeroTier, which Z removes | pyrite needs unattended remote recovery, because it runs VM tests and remote builds (operator, 2026-11-17); `p2p-ssh-iroh` (NixOS-only, its own QUIC hole punching and relays, a separate failure domain from tincr) is the leading candidate, chosen at B from evidence that it reaches pyrite with tincr stopped, as clan instance `iroh` with pyrite its only server; the service has no client role, the `clan` CLI on stibnite is the client; because pyrite's inventory target wins over network selection and `clan ssh` has no network option (clan-core `d718bcf9`), it is used only through `clan ssh pyrite --ssh-option ProxyCommand "<dumbpipe> connect <ticket>"` and `--target-host "ssh://root@pyrite?ProxyCommand=<dumbpipe> connect <ticket>"` |
| darwin laptops | stibnite, argentum, rosegold | the person at the machine boots the previous nix-darwin generation with an administrator password; iroh has no darwin module | document the person-at-the-machine steps (runbook `break-glass-recovery.md`) for argentum (christophersmith; admin `cameron`), rosegold (janettesmith; admin `cameron`) and stibnite (the operator, `crs58`); no new transport; blackphos is a reserved name with no machine and no person, so it is not covered (operator, 2026-11-18) |
| Android | pixel11; pixel7 best-effort | not administered over the mesh | none |

- **Rationale**: two paths are worth their cost only where losing the one path leaves a host unreachable when it matters; for the VPSes a second path already exists, for the Macs the only remote-independent path is a person, and pyrite, which runs VM tests and remote builds unattended, is the one host that needs a new one.
- **Alternatives considered**: adopting iroh fleet-wide as a second transport, rejected because it carries no service traffic, cannot serve the Macs, and adds nothing while ZeroTier remains; ruling iroh out, rejected (operator) as overzealous.
- **Precondition (iroh on pyrite)**: the server's ticket is a public var, so anyone holding it reaches pyrite's sshd through iroh's relays, and SSH authentication is the only guard; iroh is deployed only once pyrite's sshd accepts keys only.
  On 2026-11-17 `PasswordAuthentication = false` and `PermitRootLogin = "prohibit-password"`, and `KbdInteractiveAuthentication = true` (the NixOS default) with `UsePAM = true` was enabled, but pyrite's PAM `sshd` auth stack is a single `auth required pam_deny.so`, so PAM denied all keyboard-interactive authentication (live `/etc/pam.d/sshd`, read 2026-11-18; `docs/notes/development/hardware/pyrite-fido2-login-design.md`; `logs/cam109-evidence/7.2-iroh-prereqs-20261117-205427.log` for the settings).
  `KbdInteractiveAuthentication = false` removes the path, so it stays closed if pyrite's PAM `sshd` stack ever gains a `sufficient` rule, such as the FIDO2 design's global u2f switch.
  The operator approved iroh on pyrite on 2026-11-18, conditional on `KbdInteractiveAuthentication = false` fleet-wide, made as a separate change and deployed before this one is published; keeping the ticket secret (forcing the generator's `ticket` file to `secret = true` in pyrite's configuration) remains the alternative.
  The generator's vars (`vars/per-machine/pyrite/p2p-ssh-iroh-iroh/`, four files) are present: an operator `clan machines update rosegold` from the join committed them on 2026-11-18 at 02:34Z, and they were routed into this change.

### D5: CAM-81's Task 2 is rewritten here to read the neutral registry

- **Choice**: task group K edits CAM-81's own artifacts (`design.md` D7, `tasks.md` 2.1–2.2, `plan/task-2.md`, its interface contract table) on CAM-81's chain under CAM-81's story, so that CAM-81 reads members and canonical overlay addresses from `flake.lib.hosts.<host>.address` and ZeroTier addresses from `flake.lib.hosts.<host>.zerotier.address`, adds no field named `zt`, and states that its ZeroTier MAC pinning (`flake.lib.zerotierMac`, the `09-zerotier` neighbour entries) and its address binding on ZeroTier sources are removed at this change's retirement, when the binding's addresses become the tincr ones.
  CAM-81 holds its Task 2 until C lands (operator, 2026-11-17; its tasks 1.1–1.3 are done and 2.x not started), and K then rewrites it.
- **Rationale**: the contract's author is best placed to state how CAM-81 consumes it, and doing it as a task here keeps the rewrite inside the DAG instead of as a note someone has to act on; editing on CAM-81's chain keeps each change's artifacts with its own story.
- **Alternatives considered**: recording the dependency for CAM-81's owner only, rejected because CAM-81 is In Progress and would otherwise build seven `zt` fields this change must undo (F15); letting CAM-81 land as written and rewriting after, rejected for the same reason.

### D6: tincr through a first-party clan service written with Qubasa/infra as reference

- **Choice**: `modules/clan/services/tincr/` is a first-party `clan.service` written for this repository, using Qubasa/infra `services/tincr/default.nix` at `a00b9b1` only as a design reference, with that provenance recorded in its README; tincr itself enters as a flake input `tincr` (`github:Mic92/tincr`, `inputs.nixpkgs.follows = "nixpkgs"`) pinned in `flake.lock`, its `nixosModules.tincr` and `darwinModules.tincr` imported by the service's `perMachine`.
  Beyond what Qubasa's covers: a `darwinModule` per instance mapping to `services.tincr` on darwin; `exports.networking.priority = 1100` and per-peer `peer.hosts` from `flake.lib.hosts.<name>.fqdn`; crypto as the `crypto` setting (D9); the address function in `flake.lib.mesh`, shared by the service and the registry; tincr's in-mesh DNS stub not enabled (D11).
- **Rationale**: Qubasa's service already solves keys, host database, addressing, `StrictSubnets` and phone invitations in the modern service shape; clan-core and clan-community have no tincr service (re-verified at clan-core `d718bcf9`).
  Priority 1100 places tincr above wireguard (1000) and ZeroTier (900) and below `internet` (2000) and iroh (3000) in clan's network list.
- **Alternatives considered**: vpn-bench's `clanModules/tincr`, rejected as benchmark-shaped (a `bootstrap` role, `Slice = benchmark.slice`, upstream `services.tinc` with tincr as the package, no darwin); mulatta/dots' naru modules, rejected because their host database lives in an external flake and keys are prompted; waiting for a clan-core tincr service, rejected because there is no sign of one.
- **Boundary**: vendored-versus-first-party: the service is first-party code and is not tracked against Qubasa's clone; tincr stays a third-party input whose upgrades are flake-lock bumps.
  Qubasa/infra carries no licence file, so its code is all rights reserved and is not copied (operator, 2026-11-17); no licence is asked for, because the service is first-party and copies nothing from it, and it stays credited as a design reference (operator decision 2026-11-18, task 3.1).
  Source-versus-delivered: the darwin module's launchd daemon and `/etc/resolver` file are delivered by activation, so they are verified on the host after activation, not by reading source.

### D7: Hash-derived IPv6 ULA addressing, IPv6 only

- **Choice**: one `/64`, `fd09:836d:82f8:3d7d::/64`, derived from the instance name; each member's address is the prefix plus 64 bits of sha256 of its name; the service asserts that every derived address in the inventory and `devices` is unique; the mesh carries no IPv4.
- **Rationale**: addresses computable at evaluation time make the zone, SANs, known-hosts, firewall and deploy targets pure functions of the registry, and phones get the same function through the invitation hook.
  The only IPv4 consumers of ZeroTier's `10.147.17.0/24` are cinnabar's caddy and dnsmasq listen lists (which also listen on IPv6), the disabled openclaw, one check fixture and a comment, so IPv4 brings nothing to carry over.
  macOS was the one platform that looked like a consumer (finding F34): a Mac with no IPv6 default route asks its `/etc/resolver` resolvers for A records only, so AAAA-only names failed for `getaddrinfo` callers. That need is met without IPv4 by a `flags` line in the zone files (resolved 2026-11-18, see "Open Questions" 1): `flags aaaa` in `/etc/resolver/vanixiets.internal`, which requests no A records because the zone has none and an A question stalls `getaddrinfo` for 30 s while the resolvers are unreachable (D19, task 15.6), and `flags a aaaa` in `/etc/resolver/zt`, whose service names have A records on ZeroTier's IPv4. IPv4 still has no consumer.
- **Alternatives considered**: addresses generated as vars, rejected because every consumer would then read vars files at evaluation, as `otel-collector-config` and `otel-collector-darwin` do today with `vars/shared/zerotier-ip-magnetite-zerotier`; an IPv4 subnet beside the ULA, rejected for want of a consumer.
- **Fallbacks for macOS name resolution (F34)**: the first, a generated `/etc/hosts` block on each Mac spliced between markers on activation as krebs/kartei does for retiolum (`modules/retiolum/darwin.nix:33-56` at `06e8a4e`) and lassulus runs on barnacle (`machines/barnacle/retiolum.nix:50-71` at `999bd92`), is now built for every node for a different reason, partition tolerance (D19); since mDNSResponder answers `/etc/hosts` names before AAAA suppression, every name the block lists resolves on a Mac whatever the resolver files' flags. mulatta/dots' darwin tincr module (`darwinModules/naru.nix` at `dbed6d2`) configures no name resolution, so its Macs reach peers by literal address, as our generated ssh blocks already do. The `flags` lines stay for names the block does not list. The remaining fallback, taken only on its trigger:
  1. IPv4 on the mesh beside the ULA, `10.36.0.0/16` (prototype `logs/f34-dualstack-prototype.diff`). Trigger: a consumer that can use only IPv4 needs the mesh.

### D8: darwin through tincr's darwin module on every Mac

- **Choice**: the service's `darwinModule` configures `services.tincr.networks.vanixiets` (launchd daemon `org.tincr.vanixiets`, `utun10`, addresses through tincr's `tinc-up`) on stibnite, argentum and rosegold (blackphos is a reserved name with no machine and joins when a machine takes it), and writes `/etc/resolver/vanixiets.internal` naming both resolvers.
- **Rationale**: tincr's darwin module supports aarch64-darwin only; all four Macs are aarch64-darwin (`nixpkgs.hostPlatform = "aarch64-darwin"` in each machine module and in `flake.lib.machineSystems`, read 2026-11-17).
  It also removes the hand-installed cask and hand admission, so the Macs join from the inventory like the NixOS hosts.
- **Alternatives considered**: tincr through Homebrew or by hand, rejected as a repeat of today's out-of-band ZeroTier install; wireguard for the Macs, rejected because it is hub-and-spoke and unnecessary once tincr's darwin module covers them (F22).
- **Boundary**: source-versus-delivered: the darwin module has no `openFirewall`, `dns` or `socketActivation` options, so what reaches the host is read after activation (`launchctl print system/org.tincr.vanixiets`, `ifconfig utun10`, `scutil --dns`).

### D9: The key exchange is chosen per host, post-quantum between every NixOS and darwin member

- **Choice**: each registry record carries `meshCrypto`, passed to the service as that peer's `crypto` setting.
  `"pq"` writes `SPTPSCipher = aes-256-gcm` and `SPTPSKex = x25519-mlkem768` into the member's host file as every peer renders it; `"default"` writes neither, so the link uses ChaCha20-Poly1305 and X25519.
  Every NixOS and darwin member is `"pq"`: the six NixOS hosts first, then stibnite, argentum and rosegold one at a time. An android member cannot carry the hybrid exchange, so a phone's record refuses `"pq"` and the phones stay classical.
- **Rationale**: tincr applies `SPTPSCipher` and `SPTPSKex` per link, only when both ends' host files ask for them, and ignores them in `tinc.conf` (tincr `docs/COMPAT.md`, `docs/OPERATING.md` "Post-quantum key exchange"); so a link between two NixOS or darwin members takes the hybrid exchange and every link to a phone stays classical.
  A C tinc node such as tincapp ignores the two lines in other members' files and keeps the defaults on its own links, which `vmTests.x86_64-linux.tincr-mesh` witnesses with a C tinc device joined to a `"pq"` hub.
  One fleet-wide switch could not be rolled out host by host: each end decides a link's exchange from its own copies of both host files, and a pair whose files disagree does not fall back to the classical exchange and does not connect. So a host and its peers must run commits on the same side of a change to that host's `meshCrypto`: the servers moved together, each Mac moved alone, and after its switch a host is never activated from, or rolled back to, a commit older than the switch.
- **Alternatives considered**: tincr's default crypto mesh-wide, the instance's first setting, with `"pq"` available but not enabled; replaced once the servers could move together.
  tincr's own Android app is in the pinned source (`tincr-app`, with an `android-mesh` check) but its publication was not verified (2026-11-18); revisit the phones' client, and their crypto, when it is published.

### D10: Android through tincapp

- **Choice**: each phone is a `devices` entry with its Ed25519 public key and enrols by a `tinc invite` from cinnabar.
  The invitation carries only the inviter's host file (tincr `crates/tinc-tools/src/cmd/invite.rs`); cinnabar's `invitation-created` hook hands the phone its derived address, and its `invitation-accepted` hook writes that `Subnet` into cinnabar's runtime copy of the phone's host file, which otherwise holds only the key and hides the declared one.
  A package `tincapp-network-<phone>` renders the phone's `network.conf` (`Address = <address>/128`, `Route = <prefix>`, `DNSServer` for both resolvers, `SearchDomain = vanixiets.internal`, `AllowFamily = 2`), its `tinc.conf` (`StrictSubnets = yes`, `Broadcast = no`, `LocalDiscovery = yes`) and `hosts/` with every other member's host file from `flake.lib.meshHostFiles`, never the phone's own, which the join wrote with its key and port; the operator places them in tincapp's network directory and re-copies `hosts/` after any member is added or rekeyed.
  The phone's VPN is IPv6 for the mesh with IPv4 allowed through to the underlying network, because Android blocks every address family a VPN configures no address, route or name server for (tincapp user documentation, `network.conf` `AllowFamily`, read 2026-11-17).
  tincapp also learns other members' keys only from `hosts/`: as a C tinc client it asks for an unknown key with `REQ_PUBKEY`, which tincr refuses, so a phone missing a member's file cannot reach that member (finding F33, task 4.3).
  pixel11 is the test device and the only phone in the cutover verification; pixel7 enrols best-effort, and nothing in V, X, F or Z depends on it, including its own ZeroTier removal (operator, 2026-11-17).
- **Rationale**: tincapp runs no `tinc-up` and takes its interface addresses, routes and DNS servers only from `network.conf` (tincapp user documentation, read 2026-11-17), so the file is the Android equivalent of the darwin resolver file and the NixOS network unit.
- **Alternatives considered**: tincr's own Android app, rejected while its publication is unverified (it is in the pinned source); dropping `StrictSubnets` on the phone instead of shipping `hosts/`, rejected because the phone would then accept any member's claim to any address; keeping the phones on ZeroTier, rejected because it keeps the controller alive for two devices.

### D11: The zone is generated and served by dnsmasq on two resolvers

- **Choice**: a generated dnsmasq configuration on cinnabar and magnetite answers `vanixiets.internal` from `flake.lib.meshRecords`, listens on each resolver's own mesh address, and forwards everything else to quad9 as cinnabar does today; NixOS clients route `~vanixiets.internal` to both resolvers through systemd-networkd on `tinc-vanixiets`, darwin clients through `/etc/resolver/vanixiets.internal`, phones through `DNSServer` in `network.conf`.
  tincr's in-mesh DNS stub is not enabled.
- **Rationale**: tincr's stub can answer service names through `Alias` lines in host files (tincr `crates/tinc-conf/src/vars.rs`), but it exists only on tincr nodes and does not forward: tincapp has none and its `DNSServer` must be a real name server that also forwards, and a stub beside dnsmasq would be a second source for the same names; dnsmasq on two resolvers keeps `flake.lib.meshRecords` the one source for every member class and removes the single name server that cinnabar is today.
  Forwarding stays because tincapp's `DNSServer` makes the resolver the phone's only one while the VPN is up.
  Since D19 every NixOS and darwin peer also answers the zone itself from a hosts file generated from the same `flake.lib.meshRecords`, so on those peers the resolvers answer only names the hosts file does not list; the stub stays off, and the resolvers stay for the phones, which have no hosts file, for names outside the hosts file, and as the fallback for any peer whose hosts file is missing or older than the registry.
- **Alternatives considered**: the tincr stub with `Alias` names on NixOS and darwin plus dnsmasq for the phones, rejected because two answerers for one suffix can disagree; one resolver on cinnabar, rejected as a single point of failure the migration is meant to remove.

### D12: StrictSubnets on every node, no TunnelServer

- **Choice**: every node runs `StrictSubnets = yes`, so a node accepts a subnet only from the host file the inventory generated; no node runs `TunnelServer`.
- **Rationale**: tincr's gossip is unsigned and any admitted node can otherwise claim another's subnet (`docs/OPERATING.md:3-7`); `StrictSubnets` closes that, and it is what makes declaring phones in `devices` meaningful.
  `TunnelServer` stops a node forwarding gossip between its meta connections, which would cut the peer discovery hole punching relies on, and every member is administered by the operator.
- **Alternatives considered**: `TunnelServer` on the VPSes, rejected because it turns them into concentrators and blocks peers behind NAT from learning each other's addresses; `UPnP = yes` (tincr's PCP and UPnP-IGD port mapping), not enabled because it opens ports on the routers of other people's homes, and recorded as a wave-3 option if NAT traversal (9.5) proves weak.
- **Consequence**: adding a member means every peer must redeploy and restart tincd, because a reload does not apply `StrictSubnets` changes (tincr `docs/COMPAT.md`); NixOS peers restart when their host files change, darwin peers reload the daemon on activation because its definition carries a hash of the host files, and each phone re-copies `hosts/` from its package.
  The invitation hooks cover the inviter only, and a phone is invited before it is declared, because `tinc invite` refuses a name whose host file exists.

### D13: Deploy targets are generated from the registry and flipped at cutover

- **Choice**: at F, the registry's `targetHost` becomes `"${deployUser}@${fqdn}"`, which the inventory `deploy.targetHost` of each NixOS machine, darwin `clan.core.networking.targetHost` and the fleet deployer read, and clan `meta.domain` becomes `flake.lib.fleet.domain` in the same change, because a NixOS machine's clan default target is `root@${networking.fqdn}` and `flake.lib.networkTargetObligations` holds it equal to the registry's; the service's `exports.networking` lists every peer so clan's network view includes the mesh. The flip creates and regenerates no credential: clan regenerates a generator only when its `validationHash` changes, `openssh-cert`'s is a set of search domains that the domain change leaves equal, and `nix-grpc-cert`'s SAN string keeps each builder's ZeroTier address first until the retirement.
- **Rationale**: an explicit target keeps deploys predictable, and an override (`--target-host root@<public>`) is the break-glass path for the VPSes (D4).
  Because clan uses inventory `deploy.targetHost` first and skips network selection when it is set (`clan_lib/network/network.py:211-234`), the priority export does not choose deploy paths while targets are set; it becomes the deploy path only if a later change removes the targets, which is noted rather than done here.
  That holds only for the inventory target. Finding F36 (2026-11-18): darwin machines set `clan.core.networking.targetHost`, which clan tries after every network (step 3, `clan_lib/network/network.py:304-316` at clan-core `d718bcf9`), so `clan machines update argentum` took the tincr export, and a network logs in as its peer export's `user`, root when null (`network.py:36-41`, `network/direct.py:46-55`): it tried `root@argentum.vanixiets.internal` and was refused. The service now exports `peer.user = hosts.<name>.deployUser`, so clan's own resolution gives `cameron@argentum.vanixiets.internal`, `cameron@rosegold.vanixiets.internal` and `crs58@stibnite.vanixiets.internal`, and `flake.lib.networkTargetObligations`, asserted on every `nixos-<host>` and `darwin-<host>` check, requires every network export of a machine to log in as its `deployUser`.
  The fix (#4030) has been on `main` since about 00:15Z on 2026-11-19, and deploys of both Macs have since used it end to end: on 2026-11-19, `clan machines update rosegold` and `clan machines update argentum`, with no `--target-host`, copied the closure to `cameron@<mac>.vanixiets.internal` over tincr (task 9.11).
- **Alternatives considered**: removing inventory targets now and relying on priority selection, rejected because clan's selection would pick `p2p-ssh-iroh` (3000) over tincr wherever B adds it, turning a break-glass path into the default.

### D14: One firewall helper for the mesh interfaces

- **Choice**: `flake.lib.meshInterfaces config` replaces `flake.lib.zerotierInterfaces` and the seven raw `zt+` sites; it returns ZeroTier's backend-specific key and `tinc-vanixiets` during the mirror and `tinc-vanixiets` alone after Z; every opening uses it.
  `nginx-metrics-location`'s `allow` becomes the mesh prefix from `flake.lib.mesh`.
  The ZeroTier MSS clamp is retired, not ported: tincd clamps TCP MSS itself (`ClampMSS = yes` by default, `docs/TROUBLESHOOTING.md:49`).
- **Rationale**: one helper makes the mirror and the retirement single edits.

### D15: Certificates reissued from the registry

- **Choice**: the otel ingress certificate's SANs and each nix-grpc builder certificate's SANs are generated from `flake.lib.hosts`: during the mirror they carry both the ZeroTier entries and the canonical name and mesh address; Z reissues them without the ZeroTier entries; `otel-ca` and the nix-grpc CA are unchanged.
  sshd's certificate `searchDomains` gains `vanixiets.internal` at S and loses `zt` at Z, so clan reissues the host certificates with the new principals.
- **Rationale**: a client connecting by the new name or address must find it in the certificate before F flips any endpoint.
  Every vars regeneration runs with `CLAN_NO_COMMIT=1` (clan commits by itself otherwise) and only for the named generators.

### D16: Checks on the lowest rung that observes each failure

- **Choice**:
  - `flake.lib.mesh` gets a nix-unit test beside it: the prefix for `vanixiets`, two known host addresses, the address of a phone computed by the invitation hook's shell formula equal to the Nix function's, and uniqueness over the registry.
  - The tincr service gets a clan VM test (one public node, two behind separate NATs on the pattern of tincr's `nix/nixos-test-nat.nix`, an undeclared node and a device) asserting a direct UDP link between the two NATed nodes, resolution of a member and a service name through the generated zone, an undeclared key refused at authentication, `StrictSubnets` ignoring a declared node's undeclared subnet (the forged-subnet case, its witness), and a device joining by invitation that cinnabar then routes.
  - Registry-to-consumer relations that are pure generation are not re-checked (a check restating the generator is vacuous); the existing machine checks (`nixos-<host>`, `darwin-stibnite`) evaluate the consumers.
  - `darwin-mesh-resolver-flags` (x86_64-linux, one attribute whose host list is the inventory's darwin machines; finding F34): every Mac's rendered `/etc/resolver/vanixiets.internal` has a first `flags` line of exactly `aaaa`, and its `/etc/resolver/zt` where rendered one of exactly `a` and `aaaa`. It is not a restatement of the generator: the line is the fix for a macOS behaviour the generator's other output does not show, and a refactor that drops it, adds `a` to the mesh zone's line, or a host whose file is overridden fails here before a Mac falls back to A-only or stalls on A questions. Its judge rejects a mesh-zone file with no `flags` line, a mesh-zone file whose first `flags` line is `a aaaa`, and a `zt` file whose first `flags` line is `aaaa`. The `zt` branch needs no change when 12.1 removes `zt-dns.nix`.
  - `flake.lib.meshHostsObligations` (D19), asserted by `modules/checks/machines.nix` on every `nixos-<host>` and `darwin-<host>` check beside the deploy-record and resolver-reload obligations: each machine's hosts entries (`networking.hosts`, `vanixiets.hosts`), read as name to addresses, equal the records' for every name under the fleet domain or `.zt`, a NixOS host's own `fqdnOrHostName` exempt. It is not a restatement of the generator: it reads the records and the evaluated option independently of the module's address-to-names grouping, so it fails for a host that lost the module and for another definition that adds or forces an address for a mesh name. nixbot evaluates `checks.aarch64-darwin` on every pull request and an evaluation error fails there whatever the best-effort setting, so the darwin hosts are held too. The machine checks already evaluate each configuration, so the obligation adds tens of kilobytes to their evaluation; a standalone x86_64-linux check judging every peer, measured at 454 MB for its drvPath, was the rejected alternative. `mesh-hosts-obligations` (x86_64-linux, literal fixtures) holds the judge itself: it accepts exact entries, ignores other names and the own name, and finds one problem in each of a conflicting address, a missing name, a moved address, a stray name and a `.zt` name without its IPv4 address.
  - `etc-hosts-splice` (x86_64-linux and aarch64-darwin, the deployed build): the darwin splice against fixture files, for preserved lines, idempotence, replacement in place, removal and unpaired markers.
  - `vmTests.x86_64-linux.tincr-mesh-partition` (D19): with both resolvers shut down, two peers still resolve each other's names through `getaddrinfo` and connect.
  - Retired at Z: `zerotier-mss-clamp`, `zerotier-mss-clamp-runtime` and its `-nftables` variant, `zerotierone-controller`.
  - Renamed or re-pointed: `ssh-identity`, `ntfy-tls-verification`, `obs-query`, `otel-collector-config`, `otel-collector-darwin`, `nix-builders-wiring`, `fleet-ingress`, `caddy-root-from-vars`, `devloop-ingest`.
- **Rationale**: the placement ladder in `preferences-nix-checks-architecture`; the VM test is the only regulator that can observe NAT traversal and StrictSubnets.
  Every new or changed check records its evaluation cost before and after.

### D17: Spec deltas state the end state and are rebased at close-out

- **Choice**: this change's deltas now modify only the requirements whose meaning changes (the ingress receiver's address, the ZeroTier admission requirement, the notification-service and stibnite reachability assumptions, the `overlay network` designation) and add the mesh capabilities; E rebases every delta onto the corpus as it stands then and extends them to every remaining requirement that names ZeroTier, `.zt` or an `fddb:` address (73 matches in 9 specs on 2026-11-17).
- **Rationale**: those remaining mentions are evidence of live state, which changes only at F and Z, and CAM-81 and others modify the same requirements before this change can archive.

### D18: Headscale with self-hosted DERP is the fallback, not built

- **Choice**: if X rejects tincr, ZeroTier stays as it is, tincr is removed or left dormant by the operator's choice, and a new change proposes Headscale with self-hosted DERP on cinnabar, preceded by A3's benchmark with NAT in the path.
- **Rationale**: Headscale has the strongest native clients on every platform here; it needs a clan service and its own controller, which is why it is the fallback rather than the lead.

### D19: Every NixOS and darwin node answers mesh names from a generated hosts file

- **Choice**: each NixOS and darwin peer maps every `flake.lib.meshRecords` name, and until Z every `.zt` name cinnabar's dnsmasq serves (`flake.lib.ztRecords`), to the registry's addresses in its own `/etc/hosts`; the resolvers of D11 stay.
  - NixOS: `flake.modules.nixos.mesh-hosts`, imported by the NixOS `base`, sets the typed `networking.hosts` (address to names) from the records, leaving out the host's own `fqdnOrHostName`, which NixOS maps to `127.0.0.2` (today `<host>.zt`; after F's `meta.domain` flip, `<host>.vanixiets.internal`).
  - darwin: nix-darwin at our pin (`ff0e21a4`) declares no hosts option and leaves `/etc/hosts` to macOS (its networking activation only moves a leftover `/etc/hosts.before-nix-darwin` back, `modules/networking/default.nix:205-208`). `modules/darwin/etc-hosts.nix` (darwin `base`) therefore declares `vanixiets.hosts` with the type of NixOS's `networking.hosts`, and at the end of nix-darwin's networking activation runs `flake.lib.etcHostsSplice`, which rewrites the block between two marker lines of the real `/private/etc/hosts`: lines outside the markers are never touched, the new file is written beside the old and renamed over it with the old owner and mode, nothing is written when the result is unchanged, an empty set removes the block and its markers, and unpaired markers leave the file untouched with a warning. `flake.modules.darwin.mesh-hosts` sets the option.
  - `.zt` names go in with every address cinnabar answers for them (cinnabar's ZeroTier IPv6 and `10.147.17.1` for the service names and `cinnabar.zt`, the ZeroTier IPv6 for the other machines), so no `.zt` name loses its A record; `flake.lib.ztRecords` is now the single source of cinnabar's `.zt` dnsmasq records and of these entries, and 12.1 removes it with `zt-dns.nix`.
  - Android stays on the resolvers: tincapp takes its name servers only from `network.conf` (A133) and has no hosts mechanism, so a phone's names still need a forwarding resolver it reaches over the mesh.
- **Rationale**: authority stays in the repository (operator, 2026-11-18): the entries are the registry's names, rendered per node at deploy; runtime naming between peers no longer depends on reaching a VPS.
  - Precedence on NixOS: every NixOS host's hosts database is `mymachines resolve [!UNAVAIL=return] files myhostname dns` with systemd-resolved enabled and `ReadEtcHosts` at its default (evaluated, `15.0-precedence-sources-*.log`); resolved answers from `/etc/hosts` before any DNS server and holds itself authoritative for every type of a name the file lists, so the A question for an IPv6-only name is answered empty without a query (systemd `src/resolve/resolved-etc-hosts.c:496-572` at `843bba8`), and it re-reads the file when its inode changes (`:363`), which a NixOS switch causes.
  - Precedence on macOS: `getaddrinfo` goes through Libinfo's `mdns` module to mDNSResponder (`lookup.subproj/search_module.c:985`, Libinfo-600), and mDNSResponder answers a new question from the records it parsed from `/etc/hosts` before it applies AAAA suppression (`mDNSCore/mDNS.c:5546` before `:5619`, mDNSResponder-2881.120.11; "SuppressUnusable does not affect questions that are answered from the local records (/etc/hosts)", `:12457`). Every listed name therefore resolves on a Mac whatever the flags of its `/etc/resolver` file (F34), and whether or not configd has re-read that file.
  - Delivery on macOS must change the file mDNSResponder watches: it opens `/etc/hosts` and re-reads it when that file is deleted, renamed or written (`mDNSMacOSX/mDNSMacOSX.c:5979-6052`, mDNSResponder-2600.140.3). A symlink into `/etc/static` would be stale, as the `/etc/resolver` links were (configd watches that directory and activation only repoints `/etc/static`), while the rename over the real file is a deletion of the watched file.
  - Offline members: the hosts file answers a member's name whether or not the member is online, as dnsmasq's static records already do, so nothing changes for names of offline members; a peer whose hosts file predates a registry change answers the old address until it deploys, which D12 already requires of every peer when a member is added.
  - Two answerers for one suffix (D11's objection to the tincr stub) do not disagree here: both render from `flake.lib.meshRecords`, and `flake.lib.meshHostsObligations` holds every machine's entries to it exactly.
  - Observed on stibnite (2026-11-18, task 15.6), formerly [INFERENCE]: on macOS the A question for a name the block lists only with an IPv6 address is not answered from the file and goes to the resolvers; Libinfo waits for both answers, up to `RES_MAXRETRANS + 5` seconds, shortening the wait only after an A answer (`lookup.subproj/mdns_module.c:1814-1833,2038`). With both resolvers unreachable and `flags a aaaa` in `/etc/resolver/vanixiets.internal`, `getaddrinfo` without a fixed family returned the hosts-file address after 30.005 s, once mDNSResponder timed out the A question it had sent 8 times (`logs/cam109-15.6-steady-before-20261118-130026.log` and its `-mdnsresponder.log`). Mitigation: `flags aaaa` in `/etc/resolver/vanixiets.internal`, so no A question is asked for the zone, which has no A records (D7). It supersedes the earlier candidate, a short resolver(5) `timeout` line (and, if useful, `search_order`), which would only have shortened the stall; `/etc/resolver/zt` keeps `flags a aaaa`, and its A question stays until 12.1 removes the file.
- **Alternatives considered**: `environment.etc."hosts"` on darwin, rejected because it replaces macOS's own file with a link into `/etc/static` that mDNSResponder never sees change, and nix-darwin's only handling of the file is to move a leftover `/etc/hosts.before-nix-darwin` back; declaring `networking.hosts` on darwin, rejected because it occupies nix-darwin's option name, which an upstream addition would collide with, while `vanixiets.*` is this repository's option namespace (`vanixiets.deployRecord`, `vanixiets.commitSigning`); kartei's activation snippet as it is, rejected because it runs only while enabled (so disabling it leaves the block behind), strips to the end of the file after an unclosed BEGIN, and rewrites the file on every activation; a caching forwarder on every node (dnsmasq, or dnscrypt-proxy forwarding rules), rejected because an uncached name still needs a resolver; tincr's DNS stub on every node, rejected as in D11; `.vanixiets.internal` only, leaving `.zt` on cinnabar, rejected because deploy targets and agent endpoints use `.zt` names until F; `.zt` with the IPv6 address only, rejected because resolved's authority over a listed name would drop the A record of the service names and `cinnabar.zt` on NixOS.
- **Boundary**: source-versus-delivered: the darwin block is written by activation, so it is verified on the Mac after activation (15.6); on NixOS `networking.hosts` is delivered as `/etc/hosts` by the switch (15.7).

## Risks / Trade-offs

- [Risk] tincr has no release, no root LICENSE file (only `Cargo.toml`'s GPL-2.0-or-later) and a small maintainer circle (F12, F21) → Mitigation: the flake input pins a reviewed revision; upgrades are deliberate lock bumps; ZeroTier stays untouched until X, and D18 is the exit.
- [Risk] TCP simultaneous-open punching fails behind port-translating NAT ("known v1 limitation") → Mitigation: UDP hole punching through observed addresses and relay through a peer remain; V observes what pyrite and a Mac behind real NAT actually get (`tinc -n vanixiets info <node>` reporting direct UDP versus "indirectly via").
- [Risk] Relay through a peer puts a third host on the path for members that cannot punch → Mitigation: the VPSes are the dialable peers; relayed traffic stays end-to-end encrypted by SPTPS between the two endpoints.
- [Risk] Unsigned gossip lets an admitted node reroute traffic → Mitigation: `StrictSubnets` on every node (D12); membership is the operator's inventory.
- [Risk] Qubasa/infra has no licence file → Mitigation: the service is written first-party with Qubasa's as reference only, so it needs no licence from that repository.
- [Risk] tincapp is a C tinc client pinned to the defaults, and a phone outside the inventory → Mitigation: a phone's record refuses `"pq"` (D9), so its own links stay classical; the device's key is declared in `devices`, so `StrictSubnets` accepts nothing else under its name.
- [Risk] Two resolvers double the zone's moving parts → Mitigation: both render from the same `flake.lib.meshRecords`, so they cannot disagree on content.
- [Risk] Every peer must redeploy to admit a new member (D12) → accepted; the fleet is twelve members.
- [Risk] Darwin hosts of other people (argentum, rosegold) lose remote administration if tincr fails there after Z → Mitigation: V requires a deploy over tincr to at least one of them before X; their recovery path is the person at the machine (D4).
- [Risk] Android runs one VPN at a time, and connecting tincapp disconnects the ZeroTier app (finding F32, task 4.3) → accepted: the phone cannot run the mirror beside ZeroTier, so its mirror test (9.4) is its cutover, and its rollback during the mirror and the soak is reconnecting the ZeroTier app.
- [Risk] A phone whose `hosts/` misses a member cannot reach it, because tincr refuses tincapp's `REQ_PUBKEY` (finding F33, task 4.3) → Mitigation: the operator checks after each copy that `hosts/` lists every member, reconnects, and copies again after any member change (`break-glass-recovery.md`, "pixel11").
- [Risk] On macOS, names with only an AAAA record fail for browsers, curl and Python, because the scoped resolvers request A records only on a Mac without an IPv6 default route (finding F34) → Mitigation (resolved 2026-11-18): `flags aaaa` in the mesh zone's file and `flags a aaaa` in the `zt` file make them request AAAA records (D7, "Open Questions" 1); `darwin-mesh-resolver-flags` holds every Mac's rendered files to them, task 9.10 records the runtime flags on each Mac, and D7 orders the fallbacks if a macOS release ignores the keyword. Since D19 every name the registry lists is also answered from each Mac's `/etc/hosts`, which AAAA suppression does not reach.
- [Risk] Each NixOS and darwin peer holds a static copy of the zone (D19), so a registry change reaches a peer only when it deploys → accepted: adding a member already requires redeploying every peer (D12), and the resolvers answer every name a peer's copy lacks.
- [Risk] On a Mac with both resolvers unreachable, a name listed only with an IPv6 address resolved only after the A question to the resolvers timed out, 30 s (D19, observed in task 15.6) → Mitigation: `flags aaaa` in `/etc/resolver/vanixiets.internal`, so the A question is not asked; task 15.6's re-run after activation records the result on stibnite.
- [Trade-off] Two certificate reissues (mirror and retirement) → accepted for a clean end state without ZeroTier SANs.
- [Trade-off] Running two meshes until Z costs ports, daemons and one more interface on every host → accepted as the price of a reversible path.
- [Trade-off] CAM-81 changes shape mid-flight (D5) → accepted to avoid building seven fields this change must undo.

## Migration Plan

Deployment waves (each host's behaviour changes only when it deploys; shared registry edits take effect host by host):

1. **Mirror (after C, R, T, S, A, M, B land)**: deploy cinnabar and magnetite first (dialable endpoints and resolvers), then pyrite, then activate the four Macs under the operator, each from the merged commit on `main` and never from the development join (`plan.md` "Global constraints"), then enrol the test phone.
   ZeroTier keeps carrying every default: `.zt` names, deploy targets and agent endpoints are unchanged.
   Rollback: remove the `tincr` instance and redeploy; nothing depends on it yet.
2. **Mirror acceptance (V)**: the matrix in tasks.md group 9, from each host class over tincr with the ZeroTier interface excluded from the route, recorded in `cutover.md`.
3. **Cutover decision (X)**: the operator approves or rejects in `cutover.md`, with date and evidence; rejection goes to D18.
4. **Flip (F)**: deploy targets, ssh short-alias HostNames, agent and builder endpoints, nix-builders addresses, clan `meta.domain`, sshd `searchDomains` and the docs move to canonical names; every host is deployed over its new name.
   Rollback: revert the flip pull request and redeploy over the `.zt` names, which still resolve.
5. **Soak**: seven days (operator, 2026-11-17) with ZeroTier running and unused; any regression reverts F.
6. **Retire (Z)**: delete the `zerotier` instance and its controller hooks, `zerotier-mss-clamp`, `zt-dns` (both), `zt-services-trust`'s ZeroTier naming, the casks, `zerotier-join`, the gate hook's `*.zt` rule, the transitional `zerotier` registry fields and their readers, CAM-81's ZeroTier pinning, the ZeroTier certificate SANs, GCP's `allow_zerotier` rule, the ZeroTier checks and VM tests; the operator removes the ZeroTier app from pixel11, and from pixel7 whenever it is next at hand, the controller's removal not waiting on pixel7.
   Irreversible in practice: the network's identity and controller state are discarded.
7. **Close-out (E)**: rebase and extend the spec deltas (D17), regenerate the satisfaction projection at archive, archive.

## Gate 1 modality verdicts

This table is the pre-apply spec-and-feature alignment record.
It carries one row per requirement in this change's five delta specs, removed and renamed requirements included, with the capability's stratum tag from the proposal and the modality that witnesses the requirement.

No row routes to a Gherkin scenario, so this change lays out no `.feature` file.
The repository has no BDD runner (no pytest-bdd, cucumber or behave dependency, and no `.feature` file in the tree), so a laid-out scenario would be an unbound surface nothing executes.
Every observable this change asserts is either a property of the evaluated configuration, the built packages or the source tree, which `nix eval`, `nix build`, the nix-unit test, the mesh VM test and content searches witness, or an observation against a deployed host, a phone or a certificate, which the mirror acceptance, the retirement and the integration verification witness as smoke tests recorded in `cutover.md` and `verify.md`.
Every scenario has a task that observes it except two, which are accepted unobserved and whose rows give the rationale.

| Requirement | Capability | Stratum | Modality | Witness |
|---|---|---|---|---|
| Every overlay member reaches every fleet service by its canonical name | `fleet-mesh` | behavioral | build gate (VM test, `nix eval`, `nix build`) and smoke (reachability matrix) | tasks 2.3, 2.4, 3.3, 4.2, 9.3, 9.4, 14.1, 15.1–15.4, 15.6, 15.7; the scenario "One name service is down" by task 14.1, which stops each name service once; the scenario "Both name services are down" by task 15.3's VM test (both resolvers shut down) and, from the fleet, by tasks 15.6 and 15.7 with the resolvers unreachable from one Mac and one NixOS host, and optionally 15.8 |
| Members behind address-translating routers reach each other without a coordinating host | `fleet-mesh` | behavioral | build gate (VM test) and smoke (hosts behind real routers, cinnabar stopped for a bounded window) | tasks 3.3, 9.5; the scenario "cinnabar is down" by task 9.4, which stops `tincr-vanixiets` and `dnsmasq` on cinnabar for a recorded window and observes pyrite and a Mac reaching each other and resolving through magnetite |
| Only members the operator declares are admitted, each only at its own overlay address | `fleet-mesh` | behavioral | build gate (VM test, negative control, `nix eval`) | tasks 3.3 (an undeclared key refused at authentication; a declared node's undeclared subnet routed by no peer, the witness for `StrictSubnets`; a device joining by invitation routed at its own address), 3.4, 3.5 |
| The fleet declares each overlay member once | `fleet-mesh` | behavioral | build gate (`nix eval`, drvPath identity), content search and review | tasks 1.2, 2.1, 2.5, 11.1, 12.1; the scenario "A record is edited by hand" by review, as it states; the scenario "A host is added" is accepted unobserved: adding the phones and every host to the registry in 1.2 and deploying them in group 9 exercises it by construction, and an evaluation check over a synthetic host is optional future work |
| The chat service is identified by its canonical name | `fleet-mesh` | behavioral | build gate (`nix eval`) and smoke (chat service) | tasks 6.1, 6.2 |
| Each remotely administered host has a recovery path | `fleet-mesh` | behavioral | smoke (public-address deploy, pyrite with the mesh stopped) and delivered runbook | tasks 7.1, 7.2, 7.3, 9.8; the scenario "The overlay network fails on another person's laptop" is accepted unobserved: the recovery is performed by the laptop's person on their own machine, so the written steps of 7.3 are the deliverable |
| The overlay network is the fleet's only private network | `fleet-mesh` | behavioral | build gate (`nix eval`), content search and smoke (every host and pixel11) | tasks 11.1, 11.2, 12.1, 12.4, 12.5, 14.1 |
| flake.lib.hosts declares every overlay member | `fleet-mesh-interface` | interface | build gate (`nix eval`) | task 1.2 |
| A member's name and address are derived, never written | `fleet-mesh-interface` | interface | build gate (`nix eval`, nix-unit) and content search | tasks 1.1, 1.2; the scenario "A literal address reappears" by task 2.1's `fd09:836d:82f8:3d7d:` search |
| ZeroTier addresses live only in a transitional registry field | `fleet-mesh-interface` | interface | content search and build gate (`nix eval`) | tasks 2.1, 12.1; the scenario "After retirement" by 12.1's searches and its `nix eval` of the registry |
| The mesh prefix and addresses are pure functions of names | `fleet-mesh-interface` | interface | build gate (nix-unit, mutant) | task 1.1 |
| Derived addresses are unique | `fleet-mesh-interface` | interface | build gate (evaluation, negative control) | task 3.4 (`addressCollision`) |
| Every peer runs StrictSubnets without TunnelServer | `fleet-mesh-interface` | interface | build gate (VM test, `nix eval`) and smoke (delivered configuration) | tasks 3.3, 3.4, 3.5; the scenario "A peer's delivered configuration is read" by tasks 9.1 (cinnabar) and 9.3 (stibnite), which read `/etc/tinc/vanixiets/` |
| The tincr service joins every NixOS and darwin machine from the inventory | `fleet-mesh-interface` | interface | build gate (`nix eval`) and smoke (deployment) | tasks 3.5, 3.6, 9.1, 9.2, 9.3 |
| The service exports the mesh to clan's network selection | `fleet-mesh-interface` | interface | build gate (service evaluation) and smoke (`clan network list`) | task 3.4 (`exports.networking.priority = 1100`); the scenario "Clan lists the network" by task 9.3's `clan network list` on stibnite |
| Each member's key exchange follows its registry record | `fleet-mesh-interface` | interface | build gate (evaluation, negative control) and runtime (VM test) | "A server's and a Mac's host files are read": `flake.lib.meshHostFilesObligations` on every machine check (each peer's rendered host files equal `flake.lib.meshHostFiles`) and `checks.x86_64-linux.mesh-crypto`'s cinnabar, stibnite and pixel11 controls (task 3.8); "A phone in the mesh's devices is set to post-quantum": the registry's `meshCrypto` assertion calls `flake.lib.meshCryptoProblem`, whose message `mesh-crypto` checks (task 3.8); "A C-tinc device joins post-quantum peers": `vmTests.x86_64-linux.tincr-mesh` (`0a482a9e18`), run by the weekly `enormous-tests.service` on pyrite and on demand, not by a pull request's gate |
| Two name services answer the zone from the registry | `fleet-mesh-interface` | interface | build gate (`nix build`, VM test) and smoke (resolution, forwarding, each service stopped once) | tasks 2.3, 3.3, 3.4 (tincr's DNS stub off), 9.4, 14.1; the scenario "A name outside the zone is resolved" by task 9.4's `dig A example.org` against each name service |
| Every member class routes the zone to both name services | `fleet-mesh-interface` | interface | build gate (`nix eval`, `nix build`) and smoke (`resolvectl`, `scutil --dns`) | tasks 2.4, 4.2, 9.2 (`resolvectl status` and `query` on pyrite), 9.3, 9.4 |
| Every NixOS and darwin member answers the zone from its hosts file | `fleet-mesh-interface` | interface | build gate (`meshHostsObligations` on every machine check with a mutant per class, `mesh-hosts-obligations` fixtures, `etc-hosts-splice` with a mutant, VM test with a mutant) and smoke (delivered `/etc/hosts`, resolvers unreachable) | tasks 15.1–15.4 (the three scenarios: the machine checks' obligation, `tincr-mesh-partition`, `etc-hosts-splice`), 15.6 (stibnite), 15.7 (a NixOS host) |
| One helper names the mesh interfaces for every firewall opening | `fleet-mesh-interface` | interface | build gate (`nix eval`) and content search | tasks 1.3, 2.2 (its search covers `"tinc-vanixiets"` as well as the ZeroTier keys), 12.1 |
| Deploy targets are generated from the registry | `fleet-mesh-interface` | interface | build gate (`nix eval`) | task 11.1 |
| Certificate names are generated from the registry | `fleet-mesh-interface` | interface | delivered certificate (`openssl`) | tasks 8.2, 12.2 |
| This capability states its own trust boundary | `fleet-mesh-interface` | interface | capability text and delivered README | specs text and the proposal; task 3.4, whose verify line reads the README's trust-boundary section against this requirement |
| The ingress receiver accepts only certificate holders on magnetite's overlay address | `fleet-ingress-interface` | interface | build gate (collector check, mutants, VM test) and smoke (refused request at deploy) | tasks 2.2, 8.4 (`otel-collector-config`, `fleet-ingress`), 9.7 |
| ZeroTier admission requires redeploying the controller (removed) | `bare-metal-install-path` | behavioral | content search and smoke (retirement) | tasks 12.1, 12.4 |
| Overlay admission requires redeploying every member | `bare-metal-install-path` | behavioral | build gate (`nix eval`) and smoke (deployment order) | tasks 1.2, 3.4, 3.5, 9.1, 9.2 |
| Grounded vocabulary for behavioral requirements | `world-assumptions` | world | designation table and its lint | the table itself |
| A33 — The fleet's notification service on cinnabar is reachable over the overlay network and is the single delivery path | `world-assumptions` | world | violation-condition witness | its own scenarios |
| A65 — A store-built binary on stibnite reaches the ingress over the overlay network | `world-assumptions` | world | violation-condition witness | its own scenario; task 9.7 repeats its comparison |
| A128 — `.internal` is reserved for private use and is never delegated | `world-assumptions` | world | violation-condition witness | its own scenario |
| A129 — A Matrix homeserver's server name cannot change once it holds data | `world-assumptions` | world | violation-condition witness | its own scenario |
| A130 — Two tincr nodes behind address-translating routers reach each other directly by UDP when both routers keep a source port, and through another node otherwise | `world-assumptions` | world | violation-condition witness | its own scenario; tasks 3.3, 9.5 observe it |
| A131 — tincr's subnet gossip is unsigned, and StrictSubnets accepts a subnet only from the node's own host file | `world-assumptions` | world | violation-condition witness | its own scenario; task 3.3's refusal case is its regulator |
| A132 — A C-tinc client joins a tincr mesh only on tincr's default cipher and key exchange | `world-assumptions` | world | violation-condition witness | its own scenario |
| A133 — tincapp configures its interface only from its network file | `world-assumptions` | world | violation-condition witness | its own scenario; task 9.4's rows from pixel11 observe it |
| A134 — macOS sends names under a domain to the name servers its resolver file for that domain lists | `world-assumptions` | world | violation-condition witness | its own scenario; task 9.3's `scutil --dns` observes it |
| A135 — macOS answers a name its hosts file lists from that file, before any name server | `world-assumptions` | world | violation-condition witness | its own scenario; task 15.6 observes it on stibnite |
| A142 — macOS asks a domain's name servers only for the address types its resolver file's flags line names | `world-assumptions` | world | violation-condition witness | its own scenario; task 9.10's `scutil --dns` and task 15.6's run after activation observe it |

No row carries an `est-property`, `est-contract`, or `est-symbolic` modality, so this change carries no executable-specification-testing obligation.

## Open Questions

Resolved by the operator on 2026-11-17:

1. **Qubasa/infra's licence.** No licence file means all rights reserved: the service is written first-party with Qubasa's as reference only and needs no licence from that repository, so none is asked for (operator decision 2026-11-18, task 3.1).
2. **CAM-81 sequencing.** CAM-81 holds its Task 2 until C lands; K then rewrites it (its tasks 1.1–1.3 are done, 2.x not started).
3. **pyrite's recovery path.** pyrite needs unattended recovery, because it runs VM tests and remote builds; B leans to `p2p-ssh-iroh` for pyrite and decides from evidence.
4. **Which phone has tincapp.** pixel11, the test device and the only phone in the cutover verification; pixel7 enrols best-effort and gates nothing.
5. **Soak length.** Seven days.
6. **Linear project.** No fleet, infrastructure or networking project exists in the workspace (checked 2026-11-17), so CAM-109 stays in "Migrate to nixbot and herculesCI CI/CD".

None remained open at proposal time.

Opened 2026-11-18, resolved the same day:

1. **Mesh names on macOS (finding F34), resolved by a resolver flag.** macOS's `getaddrinfo` without a fixed address family, which browsers, curl and Python use, failed for names that have only an AAAA record: every `.vanixiets.internal` name and the machine `.zt` names such as `magnetite.zt`.
   `scutil --dns` showed both `/etc/resolver` resolvers, `zt` and `vanixiets.internal`, flagged "Request A records" only.
   Cause, from Apple's source (configd-1405.100.8, mDNSResponder-2881, Libinfo-600): a resolver file without a `flags` line inherits configd's global query flags, which request AAAA records only when some network service has an IPv6 default route; `getaddrinfo` with no flags means `AI_ADDRCONFIG` on macOS, which mDNSResponder turns into suppressing AAAA queries to a resolver not flagged for them. The Mac's ULA addresses do not count, which is why Linux and Android, whose rules differ, resolved the names.
   Resolution: configd reads a `flags` line in a resolver file (`dnsinfo/dnsinfo_flatfile.c:74,380-394,520-522`, present since configd-596, OS X 10.10, undocumented in resolver(5)) whose words replace the inherited flags, so `modules/system/mesh-dns.nix` adds `flags aaaa` (first `flags a aaaa`, narrowed on 2026-11-18 after task 15.6 observed the A question's 30 s stall, D19) and `modules/system/zt-dns.nix` adds `flags a aaaa`. AAAA queries are enabled for the two zones only; other names keep the Mac's own flags.
   Evidence (stibnite, macOS 26.7.1): with `flags a aaaa` in two narrow resolver files, both resolvers showed "Request A records, Request AAAA records", `getaddrinfo` with no flags and with `AI_ADDRCONFIG` returned the AAAA for `matrix.vanixiets.internal` and `magnetite.zt`, and `curl https://matrix.vanixiets.internal/_matrix/client/versions` answered HTTP 200 over `fd09:…:ed58:9f7e`; removing the files restored the failure (`logs/f34-morning-flags-test-20261118-102740.log`). Zen (Firefox engine) fetched https://matrix.vanixiets.internal/_matrix/client/versions during the test window (`logs/f34-morning-flags-matrix-url.json`, 27 versions r0.0.1–v1.19). Safari and Chrome were not tested: Chrome by source falls back to `getaddrinfo` with `AI_ADDRCONFIG` when `/etc/resolver` files exist, and Safari is unconfirmed. The overnight snapshots and live SCDynamicStore experiments are under `logs/f34-snap-before-20261118-021842/`.
   Directions not taken: IPv4 on the mesh (dual stack) and a generated `/etc/hosts` block, kept as D7's fallbacks with their triggers; interface-scoped SCDynamicStore DNS state from the tincr daemon, which works but depends on a private configd key and must be republished after every reboot.
   The darwin rows of V (9.4) and the cutover decision (10.1) no longer wait on this; 9.10 records the runtime evidence on each Mac after activation.
