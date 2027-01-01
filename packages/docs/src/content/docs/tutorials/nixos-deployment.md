---
title: "NixOS Deployment"
description: "Learn how to provision cloud infrastructure and deploy NixOS servers using terranix and clan."
sidebar:
  order: 5
---

This tutorial guides you through deploying NixOS servers to cloud providers.
You'll understand infrastructure provisioning with terranix, deployment orchestration with clan, and how secrets management works on NixOS with clan vars.

:::caution[For administrators]
Carrying this out takes a root key, costs money, and can erase a server.
Without that task, read it as a description of how our servers are made, and run none of its commands.
:::

## What you will learn

After this tutorial, you will understand:

- How terranix translates Nix expressions into Terraform configurations
- The multi-cloud strategy for Hetzner and GCP deployments
- How clan inventory coordinates service assignment across machines
- The complete deployment flow from infrastructure provisioning to system activation
- Secrets management with clan vars on NixOS

## Prerequisites

Before starting, you should have:

- Done Steps 1 to 3 of the [Bootstrap to Activation Tutorial](/tutorials/bootstrap-to-activation)
- Read the [Secrets Setup Tutorial](/tutorials/secrets-setup)
- A root key or the recovery key, which opens the cloud credentials stored under `sops/secrets/`
- The repository cloned with direnv activated

## Estimated time

90-120 minutes for your first deployment including infrastructure provisioning.
Subsequent updates take 15-30 minutes.

## NixOS in this infrastructure

Before provisioning anything, let's understand what makes NixOS deployment different from darwin.

### NixOS vs darwin deployment models

You activate a Mac on the Mac itself, with `just activate`, and watch it.

A server takes its configuration by a signed release.
An administrator signs a merged commit, and each server fetches it, switches to it and checks itself ([Releasing](/development/operations/releasing/)).
Only the first installation, and a deploy by hand, go from a workstation to the server over SSH.

This model enables:
- **Central management**: One release reaches all servers
- **Consistent state**: All configuration lives in git, not scattered across machines
- **Coordination**: Services that span machines can be configured together

### The NixOS fleet

The infrastructure includes a NixOS laptop, pyrite, and NixOS servers at two cloud providers; `modules/lib/hosts.nix` lists them all:

**Hetzner Cloud:**
- **cinnabar** - Always-on server and a name server of the private network (enabled by default)
- **electrum** - Secondary test VM (disabled by default in terranix)
- **magnetite** - Build infrastructure server and the other name server of the private network (enabled by default)

**Google Cloud Platform:**
- **galena** - CPU-only compute node (e2-standard-8, toggle-controlled)
- **scheelite** - GPU compute node (n1-standard-8 with Tesla T4, toggle-controlled)

Each cloud serves different purposes: Hetzner for cost-effective always-on infrastructure, GCP for burst compute and GPU workloads.

### Toggle patterns for cost control

Cloud VMs cost money when running.
The infrastructure uses toggle patterns to enable/disable machines:

```nix
# In modules/lib/cloud-machines.nix
cinnabar.enabled = true;   # Always on - a name server of the private network
electrum.enabled = false;  # Disabled by default - enable when needed
galena.enabled = false;    # Enable when needed
scheelite.enabled = false; # Enable when GPU needed
```

When `enabled = false`, an apply destroys the cloud resources, and the data on the server's disk with them.
Hetzner servers are protected: an apply deletes one only after an earlier apply set its `delete_protection` and `rebuild_protection` to false (`modules/terranix/hetzner.nix`).
The machine's NixOS configuration, its entry in the clan inventory and its disk layout stay in the repository.
Enable it again and apply, and a new, empty machine gets the same configuration.

## Step 1: Understand terranix

Terranix bridges Nix and Terraform, letting you write infrastructure as Nix expressions.

### What terranix does

Traditional Terraform uses HCL (HashiCorp Configuration Language).
Terranix lets you write the same infrastructure definitions in Nix:

