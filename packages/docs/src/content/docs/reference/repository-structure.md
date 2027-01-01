---
title: Repository Structure
description: Directory layout for deferred module composition + clan architecture
sidebar:
  order: 2
---

Complete reference for the repository structure using deferred module composition organization with clan integration.

## Directory tree

```
vanixiets/
├── modules/             # Deferred module composition modules (auto-discovered)
│   ├── clan/            # Clan integration
│   │   ├── core.nix     # Clan flakeModule import
│   │   ├── machines.nix # Machine registry
│   │   ├── meta.nix     # Clan metadata
│   │   └── inventory/   # Service instances and roles
│   ├── darwin/          # nix-darwin modules, one file each (base.nix, homebrew.nix …)
│   ├── home/            # home-manager modules; most folders are one aggregate
│   │   ├── ai/          # AI tooling (claude-code, MCP servers)
│   │   ├── core/        # Core settings (XDG, SSH, fonts)
│   │   ├── development/ # Dev tools (git, editors, zsh)
│   │   ├── shell/       # Shells and their tools (fish, tmux, atuin)
│   │   ├── terminal/    # Terminal programs
│   │   ├── tools/       # Miscellaneous tools
│   │   └── users/       # Each person's content, and lib.nix with the default aggregates
│   ├── machines/        # Machine-specific configurations
│   │   ├── darwin/      # Darwin hosts
│   │   │   ├── stibnite/
│   │   │   ├── blackphos/
│   │   │   ├── rosegold/
│   │   │   └── argentum/
│   │   └── nixos/       # NixOS hosts
│   │       ├── cinnabar/
│   │       ├── electrum/
│   │       ├── galena/
│   │       ├── magnetite/
│   │       ├── pyrite/
│   │       └── scheelite/
│   ├── nixos/           # NixOS modules, one per service or feature
│   ├── nixpkgs/         # Nixpkgs configuration
│   │   ├── base-defaults.nix
│   │   ├── compose.nix   # overlayOrder; overlay composition into flake.overlays.default
│   │   ├── overlays-option.nix  # nixpkgsOverlaysByName and the read-only nixpkgsOverlays
│   │   ├── per-system.nix   # Per-system nixpkgs configuration
│   │   └── overlays/    # Overlay modules (auto-discovered, each named in overlayOrder)
│   │       ├── channels.nix  # Multi-channel nixpkgs access
│   │       ├── stable-fallbacks.nix  # Platform-specific stable fallbacks
│   │       └── nuenv.nix  # Nushell utilities external overlay
│   ├── system/          # Cross-platform system modules
│   └── terranix/        # Infrastructure as code
│       ├── base.nix     # Common infrastructure
│       ├── hetzner.nix  # Hetzner VPS definitions
│       └── gcp.nix      # GCP VM definitions
├── pkgs/                # Custom package derivations
│   └── by-name/         # pkgs-by-name pattern
│       ├── atuin-format/
│       └── markdown-tree-parser/
├── vars/                # Clan vars (generated secrets)
│   ├── per-machine/     # Vars of one machine
│   └── shared/          # Vars that several machines read
├── sops/                # clan's keys: users, groups, machines, and the secrets that clan stores
├── secrets/             # sops-nix secrets (manual)
│   ├── bridge/          # Keys that a NixOS host hands to a home
│   ├── clusters/        # Secrets of the local test cluster
│   ├── home-manager/    # Secrets of each person's home
│   ├── hosts/           # Host-specific secrets
│   └── services/        # Secrets of single services
├── terraform/           # Encrypted OpenTofu state
├── openspec/            # Change proposals and specifications
├── packages/            # Standalone packages
│   └── docs/            # Starlight documentation site
├── scripts/             # Maintenance and utility scripts
├── docs/                # Links to the folders of this site, and working notes
└── .github/             # GitHub settings and composite actions
```

Shared Nix helpers live in `modules/lib/`, never in a folder beside `modules/`.

