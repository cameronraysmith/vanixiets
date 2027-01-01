---
title: Getting started
description: Quick start guide for bootstrapping and using this configuration
sidebar:
  order: 3
---

This guide walks through bootstrapping a new machine with this configuration.

:::tip[Looking for a structured review?]
See [Reading paths](/guides/reading-paths/) for recommended sequences of pages organized by topic of interest.
:::

:::note
This repository pertains to a particular set of users and machines and is not directly structured as a template, but could relatively easily be treated as such via renaming.
:::

## Prerequisites

Before you begin, ensure you have:

- Physical access or SSH access to the target machine
- macOS (for nix-darwin) or NixOS system
- Internet connection for downloading Nix and packages

## Quick setup

### Step 1: Clone the repository

```bash
git clone https://github.com/sciexp/vanixiets.git
cd vanixiets
```

### Step 2: Bootstrap Nix and essential tools

:::note[make vs just]
This repository uses two task runners: `make` for initial bootstrap (before the devshell exists) and `just` for daily operations (after the devshell is available).
The Makefile provides `bootstrap` and `verify` targets that work without Nix.
Once you enter the devshell via `direnv allow` or `nix develop`, use `just` commands for all other tasks.
:::

```bash
make bootstrap && exec $SHELL
```

**What this does:**