```nix
# Nix expression (terranix)
resource.hcloud_server.cinnabar = {
  name = "cinnabar";
  server_type = "cx43";
  image = "debian-12";
  location = "fsn1";
};
```

In HCL the same would be as follows; terranix writes it as JSON, which OpenTofu, the Terraform used here, reads too:

```hcl
# The same in Terraform HCL
resource "hcloud_server" "cinnabar" {
  name        = "cinnabar"
  server_type = "cx43"
  image       = "debian-12"
  location    = "fsn1"
}
```

### Why use terranix?

The benefits compound with complexity:
- **Type checking**: Nix catches configuration errors before terraform runs
- **Code reuse**: Define machine patterns once, instantiate them with parameters
- **Integration**: Infrastructure config lives alongside NixOS config in the same repo
- **Consistency**: Same language for infrastructure and system configuration

### Module structure

```bash
ls modules/terranix/
```

You'll see:
- `hetzner.nix` - Hetzner Cloud provider configuration
- `gcp.nix` - Google Cloud Platform configuration
- Related modules for credentials, DNS and the installation of NixOS

## Step 2: Provision infrastructure

Let's provision a machine.
We'll use an existing configuration to understand the flow.

Each `just terraform` command opens stored credentials, so put `with-root-key` in front of it.

### Check current state

First, see what infrastructure exists:

```bash
with-root-key just terraform state
```

It lists the resources that terraform manages, read from the encrypted state on `origin/main`.
If you haven't run terraform before, this may be empty or show only existing resources.

### Review the configuration

Look at a machine definition.
For cinnabar (Hetzner):

```bash
# View the terranix configuration
cat modules/terranix/hetzner.nix
```

Key elements:
- **Provider configuration**: Credentials, default settings
- **Server resources**: VM definitions with type, image, location
- **Access and names**: a deploy key made for OpenTofu, and a DNS record for each server
- **Installation**: NixOS, as soon as the server exists

### Plan the changes

Before applying, always plan:

```bash
with-root-key just terraform plan
```

Terraform shows what it will create, modify, or destroy, and keeps the plan for `apply`.
It plans what `origin/main` holds, not your working tree, so a change has to land first.
Review this carefully, especially for destroy operations.

### Apply infrastructure