## Machine fleet

### Darwin hosts (nix-darwin)

| File | Machine | User | Description |
|------|---------|------|-------------|
| `modules/machines/darwin/stibnite/default.nix` | stibnite | crs58 | Primary workstation |
| `modules/machines/darwin/blackphos/default.nix` | blackphos | raquel, crs58 | Reserved name, no machine: template for the next MacBook |
| `modules/machines/darwin/rosegold/default.nix` | rosegold | janettesmith, cameron | Family workstation |
| `modules/machines/darwin/argentum/default.nix` | argentum | christophersmith, raquel, cameron | Family workstation |

**Deployment**: `just activate` on the Mac; stibnite, rosegold and argentum also take each signed [release](/development/operations/releasing/)

### NixOS hosts

| File | Machine | Type | Description |
|------|---------|------|-------------|
| `modules/machines/nixos/cinnabar/default.nix` | cinnabar | Hetzner VPS | Server, name server of the private network |
| `modules/machines/nixos/magnetite/default.nix` | magnetite | Hetzner VPS | Build server, the other name server of the private network |
| `modules/machines/nixos/pyrite/default.nix` | pyrite | Laptop | Workstation |
| `modules/machines/nixos/electrum/default.nix` | electrum | Hetzner VPS | Test server (switched off) |
| `modules/machines/nixos/galena/default.nix` | galena | GCP VM | CPU compute (switched off) |
| `modules/machines/nixos/scheelite/default.nix` | scheelite | GCP VM | GPU compute (switched off) |

**Deployment**: cinnabar, magnetite and pyrite take each signed [release](/development/operations/releasing/)

## Module organization

### Deferred module composition modules (auto-discovered)

Every file in `modules/` is a flake-parts module, auto-discovered via import-tree.
File path determines module organization, not flake output names.

```nix
# modules/home/tools/bottom.nix
{ ... }:
{
  flake.modules.homeManager.tools = { ... }: {
    programs.bottom.enable = true;
  };
}
```

### Module aggregates

Most files of a folder such as `modules/home/tools/` define the same module, `flake.modules.homeManager.tools`, so together they are one aggregate.
`ai` is instead a list of parts, in `modules/home/ai/default.nix`.

Each person names the aggregates of their home in `meta.nix`; most take the list `defaultAggregates` from `modules/home/users/lib.nix`:

```nix
# modules/home/users/raquel/meta.nix (shortened)
flake.users.raquel.aggregates = config.flake.lib.defaultAggregates;
```

`modules/lib/host-users.nix` says which accounts a host has, and each account gets its person's home.

## Clan integration

### Machine registry

```nix
# modules/clan/machines.nix (shortened): every host of flake.fleet.hosts that has a system
flake.clan.machines = lib.mapAttrs (name: h: {
  imports = [ config.flake.modules.${h.class}."machines/${h.class}/${name}" ];
  nixpkgs.hostPlatform = h.system;
}) (lib.filterAttrs (_: h: h.system != null) config.flake.fleet.hosts);
```

### Inventory services

```nix
# modules/clan/inventory/services/nix-builders.nix (shortened)
flake.clan.inventory.instances.nix-builders = {
  roles.builder.machines = {
    magnetite.settings.systems = [ "x86_64-linux" ];
    stibnite.settings.systems = [ "aarch64-darwin" ];
  };
  roles.dispatcher.machines = {
    magnetite.settings = { };
    stibnite.settings = { };
  };
};
```

## Overlay architecture

### Overlay composition

Each file under `modules/nixpkgs/overlays/` registers its overlays under a name, `nixpkgsOverlaysByName.<name>`, and `overlayOrder` in `modules/nixpkgs/compose.nix` lists the names in the order they apply.
`compose.nix` turns that list into the read-only `nixpkgsOverlays`, composes it with `lib.composeManyExtensions`, and merges the custom packages over the result (`// customPackages`).
Each overlay sees the package set as the overlays listed before it leave it; the order is that list's and no file's import order.

