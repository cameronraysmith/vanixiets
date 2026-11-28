---
title: Deferred module composition
description: Understanding deferred module composition where every Nix file is a module organized by aspect
sidebar:
  order: 5
---

This repository composes its configuration by **deferred module composition**, the flake-parts approach known as the "dendritic" pattern ([mightyiam/dendritic](https://github.com/mightyiam/dendritic)): flake-parts modules defined in a directory tree of Nix files assign `types.deferredModule` values to `flake.modules.<class>.<name>` namespaces.
Those values are later resolved by consumer `lib.evalModules` calls, which compute:

$$\text{config}^* = f(\text{config}^*) \quad \text{where} \quad f = \text{merge}(m_1(-), \ldots, m_n(-))$$

where $f$ is the merged effect of all imported modules, and $\text{config}^*$ is its [least fixed point](https://en.wikipedia.org/wiki/Least_fixed_point).
Module functions are [Scott-continuous](https://en.wikipedia.org/wiki/Scott_continuity) in `config` in the definedness order, so by Kleene's theorem the fixed point is $\bigsqcup_n f^n(\bot)$, computed on demand by lazy evaluation.

Configuration is organized by *aspect*—a cross-cutting concern that spans multiple configuration classes (NixOS, nix-darwin, home-manager) rather than being confined to a single host.
See [Why "aspect"](#why-aspect) below for the full rationale behind this terminology.

## Credits and attribution

This deferred module composition pattern corresponds to a configuration approach where every Nix file is a flake-parts module organized by feature rather than host.

### Dependencies

- **[flake-parts](https://flake.parts)** by Robert Hensing (@roberth) and Hercules CI (@hercules-ci) - The modular flake framework that enables defining and integrating deferred modules to configure multiple systems
- **[import-tree](https://github.com/vic/import-tree)** by Victor Borja (@vic) - Automatic module discovery mechanism from a given directory subtree

### Example projects

- **[drupol/infra](https://github.com/drupol/infra)** by Pol Dellaiera (@drupol) - Uses flake-parts based deferred modules and illustrates the "aspect"-based factorization of dependencies.
- **[GaetanLepage/nix-config](https://github.com/GaetanLepage/nix-config)** by Gaétan Lepage (@GaetanLepage) - Uses flake-parts based deferred modules and illustrates configuration of a host posessing a GPU.

### Reference documentation

- **[dendrix](https://vic.github.io/dendrix/Dendritic.html)** by Victor Borja (@vic) - Community ecosystem, documentation, and dendritic module "distribution"
- **[dendritic](https://github.com/mightyiam/dendritic)** by Shahar "Dawn" Or (@mightyiam) - "Awesome" dendritic flake-parts

## Why "aspect"

The term "aspect" in this context refers to a cross-cutting concern or feature that spans multiple configuration classes (NixOS, nix-darwin, home-manager).
This terminology draws from [Aspect-Oriented Programming (AOP)](https://en.wikipedia.org/wiki/Aspect-oriented_programming), where "aspects" are program functionalities that cut across multiple modules without clean encapsulation in any single component.
We use "aspect" rather than simply "feature" to emphasize this cross-cutting nature: an aspect isn't confined to a single host or platform, it's a concern that applies broadly across your infrastructure.

In deferred module composition, an aspect is a unified capability defined once and applied across relevant platforms.
Rather than defining SSH configuration separately for each host, the "SSH aspect" configures SSH across NixOS (server setup), nix-darwin (builtin ssh client), and home-manager (client config) from a single location.
This aspect-oriented organization eliminates duplication and makes features composable.

**Key characteristics of an aspect:**

- Defined once in a dedicated module (e.g., `modules/home/shell/zsh.nix` for the zsh aspect)
- Spans multiple configuration classes where relevant (may configure NixOS, darwin, and home-manager from the same file)
- Automatically available to all hosts that import it (no per-host duplication)
- Can have platform-specific implementations while maintaining unified intent (e.g., a scrolling-desktop aspect using niri on Linux, different tooling on macOS)

This aspect-based organization is the key difference from traditional host-centric configuration, where all settings for a host live together regardless of their purpose.

## Core principle

Every Nix file in the repository is a flake-parts module (evaluated at the top level with class "flake") that exports deferredModule values (evaluated only when a consumer imports them).
Inside the consumer's evaluation, `config` is a lazy reference to the merged result, so modules read each other's settings without circular dependencies.

Files are organized by **aspect** (feature) rather than by **host**, enabling cross-cutting configuration that spans NixOS, nix-darwin, and home-manager from a single location.
The module system's fixpoint computation resolves these cross-cutting references into a coherent configuration.

### The two-layer architecture

In deferred module composition, every file participates in two distinct evaluation contexts:

**Outer layer (the file itself)**: A flake-parts module evaluated with `class = "flake"`.
The file's top-level function is called immediately during the collection phase of the top-level `evalModules`.

**Inner layer (stored values)**: deferredModule values assigned to `flake.modules.<class>.<name>`.
These values are NOT evaluated by the top-level evalModules—they're collected into an imports list via the deferredModule type's merge function and only evaluated when a consumer (NixOS, nix-darwin, home-manager) imports them into their own `evalModules` call.

Example file `modules/home/terminal/bat.nix`:

```nix
# OUTER: This entire file IS a flake-parts module (evaluated immediately)
{ ... }:
{
  # INNER: This VALUE is a deferredModule (evaluated later by home-manager)
  flake.modules.homeManager.terminal = { ... }: {
    programs.bat.enable = true;
  };
}
```

The outer module function executes during flake evaluation.
The inner value (`{ ... }: { programs.bat.enable = true; }`) is stored without evaluation.
When a home-manager configuration imports `flake.modules.homeManager.terminal`, *then* that inner module is evaluated with home-manager's `config`, `pkgs`, etc.

### Understanding the mechanism

Deferred module composition works because of three compositional layers:

**Layer 0: Module system foundation** (nixpkgs `lib.evalModules`)

Module functions are called immediately during the collection phase, receiving a `config` argument that is a lazy reference to the final fixpoint result.
The "deferral" is in the lazy evaluation of config values, not in suspending function calls.
When you write `{ config, ... }: { ... }`, the `config` argument refers to the final merged configuration after all modules have been evaluated together.
The module system computes this fixpoint via lazy evaluation, resolving cross-module dependencies without infinite recursion as long as there are no strict cycles.

**Layer 1: Flake-parts framework**

Flake-parts wraps `evalModules` for flake outputs, providing:

- The `flake.modules.*` namespace convention for organizing deferred modules by class (darwin, nixos, homeManager)
- The `perSystem` abstraction for per-architecture evaluation
- Integration with flake schema (packages, apps, devShells, etc.)

**Layer 2: Aspect-based organization**

This deferred module composition pattern adds organizational conventions to flake-parts:

- Auto-discovery via import-tree (automatically populate evalModules imports list from directory tree)
- Directory-based namespace merging (multiple files → single aggregate via deferredModule composition)
- Aspect-oriented structure (organize by feature, not by host)

The key insight: this is an organizational pattern for deferred modules, not a fundamentally different abstraction.
The imports are collected into an ordered list, and each option folds its definitions with its type's merge function.
List, `lines` and module merges keep definition order, so their result depends on import order; only commutative merges (for example `mergeEqualOption` types such as `enum`, `boolByOr`, and `attrsOf` of these) depend on the set of definitions alone.
`collectModules` deduplicates imports by `key`: a file import is keyed by its path, so importing the same file twice applies it once, while an anonymous module (an inline attribute set or function) is applied once only if it sets `key`, since otherwise it gets a key from the position it was reached at.
This repository keys a module it exports under several names with `flake.lib.exportAs` (`modules/lib/export-as.nix`), and writes each order that matters in one place (`modules/README.md`, "Where order is written").

For detailed explanation of module system primitives, see [Module System Primitives](/concepts/module-system-primitives/).
For how flake-parts uses these primitives, see [Flake-parts as Module System Abstraction](/concepts/flake-parts-module-system/).

### Traditional vs aspect-based organization

**Traditional (host-based)**:

```
configurations/
├── stibnite.nix      # Everything for stibnite
├── blackphos.nix     # Everything for blackphos
└── cinnabar.nix      # Everything for cinnabar
```

Problems: Duplication across hosts, hard to share features, changes require editing multiple files.

**Aspect-based**:

```
modules/
├── darwin/
│   └── darwin-workstation.nix   # what every Mac takes
├── home/
│   ├── ai/                      # AI tooling aggregate
│   ├── development/             # dev tools aggregate
│   └── shell/                   # shell aggregate
├── nixos/
│   └── greptimedb-server.nix    # a feature some NixOS hosts import
└── machines/
    ├── darwin/argentum/default.nix  # argentum's import list
    └── nixos/cinnabar/default.nix   # cinnabar's import list
```

Benefits: Features defined once, available to every host or home that imports them.
Machine-specific configs contain only truly unique settings.

## Module structure and composition

The module system's deferredModule type enables namespace merging: multiple files can export to the same namespace, and the module system automatically composes them via its merge semantics.

### Deferred module pattern with namespace merging

Every file exports to a namespace under `flake.modules.*`, and files within the same directory automatically merge into a shared namespace:

```nix
# modules/home/tools/bottom.nix
{ ... }:
{
  flake.modules.homeManager.tools = { ... }: {
    programs.bottom = {
      enable = true;
      settings = {
        flags.enable_gpu_memory = true;
        # ... configuration
      };
    };
  };
}

# modules/home/tools/k9s.nix
{ ... }:
{
  flake.modules.homeManager.tools = { ... }: {
    programs.k9s.enable = true;
  };
}
```

The key insight:

- Both files live in `modules/home/tools/`
- Both export to the same namespace: `flake.modules.homeManager.tools`
- The module system's deferredModule type merges them into a single aggregate (deferredModule forms a monoid under concatenation)
- import-tree auto-discovers files and adds them to evalModules imports list
- No manual aggregate definition needed - directory structure + module system merging creates the namespace
- Each file contributes different programs to the same aggregate module

### Directory-based aggregation

Related features group by directory without an explicit aggregate definition.
import-tree discovers every file under `modules/`, so a directory such as `modules/home/tools/` needs no import list of its own: each of its files assigns into `flake.modules.homeManager.tools`.
A person's home names the aggregates it takes in one list, `flake.users.<account>.aggregates`:

```nix
# modules/home/users/crs58/meta.nix (abridged)
{ config, ... }:
{
  flake.users.crs58 = {
    aggregates = with config.flake.modules.homeManager; [
      base-sops
      ai
      core
      development
      shell
      terminal
      tools
    ];
  };
}
```

How it works:

- `flake.users.<account>.modules` (`modules/home/users/lib.nix`) is the account's aggregates followed by its own content and identity; every home of the account, on a host or standalone, imports that list
- Each file in `ai/` defines its own part, `flake.modules.homeManager.ai-<harness>`; `modules/home/ai/default.nix` lists the parts in `flake.lib.homeAiParts` and is the one definition of `flake.modules.homeManager.ai`, importing them in list order
- `checks.x86_64-linux.structure-aspect-parts` fails on an `ai-` part in no list and on a file assigning into `ai` directly; the NixOS and darwin `base` aspects are lists of the same kind (`modules/nixos/base.nix`, `modules/darwin/base.nix`), while the other home aggregates (`tools`, `development`, ...) still merge every file assigning into them
- A host or home can import an entire aggregate or one of its parts

A host is an import list of named modules, defined as `flake.modules.<class>."machines/<class>/<name>"` in `modules/machines/<class>/<name>/default.nix`:

```nix
# modules/machines/darwin/argentum/default.nix (abridged)
{ config, ... }:
{
  flake.modules.darwin."machines/darwin/argentum" = {
    imports = [ config.flake.modules.darwin.darwin-workstation ];

    networking.hostName = "argentum";
  };
}
```

A host file names no home modules.
Every darwin host takes `home-manager-integration` (`modules/system/home-manager-integration.nix`) through `darwin-workstation`, and every NixOS host imports it directly, as `modules/machines/nixos/magnetite/default.nix` does.
It builds one home per host-user attachment in `modules/lib/host-users.nix`, importing the account's `flake.users.<account>.modules`, then the attachment's `extraImports`, then its `overrides`:

```nix
# modules/lib/host-users.nix (abridged)
argentum.users = {
  christophersmith = {
    primary = true;
    uid = 501;
  };
  cameron = {
    admin = true;
    uid = 502;
  };
};
```

The clan side is computed from the host registry, `flake.fleet.hosts` (`modules/lib/hosts.nix`): `modules/clan/machines.nix` makes each host with a `system` a clan machine importing its `machines/<class>/<name>` module, and `modules/clan/inventory/machines.nix` gives each one its inventory entry with the record's tags, description and class.

## Auto-discovery via import-tree

The [import-tree](https://github.com/vic/import-tree) mechanism automatically discovers modules and adds them to the module system's imports list.
This leverages the module system's recursive import expansion: evalModules processes the `imports` option to discover all modules transitively.

### How it works

```nix
# flake.nix (outputs)
outputs =
  inputs@{ flake-parts, ... }:
  flake-parts.lib.mkFlake { inherit inputs; } (inputs.import-tree ./modules);
```

This scans `modules/` recursively and imports every `.nix` file as a flake-parts module, skipping any path containing `/_`, such as `modules/_disabled/`.

**Module system integration**:

What import-tree does:

1. Recursively scans `./modules` for all `.nix` files outside paths containing `/_`
2. Adds them to a top-level `imports` list passed to evalModules

What the module system does:

1. Processes the imports list via `collectModules` (recursive expansion, disabledModules filtering)
2. Merges modules via `mergeModules` (option declarations + definitions)
3. Computes fixpoint where `config` refers to final merged result
4. Returns configuration with all modules composed

The composition is lazy: module functions execute immediately during collection, but the config values they reference are evaluated on demand, enabling circular-looking references (module A references config set by module B, which references config set by module A) to resolve via fixpoint as long as there are no strict cycles.

### Benefits over manual registration

- **No flake.nix updates**: Add a file, it's automatically included
- **Predictable structure**: File path determines module location
- **Scales gracefully**: Works with 10 modules or 500 modules
- **Self-documenting**: Directory tree is the module registry

## Directory structure

```
modules/
├── clan/              # Clan integration (machines, inventory, services)
│   ├── core.nix       # Clan flakeModule import
│   ├── machines.nix   # Clan machines, computed from the host registry
│   ├── inventory/     # Inventory machines and service instances
│   └── services/      # Clan services and their roles
├── darwin/            # nix-darwin aspects (base.nix, darwin-workstation.nix, homebrew.nix, ...)
├── home/              # home-manager aspects
│   ├── ai/            # AI tools (claude-code, MCP servers)
│   ├── core/          # Core settings (XDG, SSH, fonts)
│   ├── development/   # Dev environment (git, editors, languages)
│   ├── shell/         # Shell configuration (zsh, fish, nushell)
│   └── users/         # One directory per account: meta record and home content
├── lib/               # Host registry, host-user and worker relations, helper functions
├── machines/          # Per-host import lists
│   ├── darwin/        # Darwin hosts (argentum, blackphos, rosegold, stibnite)
│   └── nixos/         # NixOS hosts (cinnabar, electrum, galena, magnetite, pyrite, scheelite)
├── nixos/             # NixOS aspects (base.nix, hetzner-cloud.nix, greptimedb-server.nix, ...)
├── system/            # Aspects defined for more than one class
└── terranix/          # Cloud infrastructure (Hetzner, GCP)
```

`modules/README.md` maps the whole tree.

## Comparison with other patterns

### vs nixos-unified

nixos-unified used directory-based "autowiring" where file paths mapped to flake outputs:

- `configurations/darwin/stibnite.nix` → `darwinConfigurations.stibnite`
- Host-centric organization
- Required specific directory names

This deferred module composition pattern uses aspect-based organization:

- Any file can export deferred modules to any namespace (flake-parts convention)
- Feature-centric organization enabled by module system's compositional semantics
- Directory names are semantic, not required (import-tree discovers based on file existence)
- Composition works via deferredModule monoid structure, not directory autowiring

### vs pure flake-parts

Pure flake-parts requires manual imports in `flake.nix` to populate the module system's imports list.
This deferred module composition pattern adds import-tree for automatic discovery of modules, making it practical for large configurations.

Both use the same underlying module system primitives (deferredModule type, evalModules fixpoint).
This pattern adds organizational conventions (directory-based namespace merging, auto-discovery) on top of flake-parts' module system integration.

### vs monolithic configurations

Monolithic approaches put all configuration in a few large files.
This deferred module composition pattern enables fine-grained modules that can be composed, reused, and tested independently.

## Integration with clan

Clan coordinates multi-machine deployments while deferred module composition organizes the modules being deployed.
The integration works because both use the same module system foundation: clan calls nixosSystem or darwinSystem (which call evalModules), importing deferred modules from `flake.modules.*` namespaces.

This pattern exports deferred modules → clan imports them → evalModules resolves fixpoint with clan's arguments (system, config, pkgs, etc.).

See [Clan Integration](/concepts/clan-integration/) for how clan orchestrates deployments of configurations organized with this pattern.

## Practical examples

### Adding a new tool to the tools aggregate

Create `modules/home/tools/newtool.nix`:

```nix
{ ... }:
{
  flake.modules.homeManager.tools = { pkgs, ... }: {
    home.packages = [ pkgs.newtool ];
    programs.newtool = {
      enable = true;
      settings = { ... };
    };
  };
}
```

That's it!
The file is automatically discovered by import-tree, merged into the `tools` aggregate with other files in `modules/home/tools/`, and available to every home whose account lists `tools` in its `aggregates`.
No manual aggregate registration needed.

### Adding a new darwin host

A host is a registry record, an import list and its account attachments; its clan machine and inventory entry are generated.
The [host onboarding guide](/guides/host-onboarding/) lists every step, including the generated ones.

**Step 1:** Add the host's record, `flake.fleet.hosts.newhost`, to `modules/lib/hosts.nix`, following the `argentum` record: `system`, `endpoints`, `deployUser`, `services`, `zerotier`, `memory`, `nixClassic`, `stateVersion`, `tags` and `description`.

**Step 2:** Create `modules/machines/darwin/newhost/default.nix` with the host's import list:

```nix
{ config, ... }:
{
  flake.modules.darwin."machines/darwin/newhost" = {
    imports = [ config.flake.modules.darwin.darwin-workstation ];

    networking.hostName = "newhost";
  };
}
```

The host module sets no `nixpkgs.hostPlatform`; `modules/clan/machines.nix` takes it from the record's `system`.

**Step 3:** Attach each person's account in `modules/lib/host-users.nix`; the account must be a `flake.users` key, defined under `modules/home/users/<account>/`:

```nix
newhost.users.myuser = {
  primary = true;
  admin = true;
  uid = 501;
};
```

The host is now:

- Available as `clan.machines.newhost` for clan orchestration, with its inventory entry from the record
- Given one home per attachment, built from each account's aggregates
- Ready for deployment with `clan machines update newhost`

## External resources

Note: External repositories use "dendritic" in their names and documentation.
This infrastructure uses "deferred module composition" as the preferred terminology for the pattern, emphasizing the underlying module system semantics rather than the metaphorical name.

- [Dendritic pattern documentation](https://vic.github.io/dendrix/Dendritic.html) - Comprehensive explanation by Victor Borja
- [mightyiam/dendritic](https://github.com/mightyiam/dendritic) - Original pattern definition
- [flake.parts](https://flake.parts) - Foundation framework documentation
- [vic/import-tree](https://github.com/vic/import-tree) - Auto-discovery mechanism

## Module system foundations

Understanding the algebraic primitives that enable this deferred module composition pattern:

- [Module System Primitives](/concepts/module-system-primitives/) - Detailed deferredModule and evalModules explanation with three-tier (intuitive/computational/formal) treatment
- [Flake-parts as Module System Abstraction](/concepts/flake-parts-module-system/) - What flake-parts adds to the module system (perSystem, namespace conventions, class-based organization)
- [Terminology Glossary](/development/context/glossary/) - Quick reference for module system vs flake-parts vs dendritic terminology

## See also

- [Clan Integration](/concepts/clan-integration) - Multi-machine coordination with clan
- [Repository Structure](/reference/repository-structure) - Complete directory layout
- [Adding Custom Packages](/guides/adding-custom-packages/) - Practical guide to package customization
- [Handling Broken Packages](/guides/handling-broken-packages/) - Fixing broken packages from nixpkgs
- [ADR-0018: Deferred Module Composition Architecture](/development/architecture/adrs/0018-deferred-module-composition-architecture/) - Architectural decision record
- [ADR-0020: Deferred module composition + Clan Integration](/development/architecture/adrs/0020-deferred-module-composition-clan-integration/) - Integration patterns ADR
