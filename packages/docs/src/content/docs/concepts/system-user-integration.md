---
title: System-user integration
description: Understanding admin users with integrated home-manager vs non-admin standalone users
sidebar:
  order: 7
---

This infrastructure supports multiple user patterns optimized for different access levels and use cases.

## Pattern overview

### Admin users with integrated home-manager

**Characteristics:**
- One or more admin users per host
- Full system and home-manager configuration
- Requires sudo for system activation
- Configurations live in `modules/machines/darwin/` or `modules/machines/nixos/`

**When to use:**
- Primary users of the machine
- Need system-level configuration changes
- Managing nix-darwin or NixOS system settings

**Deployment:**
```bash
clan machines update <hostname>  # e.g., clan machines update stibnite
```

### Standalone home-manager users

**Characteristics:**
- Additional users on shared machines
- Home environment only, no system access
- No sudo required for home-manager activation
- User modules live in `modules/home/users/`

**When to use:**
- Secondary users on a shared machine
- Users needing consistent environment across machines
- Development/staging users

**Deployment:**
```bash
nh home switch  # For standalone home-manager activation
```

## Directory organization

```
modules/
├── home/
│   └── users/               # User-specific home-manager modules
│       ├── crs58/           # Primary admin user module
│       │   └── default.nix
│       ├── raquel/          # Additional users...
│       │   └── default.nix
│       ├── janettesmith/
│       │   └── default.nix
│       └── christophersmith/
│           └── default.nix
└── machines/
    ├── darwin/              # Darwin host configurations
    │   ├── stibnite/        # Single-user (crs58)
    │   │   └── default.nix
    │   ├── blackphos/       # Reserved name, no machine: template for the next MacBook (raquel primary, crs58 admin)
    │   │   └── default.nix
    │   ├── rosegold/        # Multi-user (janettesmith primary, cameron admin)
    │   │   └── default.nix
    │   └── argentum/        # Multi-user (christophersmith primary, raquel, cameron admin)
    │       └── default.nix
    └── nixos/               # NixOS host configurations
        ├── cinnabar/        # Server (cameron)
        │   ├── default.nix
        │   └── disko.nix    # Disk layout
        ├── electrum/
        │   └── default.nix
        ├── galena/
        │   └── default.nix
        └── scheelite/
            └── default.nix
```

## Configuration patterns

### Single-user darwin host

