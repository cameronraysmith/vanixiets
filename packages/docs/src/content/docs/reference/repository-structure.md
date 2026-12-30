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
│   ├── darwin/          # nix-darwin modules (per-aspect)
│   │   ├── core/        # Core darwin settings
│   │   ├── apps/        # Application configurations
│   │   └── homebrew/    # Homebrew cask management
│   ├── home/            # home-manager modules (per-aspect)
│   │   ├── ai/          # AI tooling (claude-code, MCP servers)
│   │   ├── core/        # Core settings (XDG, SSH, fonts)
│   │   ├── development/ # Dev tools (git, editors, languages)
│   │   ├── shell/       # Shell configuration
│   │   ├── tools/       # Miscellaneous tools
│   │   ├── packages/    # Package bundles
│   │   ├── users/       # User-specific modules
│   │   └── _aggregates.nix  # Module composition
│   ├── machines/        # Machine-specific configurations
│   │   ├── darwin/      # Darwin hosts
│   │   │   ├── stibnite.nix
│   │   │   ├── blackphos.nix
│   │   │   ├── rosegold.nix
│   │   │   └── argentum.nix
│   │   └── nixos/       # NixOS hosts
│   │       ├── cinnabar.nix
│   │       ├── electrum.nix
│   │       ├── galena.nix
│   │       └── scheelite.nix
│   ├── nixos/           # NixOS modules (per-aspect)
│   │   ├── core/        # Core NixOS settings
│   │   └── services/    # System services
│   ├── nixpkgs/         # Nixpkgs configuration
│   │   ├── configuration.nix
│   │   ├── compose.nix   # overlayOrder; overlay composition into flake.overlays.default
│   │   ├── overlays-option.nix  # nixpkgsOverlaysByName and the read-only nixpkgsOverlays
│   │   ├── per-system.nix   # Per-system nixpkgs configuration
│   │   └── overlays/    # Overlay modules (auto-discovered, each named in overlayOrder)
│   │       ├── channels.nix  # Multi-channel nixpkgs access
│   │       ├── stable-fallbacks.nix  # Platform-specific stable fallbacks
│   │       ├── overrides.nix  # Per-package build modifications
│   │       ├── nvim-treesitter.nix  # nvim-treesitter-main external overlay
│   │       ├── fish-stable-darwin.nix  # Darwin-specific stable fallback
│   │       └── nuenv.nix  # Nushell utilities external overlay
│   ├── system/          # Cross-platform system modules
│   └── terranix/        # Infrastructure as code
│       ├── base.nix     # Common infrastructure
│       ├── hetzner.nix  # Hetzner VPS definitions
│       └── gcp.nix      # GCP VM definitions
├── pkgs/                # Custom package derivations
│   └── by-name/         # pkgs-by-name pattern
│       ├── atuin-format/
│       ├── beads-viewer/
│       ├── markdown-tree-parser/
│       └── starship-jj/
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
| `modules/machines/darwin/stibnite.nix` | stibnite | crs58 | Primary workstation |
| `modules/machines/darwin/blackphos.nix` | blackphos | raquel, crs58 | Reserved name, no machine: template for the next MacBook |
| `modules/machines/darwin/rosegold.nix` | rosegold | janettesmith, cameron | Family workstation |
| `modules/machines/darwin/argentum.nix` | argentum | christophersmith, raquel, cameron | Family workstation |

**Deployment**: `clan machines update <hostname>`

### NixOS hosts

| File | Machine | Type | Description |
|------|---------|------|-------------|
| `modules/machines/nixos/cinnabar.nix` | cinnabar | Hetzner VPS | Server, name server of the private network |
| `modules/machines/nixos/electrum.nix` | electrum | Hetzner VPS | Server |
| `modules/machines/nixos/galena.nix` | galena | GCP VM | CPU compute (togglable) |
| `modules/machines/nixos/scheelite.nix` | scheelite | GCP VM | GPU compute (togglable) |

**Deployment**: `clan machines update <hostname>`

## Module organization

### Deferred module composition modules (auto-discovered)

Every file in `modules/` is a flake-parts module, auto-discovered via import-tree.
File path determines module organization, not flake output names.

