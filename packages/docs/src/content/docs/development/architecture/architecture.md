---
title: System Specification
---

Architecture specification for the vanixiets multi-machine infrastructure following AMDiRE methodology.

## Scope and Boundaries

This infrastructure manages a heterogeneous fleet of nix-darwin workstations, a bare-metal NixOS laptop and NixOS cloud servers, with several users, through declarative Nix configuration.
The system provides unified deployment, configuration management, secrets distribution, and cloud infrastructure provisioning for both personal workstations and cloud servers.

### System boundary

Within scope: Machine configuration management, cloud infrastructure provisioning, deployment orchestration, secrets management, package composition, and home environment configuration.

Outside scope: Application development, data processing pipelines, container orchestration, and end-user application logic.
These capabilities may run ON the infrastructure but are not managed BY the infrastructure configuration.

### Machine fleet

The host registry `flake.fleet.hosts` in `modules/lib/hosts.nix` lists every machine, one record per host carrying its system, class, tags, cloud provider and description; the clan machines and the clan inventory are computed from it.
A record whose `system` is null (the phones) is a mesh member without a Nix configuration.

Cloud machines are declared in `modules/lib/cloud-machines.nix`, from which `modules/terranix/` makes their cloud resources, and each carries an `enabled` toggle for cost control, so a machine with a configuration is not necessarily provisioned.
All machines are managed through a single configuration repository with cross-platform module sharing.

### User management

The accounts are the directories under `modules/home/users/`.
Which account lives on which host, and whether it is that host's primary or admin account, is the host-user relation in `modules/lib/host-users.nix`; homes are built from those attachments by `modules/system/home-manager-integration.nix`.
Older machines use the admin account `crs58`, newer ones `cameron`, an alias of the same person.
A module with a user name written into it follows one of the two, and which one is right depends on the machine.

### Architectural principles

Feature-based organization means defining capabilities once in aspect directories and importing them in machine configurations.
Adding AI tooling across all machines requires creating a single module, not editing multiple host files.

Explicit dependencies ensure no implicit wiring through specialArgs or hidden autowiring.
Module imports show exactly what each configuration depends on.

Separation of concerns means infrastructure provisioning (terranix), deployment orchestration (clan), system configuration (nixos/nix-darwin), and user environment (home-manager) are distinct layers with clear boundaries.

Declarative infrastructure stores all configuration in Nix expressions under version control.
Infrastructure state is derivable from repository content, not manual procedures.

Small fixes are preferred to rolling the whole system back; the overlays with several channels make them possible.
A broken package can fall back to its stable version without rolling back the entire nixpkgs flake.lock.

## Component Model

The infrastructure composes four major subsystems that integrate through well-defined interfaces.
These subsystems build on a three-layer foundation.

### Layer 0: Module system foundation

The nixpkgs module system provides the primitives for configuration composition.
Every module in the infrastructure is a deferred module that delays evaluation until the final configuration is computed.

**Core primitives:**

- **lib.evalModules**: Fixpoint computation that resolves module definitions into final configuration
- **deferredModule type**: Delayed evaluation enabling modules to reference the final merged result
- **Option merging**: Type-specific merge functions with priority handling

This foundation explains why the deferred module composition works: deferredModule values merge by concatenating their modules, so several files can contribute to one namespace, and auto-discovery works because import-tree simply adds modules to the imports list without changing evaluation semantics.
Per option, the definitions form a list that the priority filter narrows and the option type's merge folds.
The result is independent of module order only for commutative merges; list, `lines` and module merges follow definition order.
modules/README.md, "Where order is written", lists where the repository writes that order.
Importing a module twice applies it once only when the module has a stable key.
A file import is keyed by its path, and an anonymous module needs a `key` attribute.
For this reason, modules exported through flake.lib.exportAs (modules/lib/export-as.nix) carry the key `vanixiets/<key>`.

See [Module System Primitives](/concepts/module-system-primitives/) for detailed explanation of deferredModule and evalModules.

### Layer 1: Flake-parts framework

Flake-parts wraps nixpkgs' evalModules for flake composition, providing ergonomic access to the module system in the flake context.

**What it provides:**

- Wraps evalModules for flake outputs (class "flake")
- Defines flake.modules.* namespace convention (deferredModule type)
- Provides perSystem abstraction (per-system evaluation with class "perSystem")

Flake-parts is NOT a module system primitive; it is a framework that makes the module system convenient for flake outputs.

### Layer 2: Deferred module composition organization

The deferred module composition organizes deferred modules by aspect rather than by host.

**What it provides:**

- Auto-discovery via import-tree (automatic imports list population)
- Directory-based namespace merging (deferredModule concatenation)
- Aspect-oriented structure (modules organized by feature, not host)