**Example**: stibnite (crs58's primary workstation)

```nix
# modules/machines/darwin/stibnite/default.nix
{
  config,
  inputs,
  ...
}:
let
  flakeModules = config.flake.modules.darwin;
  flakeModulesHome = config.flake.modules.homeManager;
in
{
  flake.modules.darwin."machines/darwin/stibnite" =
    { config, pkgs, lib, ... }:
    {
      imports = [
        inputs.home-manager.darwinModules.home-manager
      ]
      ++ (with flakeModules; [
        base
        ssh-known-hosts
      ]);

      networking.hostName = "stibnite";
      nixpkgs.hostPlatform = "aarch64-darwin";

      # Single-user configuration
      users.users.crs58 = {
        uid = 501;
        home = "/Users/crs58";
        shell = pkgs.zsh;
      };

      # Home-Manager configuration
      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        users.crs58.imports = [
          flakeModulesHome."users/crs58"
          flakeModulesHome.ai
          flakeModulesHome.core
          flakeModulesHome.development
          flakeModulesHome.shell
        ];
      };
    };
}
```

**Key points:**
- Uses deferred module composition pattern with `flake.modules.darwin."machines/darwin/hostname"`
- Imports darwin modules and home-manager modules via `config.flake.modules.*`
- Single user defined in machine config with home-manager integration
- System activation deploys both system and home config

### Multi-user darwin host

**Example**: blackphos (a reserved name with no machine, kept as the template for the next MacBook: raquel primary, crs58 as admin)

```nix
# modules/machines/darwin/blackphos/default.nix
{
  config,
  inputs,
  ...
}:
let
  flakeModules = config.flake.modules.darwin;
  flakeModulesHome = config.flake.modules.homeManager;
in
{
  flake.modules.darwin."machines/darwin/blackphos" =
    { config, pkgs, lib, ... }:
    {
      imports = [
        inputs.home-manager.darwinModules.home-manager
      ]
      ++ (with flakeModules; [
        base
        ssh-known-hosts
      ]);

      networking.hostName = "blackphos";
      nixpkgs.hostPlatform = "aarch64-darwin";

      # Multi-user configuration
      users.users = {
        raquel = {
          uid = 501;
          home = "/Users/raquel";
          shell = pkgs.zsh;
        };
        crs58 = {
          uid = 502;
          home = "/Users/crs58";
          shell = pkgs.zsh;
        };
      };

      # Home-Manager configuration for multiple users
      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        users.raquel.imports = [
          flakeModulesHome."users/raquel"
          flakeModulesHome.core
          flakeModulesHome.shell
        ];
        users.crs58.imports = [
          flakeModulesHome."users/crs58"
          flakeModulesHome.ai
          flakeModulesHome.core
          flakeModulesHome.development
          flakeModulesHome.shell
        ];
      };
    };
}
```

**Key points:**
- Uses deferred module composition pattern with `flake.modules.darwin."machines/darwin/hostname"`
- Multiple users defined in machine config with separate home-manager imports
- Primary user (raquel) has basic config
- Admin user (crs58) has full development config

### NixOS server host

**Example**: cinnabar (zerotier controller)

```nix
# modules/machines/nixos/cinnabar/default.nix
{
  config,
  inputs,
  ...
}:
let
  flakeModules = config.flake.modules.nixos;
in
{
  flake.modules.nixos."machines/nixos/cinnabar" =
    { config, pkgs, lib, ... }:
    {
      imports = [
        inputs.srvos.nixosModules.server
        inputs.srvos.nixosModules.hardware-hetzner-cloud
        inputs.home-manager.nixosModules.home-manager
      ]
      ++ (with flakeModules; [
        base
        ssh-known-hosts
      ]);

      networking.hostName = "cinnabar";
      nixpkgs.hostPlatform = "x86_64-linux";
      system.stateVersion = "25.05";

      # User configuration managed via clan inventory users service
      # See: modules/clan/inventory/services/users.nix
    };
}
```

## User modules

### User-specific configuration

Each user has a module directory in `modules/home/users/<username>/default.nix`:

```nix
# modules/home/users/crs58/default.nix
{
  lib,
  ...
}:
{
  flake.modules.homeManager."users/crs58" =
    { config, pkgs, lib, flake, ... }:
    {
      home.stateVersion = "23.11";
      home.username = lib.mkDefault "crs58";
      home.homeDirectory = lib.mkDefault (
        if pkgs.stdenv.isDarwin then "/Users/${config.home.username}" else "/home/${config.home.username}"
      );

      # User-specific settings
      programs.git.settings = {
        user.name = "Cameron Smith";
        user.email = "cameron.ray.smith@gmail.com";
      };

      # sops-nix user secrets
      sops = {
        defaultSopsFile = ../../../../secrets/home-manager/users/crs58/secrets.yaml;
        secrets = {
          github-token = { };
          atuin-key = { };
        };
      };
    };
}
```

## Secrets management by user type

### The root and recovery keys

No account's own key reads every secret.
The two YubiKey root keys (`&root-stibnite-32720546`, `&root-pyrite-32720759`) and the post-quantum recovery key `&recovery`, which is kept in Bitwarden and opens every secret with no touch or hardware, are recipients of every rule in `.sops.yaml`; these alone read operator credentials:

```yaml
# .sops.yaml (excerpt)
keys:
  - &recovery age1pq1...                   # recovery
  - &root-stibnite-32720546 age1tagpq1...  # root key
  - &root-pyrite-32720759 age1tagpq1...    # root key

creation_rules:
  - path_regex: (secrets/services/.*\.yaml$|secrets/shared\.yaml$|secrets/test\.yaml$)
    key_groups:
      - age:
          - *root-stibnite-32720546
          - *root-pyrite-32720759
          - *recovery
```

Host secrets do not use host SSH keys: each machine reads its clan vars with its own machine key (see [Clan Integration](/concepts/clan-integration#secrets-management)).

### Home keys

Each home reads only its own home-manager secrets, with a key generated in that account on that host; the root keys and the recovery key are the other recipients, so the file is maintained with one of them:

```yaml
# .sops.yaml (excerpt)
keys:
  - &raquel-home-argentum age1pq1...

creation_rules:
  - path_regex: secrets/home-manager/users/raquel/.*\.yaml$
    key_groups:
      - age:
          - *root-stibnite-32720546
          - *root-pyrite-32720759
          - *recovery
          - *raquel-home-argentum
```

## SSH login keys

sshd on every host accepts a login only with a key the repository declares for the account: a person's `meta.sshKeys`, or a key a module sets in `users.users.<account>.openssh.authorizedKeys`.
NixOS writes those keys to `/etc/ssh/authorized_keys.d/<account>`, and nix-darwin to `/etc/ssh/nix_authorized_keys.d/<account>`, which sshd reads through `/bin/cat`.
An account's own `~/.ssh/authorized_keys` is never read, so a key added there by hand logs nobody in; to grant a login, declare the key and deploy.
The one exception is Gitea's account on magnetite, whose home file Gitea itself writes from the keys its users upload: sshd reads that file, and only that file, for that account.

Each host's machine check enforces the rule: it fails when sshd would read keys from anywhere else, including a stray `AuthorizedKeysFile`, `AuthorizedKeysCommand`, `TrustedUserCAKeys` or `AuthorizedPrincipalsFile` in sshd's configuration, or, on a Mac, when no file under `/etc/ssh/sshd_config.d` turns off macOS's own `AuthorizedKeysFile`.
The NixOS half is the base part `modules/system/sshd-declared-keys.nix`, the exception is in `modules/nixos/gitea.nix`, and the Macs follow srvos' darwin profile, imported through the `darwin-workstation` aspect.

## Machine fleet user assignments

| Host | Primary User | Admin User | Platform |
|------|--------------|------------|----------|
| stibnite | crs58 | crs58 | Darwin |
| blackphos (reserved, no machine) | raquel | crs58 | Darwin |
| rosegold | janettesmith | cameron | Darwin |
| argentum | christophersmith | cameron | Darwin |
| cinnabar | cameron | cameron | NixOS |
| electrum | cameron | cameron | NixOS |
| galena | cameron | cameron | NixOS |
| scheelite | cameron | cameron | NixOS |

## When to choose each pattern

### Use integrated home-manager when:
- You are the primary user of the machine
- You need system-level configuration changes
- You want unified activation (system + home in one command)
- You have sudo access

### Use standalone home-manager when:
- You are a secondary user on a shared machine
- You don't need system-level configuration
- Multiple users need isolated environments on the same host

## Aggregate-based composition

Users receive features through aggregate imports rather than individual modules:

```nix
# Example aggregates
aggregate-core      # XDG, fonts, SSH, basic tools
aggregate-ai        # Claude Code, MCP servers, AI tooling
aggregate-development  # Git, editors, languages
aggregate-shell     # Zsh, fish, starship, tmux
```

This pattern:
- Reduces duplication across user configs
- Makes feature sets consistent
- Simplifies adding/removing features

## See also

- [Host Onboarding Guide](/guides/host-onboarding) - Adding new hosts
- [Home Manager Onboarding](/guides/home-manager-onboarding) - User setup
- [Clan Integration](/concepts/clan-integration) - Deployment coordination