```nix
# modules/home/tools/bottom.nix
{ ... }:
{
  flake.modules.homeManager.tools-bottom = { ... }: {
    programs.bottom.enable = true;
  };
}
```

### Module aggregates

Related modules composed into aggregates for easier imports:

```nix
# modules/home/_aggregates.nix
flake.modules.homeManager = {
  aggregate-ai = { imports = with config.flake.modules.homeManager; [ ai-claude-code ai-mcp-servers ]; };
  aggregate-development = { imports = with config.flake.modules.homeManager; [ development-git development-editors ]; };
  aggregate-shell = { imports = with config.flake.modules.homeManager; [ shell-zsh shell-starship ]; };
};
```

Machine configs import aggregates:

```nix
# modules/machines/darwin/stibnite.nix
home-manager.users.crs58.imports = with config.flake.modules.homeManager; [
  aggregate-core
  aggregate-ai
  aggregate-development
  aggregate-shell
];
```

## Clan integration

### Machine registry

```nix
# modules/clan/machines.nix
flake.clan.machines = {
  stibnite = {
    nixpkgs.hostPlatform = "aarch64-darwin";
    imports = [ config.flake.modules.darwin."machines/darwin/stibnite" ];
  };
  cinnabar = {
    nixpkgs.hostPlatform = "x86_64-linux";
    imports = [ config.flake.modules.nixos."machines/nixos/cinnabar" ];
  };
};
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
| beads-viewer | `pkgs/by-name/beads-viewer/` | TUI for Beads issue tracker |
| markdown-tree-parser | `pkgs/by-name/markdown-tree-parser/` | Markdown tree parser |
| starship-jj | `pkgs/by-name/starship-jj/` | Starship jj plugin |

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
├── hosts/
│   └── cinnabar.sops.yaml
├── users/
│   ├── crs58.sops.yaml
│   ├── raquel.sops.yaml
│   └── cameron.sops.yaml
└── .sops.yaml           # Encryption rules
```

Manually created, encrypted with user age keys.

## Infrastructure as code

### Terranix modules

```nix
# modules/terranix/hetzner.nix
resource.hcloud_server.cinnabar = {
  name = "cinnabar";
  server_type = "cx22";
  image = "ubuntu-24.04";
};

# modules/terranix/gcp.nix
resource.google_compute_instance.galena = {
  name = "galena";
  machine_type = "e2-standard-8";
  zone = "us-west1-b";
};
```

**Deployment**: `just terraform plan`, then `just terraform apply`

## Key flake outputs

### Configurations

| Output | Command |
|--------|---------|
| `darwinConfigurations.stibnite` | `clan machines update stibnite` |
| `darwinConfigurations.blackphos` | none: a reserved name with no machine, kept as the template for the next MacBook |
| `nixosConfigurations.cinnabar` | `clan machines update cinnabar` |
| `homeConfigurations."crs58@aarch64-darwin"` | `nh home switch` |

### Packages

| Output | Description |
|--------|-------------|
| `packages.${system}.claude-code-bin` | Claude Code (from llm-agents) |
| `packages.${system}.activate` | Configuration activation script |
| `packages.${system}.atuin-format` | Atuin history formatter |
| `packages.${system}.starship-jj` | Starship jj plugin |

### Development

| Output | Command |
|--------|---------|
| `devShells.${system}.default` | `nix develop` |
| `checks.${system}.pre-commit` | `nix flake check` |

## Directory naming conventions

### Underscore prefix

Files/directories starting with `_` have special meaning:

- `_aggregates.nix` - Module composition definitions
- `_overlays/` - Overlay definitions (not auto-exported as separate outputs)

### Module paths

Module paths follow pattern: `modules/{platform}/{aspect}/{feature}.nix`

Examples:
- `modules/home/ai/claude-code.nix` - AI tooling for home-manager
- `modules/darwin/core/defaults.nix` - Core darwin settings
- `modules/nixos/fleet-alert/rules.nix` - Alert rules for NixOS

## See also

- [Deferred Module Composition](/concepts/deferred-module-composition) - Module organization pattern
- [Clan Integration](/concepts/clan-integration) - Multi-machine coordination
- [Architecture overview](/concepts/architecture-overview) - Overall architecture