An overlay module, internal or from a flake input:
```nix
{ inputs, ... }:
{
  nixpkgsOverlaysByName.flakeInput = [
    inputs.flakeInput.overlays.exported
  ];
}
```

Its name is then added to `overlayOrder`.
Evaluation fails with `nixpkgsOverlaysByName: flakeInput missing from overlayOrder in modules/nixpkgs/compose.nix` when it is not, and with `overlayOrder in modules/nixpkgs/compose.nix names <name>, which no file under modules/nixpkgs/overlays/ defines` when the list names an overlay no file registers.

With this pattern, both internal overlays (pure functions) and external overlays (from flake inputs) can be composed together without hardcoding input selection at the point of composition.

### Custom packages

Packages defined using pkgs-by-name pattern:

| Package | Location | Description |
|---------|----------|-------------|
| atuin-format | `pkgs/by-name/atuin-format/` | Atuin history formatter |
| markdown-tree-parser | `pkgs/by-name/markdown-tree-parser/` | Markdown tree parser |

Note: ccstatusline was previously a custom package but is now sourced from the llm-agents flake input.

## Secrets structure

### Clan vars (system secrets)

```
vars/
├── per-machine/
│   ├── cinnabar/
│   │   ├── tincr-vanixiets/  # Key of the private network
│   │   └── openssh/          # SSH host keys
│   └── electrum/
│       └── ...
```

Generated via `clan vars generate`, encrypted with machine age keys.

### sops-nix (legacy user secrets)

```
secrets/
├── bridge/               # Keys that a NixOS host hands to a home
├── clusters/local/       # Secrets of the local test cluster
├── home-manager/users/
│   ├── crs58/secrets.yaml
│   └── raquel/secrets.yaml
└── shared.yaml           # Operator credentials
```

Written by hand, and encrypted by the rules in `.sops.yaml` at the top of the repository.

## Infrastructure as code

### Terranix modules

```nix
# modules/terranix/hetzner.nix (shortened); gcp.nix has the same form
resource.hcloud_server = lib.mapAttrs (name: cfg: {
  inherit name;
  server_type = cfg.serverType;
  location = cfg.location;
  image = cfg.image;
}) enabledMachines;
```

The servers, with type, place and whether they are switched on, are in `modules/lib/cloud-machines.nix`.

**Deployment**: `just terraform plan`, then `just terraform apply`

## Key flake outputs

### Configurations

| Output | Command |
|--------|---------|
| `darwinConfigurations.stibnite` | `just activate` on stibnite |
| `darwinConfigurations.blackphos` | none: a reserved name with no machine, kept as the template for the next MacBook |
| `nixosConfigurations.cinnabar` | a signed [release](/development/operations/releasing/) |
| `homeConfigurations."crs58@aarch64-darwin"` | `nh home switch` |

### Packages

| Output | Description |
|--------|-------------|
| `packages.${system}.claude-code` | Claude Code |
| `packages.${system}.atuin-format` | Atuin history formatter |

### Development

| Output | Command |
|--------|---------|
| `devShells.${system}.default` | `nix develop` |

## Directory naming conventions

### Underscore prefix

No `.nix` file has a name, or lies in a folder, that begins with `_`: import-tree would pass over it without a word, and `checks.x86_64-linux.structure-skipped-paths` fails.

### Module paths

Module paths follow pattern: `modules/{platform}/{aspect}/{feature}.nix`

Examples:
- `modules/home/ai/claude-code/default.nix` - AI tooling for home-manager
- `modules/darwin/system-defaults.nix` - macOS settings
- `modules/nixos/fleet-alert/rules.nix` - Alert rules for NixOS

## See also

- [Deferred Module Composition](/concepts/deferred-module-composition) - Module organization pattern
- [Clan Integration](/concepts/clan-integration) - Multi-machine coordination
- [Architecture overview](/concepts/architecture-overview) - Overall architecture