### Deferred module composition subsystem

The module organization subsystem provides module organization and auto-discovery through deferred module composition.
Every nix file under modules/ is a flake-parts module that exports to flake.modules.* namespaces.
The import-tree mechanism by Victor Borja auto-discovers modules without manual registration.

**Directory structure**:

```
modules/
├── clan/              # Clan integration layer
├── darwin/            # nix-darwin modules (per-aspect)
├── home/              # home-manager modules (per-aspect)
├── machines/          # Machine-specific configurations
├── nixos/             # NixOS modules (per-aspect)
├── nixpkgs/           # Overlay architecture
├── system/            # Cross-platform system modules
├── terranix/          # Cloud infrastructure
└── checks/            # Validation and testing
```

**Namespace exports**: Modules export to namespaces for consumption by other modules.
Each file in modules/home/ai/ defines its own part, flake.modules.homeManager.ai-<harness>; modules/home/ai/default.nix lists the parts in flake.lib.homeAiParts and defines flake.modules.homeManager.ai as their imports, and checks.x86_64-linux.structure-aspect-parts fails on a part in no list.
The other home aggregates (tools, development, ...) still merge every file in their directory that assigns into them.

**Machine configuration pattern**: A host's composition is the named module `flake.modules.<class>."machines/<class>/<name>"`, defined in `modules/machines/<class>/<name>/default.nix`, which imports the named modules `flake.modules.<class>.<name>` the host takes.
With this feature-based organization, capabilities are defined once and consumed everywhere.
An account's home reaches a host through an attachment `flake.fleet.hosts.<host>.users.<account>` in modules/lib/host-users.nix, not through the host's imports.
modules/README.md is the map of the module tree, its named modules and the routes by which they reach a configuration.

### Clan subsystem

The clan subsystem orchestrates deployment across the machine fleet and manages system-level secrets.
Clan provides machine registry, inventory system for service coordination, vars/generators for secret generation, and deployment tooling.

**Machine registry**: The typed host registry flake.fleet.hosts (modules/lib/hosts.nix) is the authoritative list of fleet members, one record per host.
flake.clan.machines (modules/clan/machines.nix) and the inventory's machines (modules/clan/inventory/machines.nix) are computed from it.
Each record whose system is not null becomes a clan machine that imports its host module and sets nixpkgs.hostPlatform to that system.

**Inventory system**: Service instances assign roles to machines by inventory tags, by relation records, or by naming a machine for a single-host role.
The tincr instance, the private network, makes every enrolled NixOS host and Mac of the registry a peer; phones are declared as devices.
User instances take their machines from the accounts' attachments in modules/lib/host-users.nix (flake.lib.hostsOfAccount).

**Fleet obligations**: Fleet rules are `fleetObligations.<key>` entries (modules/lib/fleet-obligations.nix), and modules/checks/machines.nix folds the entries for a configuration's class into that configuration's machine check.

**Vars and generators (clan vars)**: System-level generated secrets including SSH host keys, keys of the private network, LUKS/ZFS encryption passphrases, and service credentials.
Generated via clan vars generate, stored encrypted in vars/ directory with age encryption.

**Deployment tooling**: Unified command interface for installation (clan machines install), updates (clan machines update), and secret management (clan vars generate).
Same commands work across darwin and nixos platforms.

### Terranix subsystem

The terranix subsystem provisions cloud infrastructure by converting Nix module configuration to Terraform JSON.
It manages VM creation on Hetzner Cloud and GCP with toggle mechanism for cost control.

**Provider modules**: Separate modules for each cloud provider (modules/terranix/hetzner.nix, modules/terranix/gcp.nix) with shared base configuration.
Each provider defines resources, networking, and provisioning logic in Nix expressions.

**Toggle mechanism**: Boolean options control resource creation (machines.scheelite.enabled).
Disabling expensive GPU instances removes them from Terraform state without destroying configuration.
Re-enabling recreates resources from same Nix expressions.

**Clan handoff**: Terranix creates VMs with base images, clan installs NixOS and deploys configuration.
Clear separation between infrastructure provisioning and system deployment.

### Overlay composition subsystem

The overlay composition subsystem implements a five-layer nixpkgs overlay architecture.
With these layers, single packages can be fixed without system-wide flake.lock rollbacks.

**Layer 1 - Multi-channel access (modules/nixpkgs/overlays/channels.nix)**: The first layer provides pkgs.stable (OS-specific stable nixpkgs), pkgs.unstable (explicit unstable), and pkgs.nixpkgs (main unstable).

**Layer 2 - Platform-specific stable fallbacks (modules/nixpkgs/overlays/stable-fallbacks.nix)**: The second layer selectively uses stable versions for completely broken unstable packages.
Platform conditionals isolate fixes to affected systems (isDarwin, isLinux, specific architecture).

