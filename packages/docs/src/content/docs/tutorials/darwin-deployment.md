---
title: "Darwin Deployment"
description: "Learn how to deploy and manage macOS machines with nix-darwin, from initial setup to a member of the fleet's private network."
sidebar:
  order: 4
---

This tutorial guides you through deploying a macOS machine using nix-darwin.
You'll understand how darwin differs from NixOS, see your machine join the fleet's private network, and learn the patterns that make darwin management effective.

## What you will learn

After this tutorial, you will understand:

- How nix-darwin provides declarative macOS configuration
- Why darwin uses different patterns than NixOS (and the practical implications)
- How a Mac becomes a member of the private network by being deployed
- The structure of darwin machine configurations in this infrastructure
- How to deploy, update, and troubleshoot darwin hosts

## Prerequisites

Before starting, you should have:

- Completed the [Bootstrap to Activation Tutorial](/tutorials/bootstrap-to-activation)
- Completed the [Secrets Setup Tutorial](/tutorials/secrets-setup)
- A macOS machine (Apple Silicon or Intel)
- Administrator access to the machine
- The repository cloned and direnv activated

## Estimated time

60-90 minutes for a complete darwin deployment.
Updates take 10-15 minutes once the initial setup is complete.

## Darwin in this infrastructure

Before deploying, let's understand what makes darwin different and why those differences matter.

### What is nix-darwin?