- Runs `bash scripts/bootstrap.sh`, which installs Nix with a pinned release of the [NixOS nix-installer](https://github.com/NixOS/nix-installer), checked against its SHA-256, where there is no Nix yet; it says what it will change and asks first
- That Nix has these settings in `/etc/nix/nix.conf`, until the first activation replaces them:
  - Enables flakes and nix-command experimental features
  - Trusts root, and after a yes to the script's first question the accounts that may use `sudo`, so that they can use the binary caches of this flake; a program that they run can then become root through Nix
  - Enables parallel builds (max-jobs=auto)
  - Allows binary cache substitution for all derivations (always-allow-substitutes)
  - Configures legacy NIX_PATH compatibility (extra-nix-path)
- Installs direnv for automatic environment activation, and adds its line to the start file of your shell

### Step 3: Allow direnv

```bash
direnv allow
# or if already in the shell:
direnv reload
```

**What this does:**

- Automatically loads the Nix development shell
- Makes `just` and other dev tools available
- Activates the project environment
- Installs the commit hooks, so do this once in every new clone and working tree ([Working in a checkout](/about/contributing/working-in-a-checkout/))

### Step 4: Verify installation

```bash
make verify
```

**This checks:**

- Nix installation
- Flakes support
- Flake validity

### Step 5: Set up secrets (optional, for existing users)

Generate your home's sops age key on this workstation; follow [Workstation age key](/guides/secrets-management#workstation-age-key).

**What this does:**

- Appends a home key, generated on this workstation, to `~/.config/sops/age/keys.txt`; each workstation you use has its own
- Skip this if you're just exploring the configuration

### Before the first activation

Activation changes the whole computer, not only this folder.
On a Mac:

- **Homebrew uninstalls each app and package that is not in the configuration.**
- Homebrew installs every app, font and package that the configuration lists.
- The accounts that the configuration names for this host are set up.
- The account marked `admin` in `modules/lib/host-users.nix` may then use `sudo` without a password.

`--ask` does not show what Homebrew will uninstall, so compare the two lists yourself.
Homebrew's list shortens the name of a cask from a tap: `hewigovens/tap/jayjay` in the configuration is `jayjay` there.

```bash
brew leaves && brew list --cask
nix eval --json .#darwinConfigurations.<hostname>.config.homebrew --apply 'h: map (x: x.name) (h.casks ++ h.brews)'
```

To keep a program, add it to `custom.homebrew.additionalCasks` or `custom.homebrew.additionalBrews` in the host's file, `modules/machines/darwin/<hostname>/default.nix`.

:::caution[Activate only a configuration written for your own computer]
The hosts in this repository are our machines.
The reserved name blackphos has no machine, but it still names the accounts of two of us: replace them in `modules/lib/host-users.nix` before you use it.

Robots merge into `main` of the public repository before anybody has judged a commit.
In a clone of `sciexp/vanixiets`, read the commit that you activate, and never use `--main` or `--rev main`.
If you have access to `sciexp/orbifold`, work in its folder `platform/vanixiets` instead.
:::

### Step 6: Activate configuration

On the computer that you want to activate, run the recipe `activate`; with `--ask` it shows which Nix packages change and waits for your yes:

```bash
just activate --ask
```

This activates the working copy, uncommitted edits included.
To activate exactly one commit instead, from a clean temporary clone, add `--rev` with the id of a commit that you have read: `just activate --rev <commit> --ask`.
The commit is fetched from `origin` first.
In `platform/vanixiets` of `sciexp/orbifold`, `--rev` may also name a branch, a tag or `pr/<n>`, and `--main` stands for `origin/main`.

The program prints the commit it resolved and whether it is on `main`, and refuses a commit that is not on `main` unless `--unmerged` is given.
It also refuses a commit from before the re-encryption of every secret to post-quantum readers, whose secrets the hosts' present keys cannot decrypt; the floor is recorded in `modules/lib/secret-rotation/activation-floor.nix`.
`nix run .#vanixiets-activate -- --help` lists the resolution rules.

It would be best to first understand the more verbose ways of accomplishing similar tasks described below, and then revert to using various relevant variations of the above command, because its output is much more informative and easier to understand.
That comes from its use of nix flake apps that call relevant subcommands of the [nh cli](https://github.com/nix-community/nh) and thus use the [nix-output-monitor](https://github.com/maralorn/nix-output-monitor) and [dix diff](https://github.com/faukah/dix).

**For NixOS hosts** (local access):

```bash
nixos-rebuild switch --flake .#<hostname>
```

**For NixOS hosts** (remote or local via clan):
:::note
If the remote machine has the same system platform and architecture as your local machine, its configuration is by default built on the local machine.
The build outputs are then transferred to the remote machine over ssh.
:::

```bash
clan machines update <hostname>
```

**For darwin hosts** (macOS):

```bash
darwin-rebuild switch --flake .#<hostname>
```

## Essential commands

Once you've activated direnv, you have access to the `just` task runner:

```bash
# Show all available commands
just help

# Or just run 'just' to see the command list
just
```

### Common tasks

**System management:**

```bash
just activate          # Activate configuration for current user/host
just nix update        # Update nix flake inputs
just nix verify        # Verify system builds without activating
```

**Development:**

```bash
just nix dev           # Enter development shell manually
just lint              # Run the commit hooks over the whole tree
just nix clean         # Remove build output links
```

**Secrets:**

```bash
just secrets check      # Verify secrets access
just secrets edit FILE  # Edit encrypted secret
just secrets validate   # Validate all secrets decrypt correctly
```

**Troubleshooting:**

```bash
just nix bisect-nixpkgs  # Find breaking nixpkgs commits
just nix verify          # Test if configuration builds
```

See the full command reference by running `just help` after activating the dev shell.

## Repository structure

**Architecture note**: This infrastructure uses [deferred module composition](/concepts/deferred-module-composition/) (the aspect-based pattern) built on nixpkgs' module system.
For deeper understanding of why patterns work, see [Module System Primitives](/concepts/module-system-primitives/).

This configuration uses the [deferred module composition pattern](/concepts/deferred-module-composition) where every Nix file is a flake-parts module organized by *aspect* (feature) rather than by *host*:

```
infra/
├── modules/
│   ├── clan/         # Clan integration (machines, inventory, services)
│   ├── darwin/       # nix-darwin modules (all darwin hosts)
│   ├── home/         # Home-manager modules (all users)
│   │   ├── ai/       # AI tooling (claude-code, MCP servers)
│   │   ├── development/ # Dev environment (git, editors)
│   │   ├── shell/    # Shell configuration (zsh, fish)
│   │   └── users/    # User-specific modules
│   ├── machines/     # Machine-specific configurations
│   │   ├── darwin/   # Darwin hosts (stibnite, blackphos, rosegold, argentum)
│   │   └── nixos/    # NixOS hosts (cinnabar, electrum, galena, scheelite)
│   ├── nixos/        # NixOS modules (all nixos hosts)
│   └── nixpkgs/      # Overlay composition (channels, stable fallbacks, overrides)
├── pkgs/             # Custom packages (pkgs-by-name pattern)
├── secrets/          # Encrypted secrets (legacy sops-nix)
└── vars/             # Clan-generated secrets (clan vars)
```

Key concepts:

- **Aspect-based organization**: Features (git, shell, AI tools) defined once, shared across hosts
- **Machine-specific configs**: Only truly unique settings in `modules/machines/`
- **Auto-discovery**: [import-tree](https://github.com/vic/import-tree) automatically imports all modules

See [Repository Structure](/reference/repository-structure) for complete directory mapping.

## Next steps

### Learn the architecture

- [Deferred Module Composition](/concepts/deferred-module-composition) - Core pattern where every file is a flake-parts module
- [Clan Integration](/concepts/clan-integration) - Multi-machine coordination and secrets management
- [System-user Integration](/concepts/system-user-integration) - Admin vs non-admin users

### Set up a new machine

- [Host Onboarding](/guides/host-onboarding) - Add a new Darwin or NixOS host
- [User Onboarding](/guides/home-manager-onboarding) - Add a new user to an existing host

### Operational tasks

- [Secrets Management](/guides/secrets-management) - Managing encrypted secrets with sops-nix
- [Handling broken packages](/guides/handling-broken-packages) - Fixing broken packages from nixpkgs unstable

## Tutorials

For in-depth learning-oriented walkthroughs, see:

- [Bootstrap to Activation](/tutorials/bootstrap-to-activation/) - Step-by-step initial setup and activation
- [Secrets Setup](/tutorials/secrets-setup/) - Secrets management with clan vars and legacy sops-nix
- [Darwin Deployment](/tutorials/darwin-deployment/) - Complete macOS deployment workflow
- [NixOS Deployment](/tutorials/nixos-deployment/) - Cloud server provisioning and deployment

## Troubleshooting

### Nix not found after bootstrap

**Solution:** Restart your shell or source the nix profile:

```bash
exec $SHELL
# or
source /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
```

### Direnv not activating

**Solution:** Ensure direnv is installed and hooked into your shell.
Check `~/.bashrc` or `~/.zshrc` for:

```bash
eval "$(direnv hook bash)"  # or zsh
```

### Build failures

**Solution:** Check if nixpkgs unstable has breaking changes:

```bash
just nix verify  # Test build without activating
```

If build fails, see [Handling broken packages](/guides/handling-broken-packages) for troubleshooting workflow.

### Secrets not decrypting

**Solution:** Ensure your age key is set up and is a recipient of your secrets:

```bash
age-keygen -y ~/.config/sops/age/keys.txt                                         # your public keys
sops -d secrets/home-manager/users/<user>/secrets.yaml >/dev/null && echo ok        # decrypts?
```

See [Secrets Management](/guides/secrets-management) for detailed troubleshooting.

## Getting help

### Documentation

- [Guides](/guides/) - Task-oriented how-tos
- [Concepts](/concepts/) - Understanding-oriented explanations
- [Reference](/reference/repository-structure/) - Information-oriented lookup

### External resources

- [Nix manual](https://nixos.org/manual/nix/stable/) - Official Nix documentation
- [NixOS wiki](https://nixos.wiki/) - Community documentation
- [nix-darwin](https://github.com/LnL7/nix-darwin) - macOS system configuration
- [home-manager](https://github.com/nix-community/home-manager) - User environment management
- [clan documentation](https://clan.lol/) - Multi-machine coordination

### Community

- [GitHub Discussions](https://github.com/sciexp/vanixiets/discussions) - Ask questions
- [GitHub Issues](https://github.com/sciexp/vanixiets/issues) - Report bugs

## What's next?

Now that you're set up, you can:

- Explore the configuration files to understand the setup
- Customize the configuration for your needs
- Add new hosts or users following the onboarding guides
- Set up secrets management for sensitive data