**Layer 3 - Custom packages (pkgs/by-name/)**: The third layer provides custom derivations organized in flat pkgs-by-name structure following nixpkgs RFC 140.
Packages like atuin-format, markdown-tree-parser, starship-jj auto-discovered via pkgs-by-name-for-flake-parts.

**Layer 4 - Per-package overrides (one file per package under modules/nixpkgs/overlays/, such as bitwarden-cli.nix)**: The fourth layer applies build modifications using overrideAttrs for wrapping, patches, and compilation fixes.

**Layer 5 - External flake overlays (wrapper modules)**: The fifth layer integrates overlays from flake inputs through wrapper modules in modules/nixpkgs/overlays/.
Each wrapper module (nuenv.nix) registers its external overlays under its name in nixpkgsOverlaysByName, as every internal overlay file does.

**Composition order**: overlayOrder in modules/nixpkgs/compose.nix lists the overlay names, internal and external, in the order they apply, and a new overlay's name is appended to it.
compose.nix turns that list into the read-only nixpkgsOverlays, composes nixpkgsOverlays with lib.composeManyExtensions, and merges the custom packages last.
Each overlay sees the package set as the overlays listed before it leave it; a registered name missing from overlayOrder, or a listed name no file registers, fails evaluation.

## Function Model

Each subsystem provides distinct capabilities that compose to deliver the complete infrastructure.

### Deferred module composition functions

**Module auto-discovery**: The import-tree mechanism scans modules/ recursively and imports every .nix file as flake-parts module, except where a part of its path starts with an underscore.
Adding new module requires only creating file, no flake.nix updates.

**Namespace aggregation**: Most home aggregates merge every file in their directory that exports to the same namespace.
The `ai` aggregate and the NixOS and darwin `base` aspects are lists instead.
Each of their files defines its own part (modules/home/ai/claude-code/ defines flake.modules.homeManager.ai-claude-code), and the list file names it (flake.lib.homeAiParts in modules/home/ai/default.nix).
checks.x86_64-linux.structure-aspect-parts fails on a part in no list.

**Cross-platform module sharing**: Home-manager modules work on both darwin and nixos.
An account's home, `flake.users.<account>.modules`, is composed the same way on every host the account is attached to, darwin or NixOS, through the home-manager-integration module of the host's class (modules/system/home-manager-integration.nix).

**Feature composition**: Host modules import named modules rather than individual files.
Changes to feature modules propagate automatically to all consuming machines.

### Clan-core functions

**Unified deployment**: Single command interface deploys to any machine regardless of platform.
The command clan machines update stibnite deploys to darwin laptop.
The command clan machines update cinnabar deploys to nixos server.

**Service coordination**: Inventory instances coordinate multi-machine services.
The private network, a tincr mesh of equal peers, is configured on every member through a single inventory definition.

**Secret generation**: Vars system generates machine-specific secrets automatically.
SSH host keys, private network keys and encryption passphrases are created by clan vars generate.

**Secret distribution**: Generated secrets encrypted with age keys and distributed to machines during deployment.

**Rollback capability**: Deployment failures can roll back to previous configuration.

### Terranix functions

**Infrastructure provisioning**: Creates cloud VMs with networking, storage, and base OS.

**Cost control**: Toggle mechanism enables/disables expensive resources without destroying configuration.
Setting machines.scheelite.enabled = false removes GPU instance from terraform state.

**Multi-cloud abstraction**: Same Nix patterns work across Hetzner and GCP.
Provider differences isolated in provider modules.

**State management**: Terraform state persisted and encrypted for infrastructure tracking.

### Overlay composition functions

**Stable fallback**: Broken unstable packages use stable versions without rolling back entire nixpkgs.
Layer 2 stable fallbacks enable per-package channel selection.

**Upstream patch application**: A per-package overlay applies an upstream PR's patch to the one affected package with overrideAttrs and fetchpatch before the fix reaches the nixpkgs channel.

**Platform-specific fixes**: Conditionals in Layer 2 isolate fixes to affected systems.
Darwin-only issues don't affect linux builds.

**Custom package distribution**: Layer 3 provides packages unavailable in nixpkgs.

**Build customization**: Layer 4 modifies package builds without forking nixpkgs.

## Behavior Model

Key workflows that demonstrate how the subsystems interact to accomplish infrastructure operations.

### Machine deployment workflow

Initial machine installation from bare metal or cloud VM to fully configured system.

**Terranix provisioning (cloud machines only)**:

1. Define machine in modules/terranix/\{hetzner,gcp\}.nix with resource specification
2. Run nix build .#terraform to generate terraform JSON
3. Execute terraform apply to create cloud VM with base OS
4. Terraform provisioner waits for SSH availability
5. Handoff to clan installation