[nix-darwin](https://github.com/LnL7/nix-darwin) brings NixOS-style declarative configuration to macOS.
It manages system preferences, launchd services, homebrew packages, and more through Nix expressions.

Unlike NixOS, which controls the entire operating system, nix-darwin works alongside macOS.
Apple controls the kernel, core system services, and many aspects of the user interface.
nix-darwin handles the parts that macOS allows external tools to configure.

### Darwin vs NixOS in this fleet

The infrastructure includes darwin machines, a darwin configuration kept under the reserved name blackphos for the next MacBook, and NixOS machines, all listed in `modules/lib/hosts.nix`:

**Darwin machines:**
- **stibnite** - crs58's primary workstation (single user)
- **blackphos** - reserved name with no machine; its configuration (dual user: raquel primary, crs58 admin) is the template for the next MacBook
- **rosegold** - janettesmith's workstation (dual user: janettesmith primary, cameron admin)
- **argentum** - christophersmith's workstation (three users: christophersmith primary, raquel, cameron admin)

**Key differences from NixOS:**

| Aspect | Darwin | NixOS |
|--------|--------|-------|
| Deployment | `just activate` | `clan machines update` |
| Secrets (clan vars) | clan vars; machine key installed once with `clan vars upload <host>` | clan vars; machine key installed by `clan machines update` |
| Secrets (sops-nix) | sops-nix (user secrets) | sops-nix (user secrets) |
| Private network | tincr, as a launchd daemon | tincr, as a systemd service |
| Service management | launchd | systemd |
| Disk management | macOS manages | disko via clan |

These differences shape how you approach darwin configuration and deployment.

### What Homebrew does here

Most graphical apps come as Homebrew casks.
The configuration lists them (`modules/darwin/homebrew.nix`), and activation has Homebrew install them.
Command-line tools and services, the daemon of the private network included, come from Nix.

## Step 1: Explore the darwin configuration structure

Let's understand how darwin machines are configured before making changes.

### Module hierarchy

```bash
ls modules/machines/darwin/
```

Each darwin machine has its own directory containing:
- `default.nix` - Main configuration importing modules and defining machine-specific settings
- Machine-specific overrides as needed

### Examine a machine configuration

Look at a typical darwin configuration:

```bash
cat modules/machines/darwin/stibnite/default.nix
```

You'll see a structure like:

```nix
{ config, pkgs, ... }:
{
  imports = [
    # Aggregate imports
  ];

  # Machine identification
  networking.hostName = "stibnite";

  # Homebrew casks this machine has beside the fleet's common ones
  custom.homebrew.additionalCasks = [ "inkscape" ];

  # User imports
  home-manager.users.crs58 = import ../../../home/users/crs58;
}
```

### Aggregates

Darwin configurations use aggregate imports to pull in related features.
These aggregates compose modules by functional area:

```bash
ls modules/home/all/
```

Common aggregates include:
- **aggregate-core** - Essential tools everyone needs
- **aggregate-shell** - Shell configuration (zsh, starship, etc.)
- **aggregate-development** - Development tools (git, editors, etc.)
- **aggregate-ai** - AI tooling (claude-code, etc.)

Because users import aggregates, a change to one affects all users who import it, which reduces duplication.

## Step 2: Verify your machine configuration exists

Before deploying, ensure your machine has a configuration.

### Check for existing configuration

```bash
ls modules/machines/darwin/
```

If your hostname appears in the list, you have a configuration.
If not, you'll need to create one; see the [Host Onboarding Guide](/guides/host-onboarding#darwin-host-onboarding-macos).

### Verify the configuration builds

```bash
nix build .#darwinConfigurations.<hostname>.system --dry-run
```

A successful dry-run means the configuration is valid Nix.
Any errors indicate configuration problems to fix before proceeding.

## Step 3: Understand the deployment process

Darwin deployment differs from NixOS because darwin-rebuild runs on the machine itself rather than being pushed from a controller.

### The activation flow

1. **Build**: Nix evaluates your configuration and builds derivations
2. **Switch**: darwin-rebuild creates a new generation and updates symlinks
3. **Activate**: Activation scripts run (user creation, service registration, etc.)
4. **Homebrew**: If configured, homebrew packages install or update
5. **Post-activation**: Custom scripts run

### Generations and rollback

Each successful activation creates a new "generation."
You can list and roll back to previous generations:

```bash
# List recent generations
darwin-rebuild --list-generations | head -10

# Roll back to previous generation
darwin-rebuild switch --rollback
```

Rollback makes changes safer: if one breaks something, you can roll back immediately.

One exception holds for the mesh: stibnite, argentum and rosegold each set their `meshCrypto` in `modules/lib/hosts.nix` to `"pq"`, and none of the three may ever be activated from, or rolled back to, a commit older than its switch to that value.
This is because a Mac and its tincr peers must run commits on the same side of a change to that Mac's `meshCrypto`.
A pair whose host files disagree does not fall back to the classical key exchange and does not connect.

## Step 4: Deploy your darwin configuration

Before the first time, read [what activation changes](/guides/getting-started#before-the-first-activation): it also uninstalls Homebrew programs that are not in the configuration.
Then deploy the configuration to your machine.

### Standard deployment

```bash
darwin-rebuild switch --flake .#<hostname>
```

Or use the convenient just task:

```bash
just activate
```

The `just activate` command auto-detects your platform and hostname.

### First-time deployment

If this is a fresh machine without prior darwin-rebuild history, you might need:

```bash
# First time on a new machine
darwin-rebuild switch --flake .#hostname --impure
```

The `--impure` flag allows access to files outside the flake during initial setup.
Subsequent rebuilds shouldn't need it.

### Watch the output

During deployment, observe:
- **Building**: Derivations being built or fetched from cache
- **Activating**: System changes being applied
- **Homebrew**: Cask installations
- **Post-activation**: Custom scripts running

If you see errors, note the specific message for troubleshooting.

## Step 5: Configure secrets for darwin

Darwin machines use clan vars for machine secrets and sops-nix for user-level secrets.
A darwin host with a machine key in the repository needs it installed once with `clan vars upload <hostname>`; `just activate` stops and prints that command while `/var/lib/sops-nix/key.txt` is missing or differs.

### Ensure your age key exists

```bash
ls -la ~/.config/sops/age/keys.txt
```

If the key doesn't exist, complete the [Secrets Setup Tutorial](/tutorials/secrets-setup) first.

### Verify secrets deployment

After activation, check that secrets deployed:

```bash
ls -la ~/.config/sops-nix/secrets/
```

You should see your configured secrets as files with restricted permissions.

### Test a secret

```bash
# View a secret (be careful with sensitive values)
cat ~/.config/sops-nix/secrets/github-token
```

If secrets aren't appearing, check:
1. Your age key is in the correct location
2. Your public key is in `.sops.yaml`
3. The sops configuration in your home-manager module is correct

## Step 6: Verify the complete deployment

Let's confirm everything is working.

### System verification

```bash
# Check the current generation
darwin-rebuild --list-generations | head -3

# Verify system profile
echo $PATH | tr ':' '\n' | grep nix

# Check a nix-installed binary works
which git
git --version
```

### Home-manager verification

```bash
# Check home-manager generations
home-manager generations | head -3

# Verify home-manager profile
ls -la ~/.nix-profile/
```

### Network verification

The private network connects the fleet's machines wherever they are.
It is a tincr mesh: the machines are equal members, and none of them admits the others.
Your Mac is a member because it has a record in the host registry and a key among its clan vars, and the deployment started the daemon.
The other members accept it once they run a commit that has its key ([Joining the private network](/guides/host-onboarding#joining-the-private-network)).

```bash
# The members your Mac reaches
sudo tinc -n vanixiets dump reachable nodes

# The names have IPv6 addresses only, so use ping6 on a Mac
ping6 -c 3 cinnabar.sciexp.internal

# SSH to another machine (if configured)
ssh cinnabar.sciexp.internal
```

### Complete checklist

- [ ] `darwin-rebuild --list-generations` shows recent generation
- [ ] Nix-installed tools available in PATH
- [ ] Home-manager configuration active
- [ ] Secrets deployed to `~/.config/sops-nix/secrets/`
- [ ] The list of reachable nodes names cinnabar
- [ ] Can reach other machines on the mesh

## What you've learned

You've now deployed a darwin machine from start to finish.
Along the way, you learned:

- **nix-darwin** provides declarative macOS configuration alongside (not replacing) macOS
- **Homebrew integration** installs the graphical apps that the configuration lists
- **The private network** takes a machine in through its registry record and its key, with no step by hand
- **sops-nix** provides user-level secrets on both darwin and NixOS platforms
- **Generations** provide rollback safety for darwin configurations

## Next steps

Now that your darwin machine is deployed:

1. **Customize your configuration** by modifying your user module in `modules/home/users/`

2. **Learn about NixOS deployment** if you manage servers.
   The [NixOS Deployment Tutorial](/tutorials/nixos-deployment) covers terranix provisioning and clan deployment.

3. **Review operational procedures** in the guides:
   - [Host Onboarding Guide](/guides/host-onboarding#darwin-host-onboarding-macos) for adding more darwin machines
   - [Secrets Management Guide](/guides/secrets-management) for secret rotation and sharing

4. **Understand the architecture** more deeply:
   - [Deferred Module Composition](/concepts/deferred-module-composition) for module organization
   - [System-user Integration](/concepts/system-user-integration) for user configuration approaches

## Troubleshooting

### darwin-rebuild not found

Ensure your development shell is active:

```bash
cd /path/to/infra
direnv allow
which darwin-rebuild
```

### "No configuration for hostname"

Your machine needs a configuration entry.
Check `modules/machines/darwin/` for your hostname, or create one following the [Host Onboarding Guide](/guides/host-onboarding#darwin-host-onboarding-macos).

### Homebrew cask installation fails

Check if Homebrew itself is working:

```bash
brew doctor
brew update
```

If Homebrew needs installation:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

### The private network does not connect

See [the host is not in the private network](/guides/host-onboarding#both-the-host-is-not-in-the-private-network) in the Host Onboarding Guide.

### Activation script errors

Check the specific error message.
Common issues:
- Missing Homebrew (`brew` not found)
- Network issues during package download
- Permission problems (need `sudo` for some operations)

For more troubleshooting, see the [Host Onboarding Guide](/guides/host-onboarding#troubleshooting).
