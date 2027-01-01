---
title: "Bootstrap to Activation"
description: "Learn how to set up your first nix-managed machine from scratch, understanding each step along the way."
sidebar:
  order: 2
---

:::note
To set up a new Mac, follow [Getting started](/guides/getting-started/): it is the complete way, with an example.
This tutorial explains the ideas behind the steps, and leaves out some that a new Mac needs.
:::

This tutorial guides you through setting up a new machine with this infrastructure, teaching you the concepts behind each step so you can confidently work with the system going forward.

## What you will learn

After this tutorial, you will understand:

- How Nix flakes provide reproducible, declarative system configuration
- What the deferred module composition pattern is and why we organize modules by aspect rather than by host
- How direnv automatically activates your development environment
- What happens during system activation and how to verify success
- How to explore your machine's configuration and make sense of the module structure

## Prerequisites

Before starting, you need:

- **Physical or SSH access** to a macOS or NixOS machine
- **Administrator privileges** (sudo access)
- **Git and make installed**; on a Mac, `xcode-select --install` brings both
- **Access** to the repository `sciexp/orbifold`, or a public clone ([what differs](/guides/getting-started/#with-only-the-public-repository))
- **Internet connectivity** for downloading packages

No prior Nix experience is required, but familiarity with command-line basics helps.

## Estimated time

45-60 minutes for your first run through.
Subsequent machines take 15-20 minutes once you understand the concepts.

## The architecture

Before touching the keyboard, let's understand what we're building toward.

### Why Nix?

Traditional system configuration involves installing packages manually, editing configuration files in `/etc/`, and hoping you remember what you changed when something breaks.
Nix takes a different approach: your entire system configuration lives in version-controlled files, and the system state is derived from those files deterministically.

This means:

- **Reproducibility**: The same configuration produces the same system, every time
- **Rollback**: Every change creates a new generation you can roll back to
- **Declarative**: You describe what you want, not how to get there

### The four-layer architecture

This infrastructure combines four complementary technologies:

1. **Flake-parts** provides the foundation, organizing everything as composable modules
2. **Deferred module composition** organizes modules by aspect (what they do) rather than by host (where they run)
3. **Clan-core** coordinates multi-machine deployments with inventory-based service assignment
4. **Overlays** provide stable fallbacks through multi-channel nixpkgs access

**Module system foundation**: The deferred module composition pattern uses deferred modules that delay evaluation until fixpoint computation.
These deferred modules make possible the cross-cutting configuration patterns you'll see below.
See [Deferred Module Composition](/concepts/deferred-module-composition/) for conceptual explanation.

You don't need to understand all of this deeply right now.
The most important point is that your machine configuration is just one piece of a larger, well-organized system.

For deeper understanding, see [Architecture overview](/concepts/architecture-overview).

### Deferred module composition organization

Traditional nix configs often organize by host: all of `stibnite`'s configuration in one place, all of `blackphos`'s in another.
This leads to duplication when multiple machines need similar features.

The deferred module composition pattern instead organizes by aspect:

```
modules/
├── machines/         # Machine-specific configurations
│   ├── darwin/       # macOS hosts
│   └── nixos/        # NixOS hosts
├── home/             # User environment modules
│   ├── users/        # Per-user configurations
│   └── shell/, core/ …  # Shared features, one folder each
├── nixpkgs/          # Package customizations
└── clan/             # Multi-machine coordination
```

Each feature (git configuration, shell setup, development tools) lives in its own module.
Machines compose these modules to build their complete configuration.

For the full explanation, see [Deferred Module Composition](/concepts/deferred-module-composition).

## Step 1: Clone the repository

Let's start by getting the configuration onto your machine.

```bash
cd ~/projects  # Or wherever you keep your code
git clone git@github.com:sciexp/orbifold.git
cd orbifold/platform/vanixiets
```

Take a moment to explore the structure:

```bash
ls -la
```

You'll see:

- `flake.nix` - The entry point defining all outputs
- `modules/` - The deferred module composition hierarchy
- `secrets/` - Encrypted secrets (we'll cover this in the secrets tutorial)
- `justfile` - Task runner with common operations
- `Makefile` - Bootstrap automation

The `flake.nix` file is intentionally minimal because most logic lives in the auto-discovered modules.
This is the deferred module composition pattern at work.

## Step 2: Bootstrap Nix and direnv

The bootstrap process installs Nix (if needed) and sets up direnv for automatic environment activation.

```bash
make bootstrap
```

This command:

1. Runs `bash scripts/bootstrap.sh`, which installs Nix with the installer of the NixOS project where there is no Nix yet
2. Installs direnv for automatic development shell activation, and adds its line to the start file of your shell

Where that file is kept by something else, home-manager for example, the script prints the line instead.

**Why direnv?**
When you enter a directory with a `.envrc` file, direnv automatically activates the appropriate environment.
You get the right tools, environment variables, and shell configuration without remembering to run anything.

After bootstrap completes, open a new terminal in this directory, so that the shell finds Nix and direnv.

## Step 3: Allow direnv

Now activate the development environment:

```bash
direnv allow
```

The first time takes a few minutes as Nix downloads and builds the development shell.
You'll see output as packages are fetched from the cache or built locally.

Once complete, your prompt may change (depending on your shell configuration), and you'll have access to all the tools defined in the flake's `devShells`.

**Verify the environment:**

```bash
which just clan
```

These commands should point to paths inside `/nix/store/`, confirming the development shell is active.

## Step 4: Explore your machine configuration

Before activating, let's understand what configuration will be applied.

### Find your machine

Machines are defined in the clan inventory and have corresponding module directories:

```bash
# Darwin machines
ls modules/machines/darwin/

# NixOS machines
ls modules/machines/nixos/
```

The current fleet includes:

- **Darwin**: stibnite, rosegold, argentum, and blackphos, a reserved name with no machine whose configuration is the template for the next MacBook
- **NixOS**: cinnabar, magnetite, the laptop pyrite, and electrum, galena and scheelite, which are switched off

Find your machine's directory.
If a new Mac is not listed, write its configuration as [Add the Mac](/guides/getting-started/#add-the-mac) shows; for a server, see [Adding a host](/guides/host-onboarding#adding-a-host-to-the-configuration).

### Understand the module structure

Open your machine's main configuration file.
For a darwin machine like `stibnite`:

```bash
cat modules/machines/darwin/stibnite/default.nix
```

You'll see imports of various modules.
These imports follow the deferred module composition pattern, pulling in features from across the module hierarchy rather than defining everything inline.

Notice how the file is relatively short.
Most configuration comes from:

- Shared modules, such as `darwin-workstation`, which the host file imports by name
- The accounts that `modules/lib/host-users.nix` names for the machine, each of which gets its person's home

### Trace an import

The homes are composed in the same way, from aggregates, modules that bundle related features.
The list of a person's aggregates is in the file `meta.nix`:

```bash
cat modules/home/users/crs58/meta.nix
```

This shows how a user's environment is composed from smaller, focused modules.
Each module handles one concern (git, shell, development tools), making the system easier to understand and modify.

## Step 5: Validate before activating

Always validate your configuration builds before activating:

**For darwin machines:**

```bash
nix build .#darwinConfigurations.<hostname>.system --dry-run
```

The `--dry-run` flag shows what would be built without actually building.

**For NixOS machines:**

```bash
nix build .#nixosConfigurations.<hostname>.config.system.build.toplevel --dry-run
```

If there are no errors, Nix can evaluate the configuration; it has not built it, and the activation can still stop.

## Step 6: Activate your configuration

Before the first time, read [what activation changes](/guides/getting-started#before-the-first-activation): on a Mac it also uninstalls Homebrew programs that are not in the configuration.
Then apply the configuration to your system.

**For darwin machines:**

```bash
just host darwin <hostname> --ask
```

`--ask` shows which Nix packages change, and waits for your yes.
Once the Mac itself has that name, `just activate` detects it.

**For NixOS machines managed by clan:**

You run nothing: they take each signed [release](/development/operations/releasing/), which an administrator makes.

### What happens during activation?

The activation process:

1. **Builds** the complete system configuration from your flake
2. **Creates** a new system generation in `/nix/store`
3. **Switches** symlinks to point to the new generation
4. **Runs** activation scripts (creating users, starting services, etc.)

If the build fails, nothing has changed.
If the activation fails, your previous generation is still there, but programs that Homebrew uninstalled do not come back by themselves.

### Verify activation

After activation completes:

```bash
# The newest generations, the current one marked
sudo darwin-rebuild --list-generations | tail -n 5  # macOS
nixos-rebuild list-generations | head -n 5          # NixOS

# Verify a package is available
which git
git --version

# The current home-manager generation (if you have user configuration)
readlink ~/.local/state/home-manager/gcroots/current-home
```

If the machine is a member of the private network ([Joining the private network](/guides/host-onboarding#joining-the-private-network)), list the members it reaches:

```bash
sudo tinc -n vanixiets dump reachable nodes
```

## What you've learned

You've now completed your first bootstrap-to-activation cycle.
Along the way, you learned:

- **Nix flakes** provide reproducible, declarative system configuration
- **Deferred module composition** groups modules by aspect, reducing duplication
- **direnv** automatically activates your development environment
- **Validation before activation** catches errors before they affect your system
- **Generations** let you go back to an earlier system, except for what Homebrew removed

## Next steps

Now that your machine is activated, you should:

1. **Set up secrets** if you haven't already.
   The [Secrets Setup Tutorial](/tutorials/secrets-setup) walks you through secrets management with clan vars and legacy sops-nix.

2. **Understand your user configuration** by reading through your user module in `modules/home/users/`.

3. **Explore the guides** for operational tasks:
   - [Getting Started Guide](/guides/getting-started), the complete way for a new Mac
   - [Host Onboarding Guide](/guides/host-onboarding) for adding new machines

4. **Deepen your understanding** with the concepts documentation:
   - [Deferred Module Composition](/concepts/deferred-module-composition) for module organization
   - [Clan Integration](/concepts/clan-integration) for multi-machine coordination

## Troubleshooting

### direnv not activating

If your prompt doesn't change after `direnv allow`:

```bash
# Ensure direnv hook is in your shell config
grep direnv ~/.zshrc  # or ~/.bashrc

# If missing, add it
echo 'eval "$(direnv hook zsh)"' >> ~/.zshrc
source ~/.zshrc
```

### Build fails with hash mismatch

The file that Nix downloaded is not the one whose hash the repository records.
Do not run `nix flake update`: it raises every input of the repository and does not repair the hash.
If you did not change the package, report the message; [Handling broken packages](/guides/handling-broken-packages/) has the ways to repair one.

### darwin-rebuild not found

The development shell does not have it: it comes with the first activation.
Use `just host darwin <hostname>`, which works without `darwin-rebuild`.

### Permission denied during activation

You need administrator privileges.
`just host darwin <hostname>` asks for them itself, and `darwin-rebuild switch` has to run with `sudo`.

For more troubleshooting, see the [Host Onboarding Guide](/guides/host-onboarding#troubleshooting).