**Clan installation (all machines)**:

1. Machine has a record in flake.fleet.hosts (modules/lib/hosts.nix), from which modules/clan/machines.nix generates its clan machine importing the host module from its namespace
2. Run clan machines install \<machine\> --target-host root@\<ip\>
3. Clan builds system configuration for target platform
4. Clan partitions disks and installs NixOS/nix-darwin
5. Clan deploys initial configuration with generated secrets
6. Machine boots into configured system

**Ongoing updates**:

1. Edit configuration in modules/
2. Commit changes to git
3. Run clan machines update \<machine\>
4. Clan builds new system configuration
5. Clan deploys to target machine
6. System switches to new configuration

### Secret distribution workflow

Managing secrets with clan vars for machine-level secrets and sops-nix for user-level secrets.

**Clan vars (machine secrets)**:

1. Define secret generators in clan vars configuration
2. Run clan vars generate to create/update secrets
3. Secrets encrypted with age keys derived from machine SSH host keys
4. Encrypted secrets stored in vars/\<machine\>/\<service\>/
5. Clan deployment decrypts and installs secrets on target machine
6. Services access secrets through standard nixos/darwin secret paths

**sops-nix (user secrets)**:

1. Add a creation rule for secrets/home-manager/users/\<username\>/ in .sops.yaml (the root keys, the recovery key, the home's key)
2. Edit with sops secrets/home-manager/users/\<username\>/secrets.yaml
3. Add secret keys and values in editor
4. Secrets decrypt with the home's age key in ~/.config/sops/age/keys.txt (generated in that account on that workstation), or on NixOS the key hm-sops-bridge delivers
5. Reference secrets in home-manager modules via sops.secrets
6. Deployment decrypts secrets to home directory

**Age key management**: Both systems use age key infrastructure.
Machine keys derived from SSH host keys.
User keys stored in standard age location.

### Package fix workflow

Handling broken nixpkgs packages through overlay composition without system-wide rollbacks.

**Decision tree**: When package breaks after nixpkgs update:

1. Multiple packages affected → Consider flake.lock rollback, then selective stable fallbacks
2. Upstream fix exists in PR → Use Layer 1 patches (infra/patches.nix)
3. Package completely broken → Use Layer 2 stable fallbacks (stable fallback)
4. Package builds but has issues → Use Layer 4 overrides (build modifications)

**Stable fallback (Layer 2)**:

1. Edit modules/nixpkgs/overlays/stable-fallbacks.nix
2. Add package to appropriate platform conditional (isDarwin, isLinux)
3. Document with hydra link and removal condition
4. Test with nix eval .#legacyPackages.\<system\>.\<package\>.name
5. Commit change
6. Remove when upstream fix lands in unstable

**Upstream patch (per-package overlay)**:

1. Identify upstream PR with fix
2. Add an overlay for the package whose overrideAttrs appends the PR's patch, fetched with fetchpatch, to the package's patches
3. Get hash from nix build failure output
4. Test with nix build .#legacyPackages.\<system\>.\<package\>
5. Commit change
6. Remove when PR merges and reaches channel

**Build modification (Layer 4)**:

1. Create modules/nixpkgs/overlays/\<package\>.nix registering nixpkgsOverlaysByName.\<package\>, and append its name to overlayOrder in modules/nixpkgs/compose.nix
2. Add package = prev.package.overrideAttrs customization
3. Document issue, reference, TODO, date added
4. Test with nix build
5. Commit change
6. Remove when upstream fixes build issues

### Service coordination workflow

Deploying multi-machine services through clan inventory.

**Private network (tincr mesh)**:

1. Write the service in modules/clan/services/tincr/ and its instance in modules/clan/inventory/services/tincr.nix
2. The instance takes its peers from the host registry: every enrolled NixOS host and Mac
3. Generate each peer's key with clan vars generate and commit its public half
4. Deploy clan configuration to all machines; each gets the public keys of the others
5. Peers dial the members with public endpoints and find the rest through them
6. Members reach each other as \<hostname\>.vanixiets.internal

**User account distribution**:

1. Create user module in modules/home/users/\<username\>.nix
2. Define inventory instance in modules/clan/inventory/services/user-\<username\>.nix
3. Assign user to relevant machines
4. Deploy configuration updates
5. User accounts created with home directories and SSH access
6. User home-manager configuration applied

### Infrastructure scaling workflow

Adding new machines to the fleet.

**Cloud machine**:

1. Add resource definition to modules/terranix/\{hetzner,gcp\}.nix
2. Run terraform apply to provision VM
3. Create machine module at modules/machines/nixos/\<hostname\>/default.nix
4. Export to namespace: flake.modules.nixos."machines/nixos/\<hostname\>"
5. Add its record to flake.fleet.hosts in modules/lib/hosts.nix; modules/clan/machines.nix and modules/clan/inventory/machines.nix generate its clan machine and inventory machine from it
6. Give the record the inventory tags its services select, and add an attachment in modules/lib/host-users.nix for each account on it
7. Run clan machines install \<hostname\> --target-host root@\<ip\>
8. Machine joins fleet with full configuration

**Local machine (darwin laptop)**:

1. Create machine module at modules/machines/darwin/\<hostname\>/default.nix
2. Export to namespace: flake.modules.darwin."machines/darwin/\<hostname\>"
3. Add its record to flake.fleet.hosts in modules/lib/hosts.nix, from which its clan machine and inventory machine are generated
4. Add to relevant inventory services
5. Bootstrap with nix-darwin on local machine
6. Run clan machines update \<hostname\> for subsequent updates
7. Machine integrated into fleet management

## Interface Model

Integration points where subsystems exchange data and coordinate behavior.

### Deferred module composition to clan interface

**Namespace export → clan import pattern**: Machine modules export to flake.modules.\{darwin,nixos\}.* namespaces.
The clan machines (modules/clan/machines.nix) import from these namespaces, one per host registry record whose system is not null.

Integration point: config.flake.modules.\{darwin,nixos\}."machines/\{darwin,nixos\}/\<hostname\>"

A host is registered once, as its record in modules/lib/hosts.nix, while import-tree discovers its module.

**Clan services importing modules**: Clan service roles and inventory instances import named modules from the class namespaces.
The otel-collector service's agent role (modules/clan/services/otel-collector/service.nix) imports flake.modules.nixos.otel-collector-agent, and the nix-builders service's builder role (modules/clan/services/nix-builders/flake-module.nix) imports flake.modules.nixos.nix-sandbox-reaper.

Integration point: a clan service's role modules, and flake.clan.inventory.instances.\<service\>.roles.\<role\>.extraModules, import from namespaces.

### Terranix to clan interface

**Infrastructure provisioning to deployment handoff**: Terranix provisions cloud VMs with base OS (Ubuntu).
Terraform provisioner waits for SSH availability.
Clan installation deploys NixOS over base OS.

Integration point: Terraform provisioner.local-exec executes clan machines install.

**Output coordination**: Terranix outputs (IP addresses, resource IDs) available for clan configuration.
Machine networking configured using terraform output values.

Integration point: Terraform output variables consumed in nix configuration.

### Overlay to system interface

**Composed overlay to machine configuration**: The file modules/nixpkgs/compose.nix composes the overlays that files in overlays/*.nix register in nixpkgsOverlaysByName, in the order of its overlayOrder list, into flake.overlays.default.
Machine configurations import inputs.self.overlays.default.

Integration point: Machine nixpkgs.overlays = [ inputs.self.overlays.default ];

**perSystem packages to overlay**: Custom packages from Layer 3 (pkgs/by-name/) flow through perSystem.packages.
The file compose.nix integrates custom packages using withSystem pattern.

Integration point: customPackages = withSystem prev.stdenv.hostPlatform.system ({ config, ... }: config.packages or {});

### Secrets interfaces

**Clan vars to machine deployment**: Vars system generates secrets during clan vars generate.
Secrets encrypted with machine age keys derived from SSH host keys.
Deployment decrypts secrets to machine paths.

Integration point: clan.core.facts and age decryption during activation.

**sops-nix to home-manager**: User secrets defined in secrets/home-manager/users/\<username\>/secrets.yaml.
Home-manager modules reference sops.secrets."\<path\>".
Deployment decrypts secrets to home directory.

Integration point: sops.secrets configuration in home-manager modules.

**Age key infrastructure**: Both clan vars and sops-nix use age encryption with shared key infrastructure.
Machine keys: Derived from SSH host keys via ssh-to-age.
User keys: Stored in ~/.config/sops/age/keys.txt.

Integration point: .sops.yaml defines age keys for both systems.

## Data Model

Configuration flow from Nix expressions through evaluation to deployed system state.

### Configuration layers

**Source layer (git repository)**: Nix expressions in modules/, pkgs/, and configuration files.
Version controlled, human-editable, declarative specifications.

**Evaluation layer (nix evaluation)**: Nix expressions evaluated to attribute sets.
Auto-discovery imports modules.
Flake-parts composition merges configurations.
Overlays compose packages.

**Build layer (nix build)**: Evaluated configurations build derivations.
System closures assembled with all dependencies.
Packages built with overlay modifications applied.

**Deployment layer (clan/nix-darwin)**: Built system closures deployed to target machines.
Secrets decrypted and installed.
System activation switches to new configuration.

**Runtime layer (running system)**: Deployed configuration active on machine.
Services running, packages available, secrets accessible.

### Configuration flow

Nix expressions → import-tree auto-discovery → flake-parts composition → overlay application → system build → clan deployment → runtime activation.

Each layer transforms data: Source (text) → Evaluation (attribute sets) → Build (derivations) → Deployment (system closure) → Runtime (active system).

### Namespace data structure

**Modules export to structured namespaces**:

```nix
flake.modules = {
  darwin = {
    base = { ... };
    ssh-known-hosts = { ... };
    "machines/darwin/stibnite" = { ... };
  };
  nixos = {
    core = { ... };
    services = { ... };
    "machines/nixos/cinnabar" = { ... };
  };
  homeManager = {
    ai = { ... };
    core = { ... };
    development = { ... };
    "users/crs58" = { ... };
  };
};
```

Machine configurations traverse this structure via config.flake.modules.* to access aggregates.

### Overlay composition data flow

```
inputs (flake inputs)
  ↓
overlays/*.nix modules register in nixpkgsOverlaysByName.<name>, for example:
  ├─ channels.nix (Layer 1): Export stable/unstable/nixpkgs channels
  ├─ stable-fallbacks.nix (Layer 2): Selective stable fallbacks
  ├─ overrides.nix (Layer 4): Package build modifications
  ├─ nuenv.nix (Layer 5): External nuenv overlay
  └─ nvim-treesitter.nix (Layer 5): External nvim-treesitter overlay
  ↓
compose.nix: lib.composeManyExtensions config.nixpkgsOverlays (the names in overlayOrder)
  ↓
custom packages (Layer 3): pkgs/by-name/ derivations merged via //
  ↓
composed overlay (flake.overlays.default)
  ↓
machine nixpkgs (final package set)
```

Internal and external overlays compose uniformly via lib.composeManyExtensions on nixpkgsOverlays, in overlayOrder.
Custom packages merge last using attribute set merge (//).

### Secrets data flow

**Clan vars**:

```
Generator specification (nix)
  ↓
clan vars generate
  ↓
Generated secrets (plaintext)
  ↓
Age encryption (machine keys)
  ↓
Encrypted storage (vars/<machine>/<service>/)
  ↓
clan deployment
  ↓
Age decryption (on target)
  ↓
Secret installation (/run/secrets/*)
  ↓
Service access (via paths)
```

**Legacy sops-nix**:

```
Manual secret creation (sops editor)
  ↓
Age encryption (user keys)
  ↓
Encrypted storage (secrets/home-manager/users/<username>/secrets.yaml)
  ↓
home-manager deployment
  ↓
sops-nix decryption (on target)
  ↓
Secret installation (home directory)
  ↓
User access (via sops.secrets paths)
```

## Architecture Decisions

Summary of major architectural decisions with links to detailed ADRs.

### Development environment

| Decision | ADR | Status | Impact |
|----------|-----|--------|--------|
| Claude Code multi-profile system | [ADR-0001](/development/architecture/adrs/0001-claude-code-multi-profile-system/) | Accepted | AI-assisted development workflow |
| Generic just recipes | [ADR-0002](/development/architecture/adrs/0002-use-generic-just-recipes/) | Accepted | Task automation patterns |
| Nix flake-based development | [ADR-0009](/development/architecture/adrs/0009-nix-development-environment/) | Accepted | Reproducible dev environment |

### Nix configuration

| Decision | ADR | Status | Impact |
|----------|-----|--------|--------|
| Deferred module composition overlay patterns | [ADR-0017](/development/architecture/adrs/0017-deferred-module-composition-overlay-patterns/) | Accepted | Five-layer overlay composition |

### Fleet architecture

| Decision | ADR | Status | Impact |
|----------|-----|--------|--------|
| Deferred module composition architecture | [ADR-0018](/development/architecture/adrs/0018-deferred-module-composition-architecture/) | Accepted | Feature-based module organization |
| Clan-core orchestration | [ADR-0019](/development/architecture/adrs/0019-clan-core-orchestration/) | Accepted | Multi-machine deployment |
| Deferred module composition + Clan integration | [ADR-0020](/development/architecture/adrs/0020-deferred-module-composition-clan-integration/) | Accepted | Namespace export → clan import pattern |
| Terranix provisioning | [ADR-0021](/development/architecture/adrs/0021-terranix-infrastructure-provisioning/) | Accepted | Cloud infrastructure in Nix |

### Security

| Decision | ADR | Status | Impact |
|----------|-----|--------|--------|
| SOPS secrets management | [ADR-0011](/development/architecture/adrs/0011-sops-secrets-management/) | Accepted | User-level secrets (legacy) |

### Testing

| Decision | ADR | Status | Impact |
|----------|-----|--------|--------|
| Testing architecture | [ADR-0010](/development/architecture/adrs/0010-testing-architecture/) | Accepted | Validation approach |

### CI/CD

| Decision | ADR | Status | Impact |
|----------|-----|--------|--------|
| GitHub Actions pipeline | [ADR-0012](/development/architecture/adrs/0012-github-actions-pipeline/) | Accepted | Continuous integration |
| Per-job content-addressed caching | [ADR-0016](/development/architecture/adrs/0016-per-job-content-addressed-caching/) | Accepted | CI optimization |

### Monorepo

| Decision | ADR | Status | Impact |
|----------|-----|--------|--------|
| Monorepo structure | [ADR-0004](/development/architecture/adrs/0004-monorepo-structure/) | Accepted | Repository organization |
| Semantic versioning | [ADR-0005](/development/architecture/adrs/0005-semantic-versioning/) | Accepted | Release management |
| Monorepo tag strategy | [ADR-0006](/development/architecture/adrs/0006-monorepo-tag-strategy/) | Accepted | Git tagging conventions |
| Bun workspaces | [ADR-0007](/development/architecture/adrs/0007-bun-workspaces/) | Accepted | TypeScript monorepo |
| TypeScript configuration | [ADR-0008](/development/architecture/adrs/0008-typescript-configuration/) | Accepted | Type safety patterns |

### Deployment

| Decision | ADR | Status | Impact |
|----------|-----|--------|--------|
| Cloudflare Workers | [ADR-0013](/development/architecture/adrs/0013-cloudflare-workers-deployment/) | Accepted | Serverless deployment |

### Philosophy

| Decision | ADR | Status | Impact |
|----------|-----|--------|--------|
| Design principles | [ADR-0014](/development/architecture/adrs/0014-design-principles/) | Accepted | Architectural philosophy |

## Traceability

Links to implementation artifacts demonstrating how architectural decisions manifest in code.

### Module organization implementation

Module auto-discovery: flake.nix imports inputs.import-tree.flakeModule and configures flake.autoImport.

Namespace exports: All modules/ files define flake.modules.* exports.

Machine configurations: modules/machines/darwin/ and modules/machines/nixos/ export to namespaces.

Home aggregates: modules/home/ organized by aspect with auto-merging exports.

### Clan implementation

Machine registry: modules/clan/machines.nix defines flake.clan.machines.* with imports from namespaces.

Inventory instances: modules/clan/inventory/services/ defines service coordination.

Vars configuration: clan vars definitions in machine modules and inventory.

Deployment scripts: justfile contains clan machines install/update wrappers.

### Terranix implementation

Provider modules: modules/terranix/hetzner.nix and modules/terranix/gcp.nix define cloud resources.

Toggle options: machines.\<hostname\>.enabled options control resource creation.

Terraform output: perSystem.packages.terraform generates terraform JSON.

### Overlay implementation

Layer 1 channels: modules/nixpkgs/overlays/channels.nix exports stable/unstable/nixpkgs.

Layer 2 stable fallbacks: modules/nixpkgs/overlays/stable-fallbacks.nix with platform conditionals.

Layer 3 custom packages: pkgs/by-name/ with pkgs-by-name-for-flake-parts integration.

Layer 4 overrides: one file per package under modules/nixpkgs/overlays/ (bitwarden-cli.nix, nixos-facter.nix) with overrideAttrs patterns.

Layer 5 external: modules/nixpkgs/overlays/nuenv.nix registers its external overlay in nixpkgsOverlaysByName.nuenv, ordered by overlayOrder in modules/nixpkgs/compose.nix.

Composition: modules/nixpkgs/compose.nix defines flake.overlays.default.

### Secrets implementation

Clan vars: vars/ directory with encrypted generated secrets.

sops-nix: secrets/home-manager/users/\<username\>/ with encrypted user credentials; secrets/bridge/ with NixOS bridge keys; secrets/shared.yaml with operator credentials.

Age keys: .sops.yaml defines machine and user age keys.

Home-manager secrets: modules/home/ modules reference sops.secrets.

## Architectural Foundation

The architecture rests on patterns validated through phased implementation.

### Pattern validation (November 2024)

Pattern validation in test-clan repository established viability before production adoption.

Validated module organization structure, clan integration, cross-platform modules, secrets distribution, and physical deployment.

Metrics: 83 auto-discovered modules, 23-line minimal flake.nix, 270 packages preserved across migration, all 7 patterns rated HIGH confidence in validation decision.

### Production adoption (November 2024)

Production infrastructure implemented using validated patterns.

All machines deployed with deferred module composition + clan architecture.
Darwin workstations (stibnite, blackphos) and NixOS VPS (cinnabar, electrum) operational.
New machines (rosegold, argentum) created using established patterns.

Result: the whole fleet operational under unified architecture.

### GCP infrastructure expansion (December 2024)

GCP infrastructure integration extended the architecture.

Terranix GCP support deployed CPU (galena) and GPU (scheelite) instances.
Toggle mechanism validated with expensive GPU resources.

Metrics: 172-line GCP terranix module, GPU instance operational, 10 patterns established for GCP integration.

### Continuous validation

CI/CD pipeline validates nix flake check, builds, and tests on every commit.
Per-job content-addressed caching optimizes CI without sacrificing validation.

## Architecture Evolution

### From nixos-unified to deferred module composition + clan

November 2024 architectural evolution addressing scalability and composability.

**Previous limitations**: specialArgs anti-pattern created implicit dependencies.
Host-centric organization led to duplication across machines.
Limited module composition for cross-cutting concerns.

**Current architecture**: Feature-based organization eliminates duplication.
Explicit imports make dependencies visible.
Auto-discovery scales gracefully to 100+ modules.
Cross-platform consistency across darwin and nixos.

**Transition approach**: Patterns validated in test-clan repository.
Production infrastructure adopted patterns November 2024.
Zero downtime for critical services (zerotier, VPN).

### From three-layer to five-layer overlays

December 2024 overlay architecture enhancement for improved composability.

**Previous architecture (ADR-0003)**: The file inputs.nix provided multi-channel access.
The file infra/stable-fallbacks.nix provided platform fixes.
The directory packages/ contained custom derivations.
All nested in overlays/ directory.

**Current architecture (ADR-0017)**: Overlays organized in modules/nixpkgs/overlays/.
pkgs-by-name pattern for custom packages.
List concatenation pattern for external overlays.
Layer 4 overrides for build modifications.
Explicit Layer 5 external overlay composition.

**Preserved patterns**: Multi-channel stable fallback mechanism.
Hydra documentation conventions.
Platform-specific conditionals.

## Future Directions

### Test coverage expansion

Validation currently relies on nix flake check and manual deployment testing.
ADR-0010 testing architecture provides foundation for expanded coverage.

Planned: nix-unit integration for pure function testing, per-module validation in CI, deployment dry-run testing, cross-platform build verification.

### Darwin clan support

Current limitation: some of clan's own services, sshd and p2p-ssh-iroh among them, have a NixOS module only.
On darwin their part is written in this repository, as modules/darwin/ssh-ca-trust.nix is for sshd's certificate authority, or is missing.

Future: Upstream darwin support in these services, native clan deployment for darwin machines, unified service patterns across platforms.

### Documentation generation

Current documentation manually maintained in packages/docs/.
Opportunity for automation from module structure.

Future: Auto-generated module documentation from namespace exports, dependency graph visualization from imports, architectural diagrams from code structure, API reference from option definitions.

### Secrets management evolution

Current architecture uses clan vars for machine secrets and sops-nix for user secrets.

Future: Automated secret rotation, secrets validation in CI, emergency access patterns for disaster recovery.

## References

### Internal documentation

- [Deferred Module Composition concept documentation](/concepts/deferred-module-composition)
- [Clan Integration concept documentation](/concepts/clan-integration)
- [Architecture Decision Records](/development/architecture/adrs/)
- [Handling Broken Packages guide](/guides/handling-broken-packages)

### External references

- [deferred module composition pattern](https://github.com/mightyiam/dendritic) - Organizational pattern
- [import-tree](https://github.com/vic/import-tree) - Auto-discovery mechanism
- [dendrix documentation](https://vic.github.io/dendrix/Dendritic.html) - Pattern documentation
- [flake.parts](https://flake.parts) - Foundation framework
- [clan](https://github.com/clan-lol/clan-core) - Orchestration system
- [Clan documentation](https://clan.lol/) - Official clan docs
- [terranix](https://terranix.org/) - Infrastructure provisioning
- [nixpkgs RFC 140](https://github.com/NixOS/rfcs/pull/140) - pkgs-by-name pattern
- [pkgs-by-name-for-flake-parts](https://github.com/drupol/pkgs-by-name-for-flake-parts) - Integration library

### Reference implementations

- [drupol/infra](https://github.com/drupol/infra)
- [GaetanLepage/nix-config](https://github.com/GaetanLepage/nix-config)
- [mightyiam-dendritic-infra](https://github.com/mightyiam/nix-config)
- [clan-infra](https://git.clan.lol/clan/clan-infra) - production clan usage reference
- [nixpkgs.molybdenum.software](https://github.com/molybdenumsoftware/nixpkgs.molybdenum.software) - "dendritic" flake-parts + clan integration

### Related specifications

- [Context](/development/context/) - Problem domain and objectives
- [Requirements](/development/requirements/) - System requirements