For a new server, the apply also installs NixOS, which takes the machine's secrets.
So do [Step 4](#step-4-generate-secrets) first, bring the result to `main`, and run the apply in a checkout of `main`.

If the plan looks correct:

```bash
with-root-key just terraform apply
```

Terraform applies the saved plan without asking again, so it changes exactly what you reviewed.
It refuses if `main` moved since the plan.
This takes a few minutes for new VMs.

### Bring the new state to main

An apply leaves the encrypted state as a signed commit on a branch of its own, and names both.
Land that commit right away: `just terraform` refuses to run again until it is on `main`, because a run with the older state would create again what already exists.

## Step 3: Understand clan machine management

Clan orchestrates NixOS deployment across multiple machines.

### What clan manages

Clan provides:
- **Machine registry**: Defines which machines exist and how to reach them
- **Inventory system**: Assigns roles and services to machines
- **Secrets (vars)**: Generates and deploys machine-specific secrets
- **Deployment tooling**: Commands for install, update, and status

### Inventory structure

The clan inventory defines service instances:

```nix
# modules/clan/inventory/services/sshd.nix (shortened)
flake.clan.inventory.instances.sshd = {
  module = {
    name = "sshd";
    input = "clan-core";
  };
  roles.server.tags."nixos" = { };
  roles.client.tags."nixos" = { };
};
```

This declares:
- Every machine tagged `nixos` serves SSH with a host certificate
- The same machines trust the authority that signs these certificates
- No machine is named, so a new NixOS host takes both roles by its tag

### Machine configuration

Each NixOS machine has a configuration in `modules/machines/nixos/`:

```bash
ls modules/machines/nixos/
```

These configurations import deferred module composition modules just like darwin, but include NixOS-specific elements like systemd services and disko disk layouts.

## Step 4: Generate secrets

Before deploying, generate machine-specific secrets.

### What gets generated

Clan vars creates:
- SSH host keys (ed25519)
- The machine's key for the private network
- Any other service-specific credentials

These secrets are managed automatically by clan.

### Generate vars

```bash
clan vars generate <hostname>
```

In `platform/vanixiets` of `sciexp/orbifold`, add `--flake "path:$PWD"` and use a fresh clone ([why](/guides/secrets-management#where-this-flake-is-a-folder-of-a-larger-repository)).

### Verify generation

```bash
# View generated secrets
ls vars/per-machine/<hostname>/

# Show a public key
clan vars get <hostname> openssh/ssh.id_ed25519.pub
```

The public keys are safe to view.
Private keys are encrypted and only decrypted during deployment.

## Step 5: Deploy to NixOS

### First-time installation

Skip this for a cloud server: the apply in Step 2 installed it.
For any other machine, [Initial installation](/guides/host-onboarding#step-4-initial-installation-new-machines) has the command and its warning: it erases every disk of the machine.

### Subsequent updates

cinnabar, magnetite and pyrite take each signed [release](/development/operations/releasing/) by themselves.
To give one of them the current release at once, an administrator with a root key runs:

```bash
just host update-ask <hostname>
```

It builds the released configuration, shows what changes, and deploys it only after a `y`.

## Step 6: Verify the private network

The machines of the fleet reach each other over a private network, a tincr mesh.
A deployed machine is a member of it: its record in the host registry and its key among the clan vars are enough, and no other machine admits it.
The other members accept it once they run a commit that has its key ([Joining the private network](/guides/host-onboarding#joining-the-private-network)).

### Check the daemon on the deployed machine

SSH into the deployed machine:

```bash
ssh <hostname>.sciexp.internal
# Or
ssh root@<IP_ADDRESS>
```

Then look at the daemon and the members it reaches:

```bash
systemctl status tincr-vanixiets
sudo tinc -n vanixiets dump reachable nodes
```

### Verify connectivity

From the deployed machine, ping another member that is running:

```bash
ping magnetite.sciexp.internal
```

## Step 7: Configure user secrets (legacy sops-nix)

On servers as on Macs, people's own credentials live in the legacy sops tree.

### Secrets on NixOS

**Clan vars** hold the machine's secrets:
- Generated automatically
- Machine-scoped
- Deployed to `/run/secrets/`

**The legacy sops tree** holds a person's secrets:
- Written by hand
- User-scoped
- Deployed to `~/.config/sops-nix/secrets/`

### Setting up legacy sops-nix on NixOS

On a NixOS machine that clan manages, `hm-sops-bridge` delivers the home key from a bridge file encrypted to the machine, so nothing is placed by hand ([Secrets Management](/guides/secrets-management)).
On any other NixOS machine, generate a home key on that machine, as [Workstation age key](/guides/secrets-management#workstation-age-key) describes; never copy one from another machine and never derive one from an SSH key.

After setting up the key, your user's sops secrets will decrypt during home-manager activation.

This manual step applies only to users the host does not enroll in the NixOS-to-home-manager sops bridge.
On a host that declares `hm-sops-bridge.users.<user>`, system activation decrypts that user's age key to `/run/secrets/<id>-age-key`, owned by the user at mode `0400`, and points home-manager's `sops.age.keyFile` at it (`modules/system/hm-sops-bridge.nix`).
Do not set `sops.age.keyFile` in a user module on such a host: the bridge assigns that option at ordinary priority, so a second ordinary-priority definition is an evaluation conflict rather than an override.
Enrollment is per host and per user, and only users whose age private key is committed as a ciphertext under `secrets/bridge/` can be enrolled; see [Home manager onboarding](/guides/home-manager-onboarding/) for the user-side steps.

### Verify secrets

```bash
# Clan vars: System secrets
ls /run/secrets/

# Legacy sops-nix: User secrets (after home-manager activation)
ls ~/.config/sops-nix/secrets/
```

## Step 8: Multi-cloud patterns

Let's understand the multi-cloud strategy.

### Hetzner patterns

Hetzner provides cost-effective European hosting:

```nix
# modules/lib/cloud-machines.nix
hetzner.cinnabar = {
  enabled = true;
  serverType = "cx43";  # 8 vCPU, 16GB RAM
  location = "fsn1";    # Falkenstein, Germany
  image = "debian-12";
};
```

Use Hetzner for:
- Always-on infrastructure (the name servers of the private network)
- General-purpose workloads
- European data residency requirements

### GCP patterns

GCP provides access to GPUs and burst compute:

```nix
# modules/lib/cloud-machines.nix
gcp.galena = {
  enabled = false;  # Toggle pattern
  machineType = "e2-standard-8";  # 8 vCPU, 32GB RAM
  zone = "us-central1-b";
};
```

Use GCP for:
- GPU workloads (scheelite with Tesla T4)
- Burst compute capacity
- US-based infrastructure

### Cost management

The toggle pattern prevents surprise bills:

```bash
# Disable expensive resources when not needed
# In modules/lib/cloud-machines.nix, set: scheelite.enabled = false

# Land that change on main, then plan, review, and apply
with-root-key just terraform plan
with-root-key just terraform apply

# The server and its data are gone; its configuration stays
```

A plan includes removals, so read it before you apply it.

To re-enable:

```bash
# Set: scheelite.enabled = true, and land it on main
with-root-key just terraform plan
with-root-key just terraform apply
# A new server with the same configuration, NixOS included
```

## What you've learned

You've now deployed NixOS to cloud infrastructure.
Along the way, you learned:

- **Terranix** translates Nix to Terraform for infrastructure provisioning
- **Clan** orchestrates NixOS deployment with inventory-based service assignment
- **Secrets** on NixOS: clan vars for the machine's, the legacy sops tree for a person's
- **Multi-cloud** patterns for Hetzner (cost-effective) and GCP (burst/GPU)
- **Toggle patterns** manage costs by enabling/disabling resources

## Next steps

Now that you've deployed NixOS:

1. **Add more machines** by creating configurations in `modules/machines/nixos/` and terranix definitions

2. **Explore service patterns** by examining how SSH and users are assigned via inventory

3. **Review operational procedures** in the guides:
   - [Host Onboarding Guide](/guides/host-onboarding#nixos-host-onboarding-clan-managed) for detailed procedures
   - [Secrets Management Guide](/guides/secrets-management) for secret operations

4. **Understand the architecture** more deeply:
   - [Clan Integration](/concepts/clan-integration) for the full coordination model
   - [Deferred Module Composition](/concepts/deferred-module-composition) for module organization

## Troubleshooting

### Terraform fails to authenticate

The credentials do not come from environment variables: sops opens them from `sops/secrets/` with your root key.
Check that it can, without printing one:

```bash
with-root-key sops decrypt sops/secrets/hetzner-api-token/secret >/dev/null && echo ok
```

### clan machines install fails with SSH error

Verify SSH connectivity:

```bash
# Test basic SSH
ssh root@<IP_ADDRESS> echo "connection works"

# Check SSH key is offered
ssh -v root@<IP_ADDRESS> 2>&1 | grep "Offering"
```

Ensure:
- Your SSH key is on the target; a cloud server has only the deploy key kept in the OpenTofu state
- Root login is enabled on the fresh VM image
- Firewall allows SSH (port 22)

### Deployment times out

Check if the machine is reachable:

```bash
ping <IP_ADDRESS>
ssh root@<IP_ADDRESS>
```

### The machine is not in the private network

See [the host is not in the private network](/guides/host-onboarding#both-the-host-is-not-in-the-private-network) in the Host Onboarding Guide.

### Clan vars secrets not appearing

Ensure vars were generated:

```bash
# Check vars directory
ls vars/per-machine/<hostname>/

# Generate what is missing
clan vars generate <hostname>
```

Then merge the result and release it.

For more troubleshooting, see the [Host Onboarding Guide](/guides/host-onboarding#troubleshooting).
