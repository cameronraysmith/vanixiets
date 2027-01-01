---
title: Host Onboarding
sidebar:
  order: 4
---

This guide covers onboarding a new host to this infrastructure.
The workflow differs considerably between darwin (macOS) and NixOS platforms.

## Platform overview

| Platform | Hosts | Deployment command | Secrets |
|----------|-------|-------------------|---------|
| Darwin (nix-darwin) | stibnite, rosegold, argentum (blackphos: reserved name, no machine) | `just activate` | Clan vars (machine key installed with `clan vars upload`) + legacy sops tree |
| NixOS (clan-managed) | cinnabar, electrum, galena, scheelite, magnetite, pyrite | `clan machines update` | Clan vars + legacy sops tree |

Darwin hosts use nix-darwin with standalone builds.
NixOS hosts are managed by [clan](/concepts/clan-integration) which handles deployment, secrets generation, and multi-machine coordination.

## Architecture references

Before proceeding, understand the configuration patterns:
- [Deferred Module Composition](/concepts/deferred-module-composition) - Module organization (aspect-based, not host-based)
- [Clan Integration](/concepts/clan-integration) - Multi-machine coordination and secrets management

Configuration files live in `modules/machines/darwin/` and `modules/machines/nixos/`, not `configurations/`.

For detailed learning-oriented walkthroughs, see the [Darwin Deployment Tutorial](/tutorials/darwin-deployment/) for macOS or [NixOS Deployment Tutorial](/tutorials/nixos-deployment/) for servers.

## Adding a host to the configuration

A host is declared once, as its record `flake.fleet.hosts.<host>` in `modules/lib/hosts.nix`, and composed once, in `modules/machines/<class>/<host>/default.nix`.
Its people's accounts are attachments in `modules/lib/host-users.nix`.
Every other list that names hosts is one of three kinds, and the table says what each needs for a new host.

### Host lists to update

| List | Treatment | For a new host |
|------|-----------|----------------|
| clan inventory machines, with tags and description (`modules/clan/inventory/machines.nix`) | derived from the registry | nothing; tags and description are fields of the record |
| `machineAnchors` (`modules/checks/sops-correspondence.nix`) | derived from the registry's enrolled hosts | nothing |
| `modules/lib/cloud-machines.nix` | hand-written, checked | a row for a host tagged `cloud`; `checks.x86_64-linux.host-list-keys` fails on a host tagged `cloud` without a row, and on a row for a name no such host has |
| `modules/lib/observability-hosts.nix` | hand-written, checked | a row, with `collect = false` until the host's first watched deploy; `host-list-keys` fails until it exists |
| ssh `logins` (`modules/home/core/ssh.nix`, `flake.lib.sshLogins`) | hand-written, checked | the login used for the host; `host-list-keys` fails until it exists |
| the `structure-fleet` pin (`modules/checks/structure/flake-shape.nix`) | hand-written, checked | the host and its class; `checks.x86_64-linux.structure-fleet` fails until it is added |
| machine `testSizes` entries (`modules/checks/machines.nix`) | hand-written, checked | `nixos-<host> = { class = "medium"; measured = false; };` (or `darwin-<host>`): a check with fewer than three recorded runs is medium and unmeasured (`modules/checks/README.md`, "Conventions"), whatever class the existing hosts' measured entries give; `test-size-classes` fails naming a check with no entry |
| `.sops.yaml` | hand-written, checked | the machine's anchor and its place in the creation rules; `checks.x86_64-linux.sops-correspondence` fails until it matches `sops/machines/<host>/key.json` |
| `flake.lib.darwinHostKeys` (`modules/lib/darwin-host-keys.nix`) | hand-written, checked | for a Mac, its `/etc/ssh/ssh_host_ed25519_key.pub`, once its clan machine key is committed; `host-list-keys` fails on an enrolled darwin host without a key, and on a key for any other name |
| the evaluator table in `modules/lib/README.md` | left | a row; no check reads it |

Outside `modules/lib/hosts.nix` and the host's own directory, a new host's name is written by hand in 8 files.
Six are the files of these checked rows in the table above: cloud table, observability table, ssh logins, `structure-fleet`, `testSizes` and `.sops.yaml`.
The others are `modules/lib/host-users.nix`, when the host carries accounts, and the evaluator table in `modules/lib/README.md`, which is kept by convention only.
A Mac's name is also written in `flake.lib.darwinHostKeys`.

`host-list-keys` reports a missing or extra host as `"<list>": { "<host>": false }` in its diff, where `<list>` is `cloudMachines`, `observabilityHosts`, `sshLogins` or `darwinHostKeys`.

### Host record fields

- `tags`: the clan services select machines by `nixos` (sshd and tor) and `all` (emergency access), and `host-list-keys` reads `cloud`. The other tags, such as `darwin`, `hetzner`, `gcp`, `gpu`, `laptop`, `workstation`, `fleet` and `deployer-workstation`, select hosts on the command line. No tag decides who is in the private network (see [Joining the private network](#joining-the-private-network)).
- `description`: free text, the clan inventory machine's description.

### Generated steps, in order

No declaration produces these; each is done once, in this order, and a check fails until it is done.

1. **The machine key and vars.** `clan vars generate <host>` writes the machine's age key under `sops/machines/<host>/` and its vars under `vars/per-machine/<host>/`. Until the generated `openssh` public key is committed, the host-key obligation fails the host's machine check, naming the file to commit.
2. **The bridge files re-encrypted for the new recipient.** With the machine's anchor in `.sops.yaml`, re-encrypt each file under `secrets/` its rules now reach, among them the `secrets/bridge/<identity>-age-key.enc` file of every account bridged on the host (`sops updatekeys <file>`). `sops-correspondence` fails on a file whose recipients differ from its rule's anchors, and `hm-sops-bridge` fails the host's evaluation when its machine key is not a recipient of a bridged account's file.
3. **The topology files.** `just docs topology-generate` rewrites `packages/docs/diagrams/topology/`; `checks.x86_64-linux.fleet-topology-fresh` fails naming each stale file until they are committed.

A deploy target's machine key gets no `fleet-deployers` link: the fleet deployer deploys without uploading a key and reads no secret, and `sops-correspondence` fails on a secret that names its group or its key.

### Joining the private network

The private network is a tincr mesh, and its members come from the registry: every NixOS host and Mac whose machine key is committed under `sops/machines/<host>/` is a peer (`modules/clan/inventory/services/tincr.nix`).
Nothing has to be joined or approved by hand.
`clan vars generate <host>` makes the host's network key, its address follows from its name, and its deploy starts the daemon.

Every member carries a file with the public key of each other member, so a member accepts the new host only once it runs a commit that has the new host's key.
Deploy cinnabar and magnetite from that commit first: they have public addresses, which the others dial, and they answer the names `<host>.sciexp.internal`.
Each remaining member reaches the new host after its own next deploy.
A phone is no Nix host; `modules/clan/services/tincr/README.md` says how one joins by invitation.

### Server settings

- `serverType` (the Hetzner `serverType` or GCP `machineType` of its row in `modules/lib/cloud-machines.nix`) and `stateVersion` (in the record) are required and have no default, so a new host fails evaluation until both are written; a cloud row with neither type fails naming the host. A server type costs money and is chosen per host.
- `stateVersion` is the NixOS release of the locked nixpkgs when the host is first installed (`nix eval --raw .#nixosConfigurations.<existing-host>.config.system.nixos.release`), and it never changes afterwards.
- The boot mode is not chosen per host: it follows the server type, in `flake.modules.nixos.hetzner-cloud`. Shared-vCPU `cx*` types boot BIOS with GRUB; dedicated `ccx*` and ARM `cax*` types boot UEFI with systemd-boot. A host file that overrides the boot loader its type gives fails the host's machine check.

## Darwin host onboarding (macOS)

Use this for Apple Silicon Macs: stibnite, rosegold, argentum, and the next MacBook, which takes the reserved name blackphos.
That name still has the accounts of two of us; replace them in `modules/lib/host-users.nix` before you activate it.

### Prerequisites

Before starting, ensure you have:
- macOS with admin access
- Nix installed with flakes enabled (see Step 2)
- Git access to this repository
- Homebrew installed (the configuration installs graphical apps through it)

### Step 1: Clone the repository

```bash
cd ~/projects  # Or your preferred directory for repositories
git clone https://github.com/sciexp/vanixiets
cd vanixiets
```

### Step 2: Install Nix and enter the repository

```bash
bash scripts/bootstrap.sh
```

It leaves a Nix that is already there as it is.
Say yes when it offers direnv, which activates the development shell; where Nix was there before, `bash scripts/bootstrap.sh --with-direnv` installs direnv.
Open a new terminal in the repository afterwards:

```bash
direnv allow
```

The devshell provides all required tools (just, sops, age, gh).
First entry may take several minutes as Nix builds dependencies.

### Step 3: Verify host configuration exists

Check that a darwin configuration exists for this hostname:

```bash
ls modules/machines/darwin/
```

Expected: a directory named after the host, holding `default.nix` (e.g., `modules/machines/darwin/stibnite/default.nix`), and the host's record in `modules/lib/hosts.nix`.

If your host configuration doesn't exist, create one following the pattern in existing files.

### Step 4: Build validation

Test that the configuration builds before deploying:

```bash
# Replace <hostname> with your machine name
nix build .#darwinConfigurations.<hostname>.system

# Examples:
nix build .#darwinConfigurations.stibnite.system
nix build .#darwinConfigurations.blackphos.system
```

This builds the configuration without applying it.
If this succeeds, deployment should work.

### Step 5: Install the machine key (hosts with clan vars)

If the repository holds a machine key for this host (`sops/secrets/<hostname>-age.key` exists), install it before the first activation ([Installing a darwin host's machine key](/guides/secrets-management#installing-a-darwin-hosts-machine-key)).
On stibnite, whose machine key only the root keys and the recovery key read, install it with a root key, in a checkout of this repository:

```bash
dir=$(mktemp -d)
with-root-key clan vars upload stibnite --directory "$dir"
sudo install -d -m 700 -o root -g wheel /var/lib/sops-nix
sudo install -m 600 -o root -g wheel "$dir/key.txt" /var/lib/sops-nix/key.txt
rm -rf "$dir"
```

`clan vars upload stibnite` without `--directory` logs in over SSH to stibnite's mesh address, which stibnite cannot reach from itself, and `with-root-key` refuses it.
For argentum and rosegold, the hand deploy `just host update-ask <host>` uploads the key before it activates; it needs a root key too, and the fleet deployer uploads no key.

Either way `/var/lib/sops-nix/key.txt` is written, which sops-nix needs to install the host's clan vars.
A local activation never writes it, and `just activate` refuses to run while it is missing or differs from `sops/machines/<hostname>/key.json`, printing the command for that host.
A new host gets its machine key the first time `clan vars generate <hostname>` runs.

### Step 6: Deploy configuration

Before the first time, read [what activation changes](/guides/getting-started#before-the-first-activation): it also uninstalls Homebrew programs that are not in the configuration.
Then apply the nix-darwin configuration:

```bash
just host darwin <hostname>

# On the host itself, the hostname is detected:
just activate
```

On first run, you may be prompted to:
- Accept flake configuration trust prompts (answer `y` to all)
- Enter your password for sudo operations
- Accept Xcode license (run `sudo xcodebuild -license accept` if needed)

After deployment:
- System packages installed
- nix-darwin system profile active
- Home-manager configurations applied
- Shell and environment configured

### Step 7: Set up your workstation age key (legacy sops tree)

Your home-manager secrets (`secrets/home-manager/users/<user>/secrets.yaml`) decrypt with your home key in `~/.config/sops/age/keys.txt`.
That key is generated with `age-keygen -pq` in your account on this workstation and stays there: each workstation's home has its own key, never copied and never derived from an SSH key; follow [Workstation age key](/guides/secrets-management#workstation-age-key).

A new user's public key is recorded in `flake.secretRotation.readerKeys` (`modules/lib/secret-rotation/`) and added to `.sops.yaml` as an anchor named after that entry, with a rule for that user's home secrets (see the [Secrets Setup Tutorial](/tutorials/secrets-setup)):

```yaml
keys:
  - &yourname-home-thishost age1pq1...   # the recipient readerKeys.yourname-home-thishost records

creation_rules:
  - path_regex: secrets/home-manager/users/yourname/.*\.yaml$
    key_groups:
      - age:
        - *root-stibnite-32720546
        - *root-pyrite-32720759
        - *recovery
        - *yourname-home-thishost
```

Then run `just secrets update-all-keys`, with a root key or the recovery key in reach, and `nix build .#checks.x86_64-linux.sops-correspondence`.

#### Verify secrets decrypt

```bash
sops -d secrets/home-manager/users/<user>/secrets.yaml >/dev/null && echo ok
```

If decryption fails, verify:
- `age-keygen -y ~/.config/sops/age/keys.txt` lists the public key `.sops.yaml` names for you
- the file's recipients include it (`yq '.sops.age[].recipient' <file>`); if not, run `just secrets update-all-keys`

### Step 8: Verify deployment

Check that everything is working:

```bash
# System packages available
which git gh just rg fd bat

# Home-manager active
echo $HOME_MANAGER_GENERATION

# Shell configured correctly
echo $SHELL

# Secrets accessible (if configured)
ls ~/.config/sops-nix/secrets/
```

The deploy also made the Mac a member of the private network.
Check it once cinnabar and magnetite run a commit that has this Mac's key ([Joining the private network](#joining-the-private-network)):

```bash
# The members this Mac reaches
sudo tinc -n vanixiets dump reachable nodes

# The names have IPv6 addresses only, so use ping6 on a Mac
ping6 -c 3 cinnabar.sciexp.internal
```

### Finder and the Nix store volume

Once Finder has shown a symlink into `/nix/store` (a `result` link, a linked configuration file), it relists the whole store on every store change, and a build, substitution or garbage collection keeps it at up to one CPU core.
The option `vanixiets.nixStoreFsevents.ignore` (`modules/darwin/nix-store-fseventsd.nix`) makes activation create `/nix/.fseventsd/ignore`, a marker that stops fseventsd from delivering events on the Nix store volume, and remove `/nix/.fseventsd/no_log`, which fseventsd checks first and which leaves events delivered.
It is on by default and comes from the darwin base, so every Mac takes it with nothing in its host file.
fseventsd reads the marker when the volume is mounted, so on each Mac it takes effect at the first restart that follows the activation.
The marker is undocumented by Apple: a macOS update could stop honouring it or change its meaning, so run `nix-store-fseventsd status --probe` after one.

Check it:

```bash
# 0: in effect; 3: made since the last restart, restart to apply;
# 1: absent or shadowed by no_log; 4: /nix is not its own volume
nix-store-fseventsd status

# Adds one small store path and watches for its FSEvents event:
# 0: no event reached the watcher; 1: one did; 2: could not judge
nix-store-fseventsd status --probe
```

In Activity Monitor, watch Finder's CPU while Nix builds; fseventsd itself is not the process that burns the core.

What it costs: no FSEvents watcher sees changes under `/nix`, Finder windows and tools such as `fswatch` or `watchexec` on their FSEvents backend included; kqueue and polling watchers are unaffected.
To turn it off on one host, set `vanixiets.nixStoreFsevents.ignore = false;` in that host's file, activate and restart: activation removes the marker, and with the option off it writes nothing on a Mac that has no marker.
Removing the module alone leaves the marker in place.

What it does not cure:
- Finder relisting another large directory it has shown, which is not on the Nix store volume;
- Nix build directories under `/private/tmp`, which are on the system's data volume;
- fseventsd problems of its own, such as a runaway in memory.

### Darwin onboarding complete

Your darwin host is now:
- Running nix-darwin with your configuration
- A member of the private network
- Using clan vars for machine secrets and sops-nix for user secrets

For updates, run:

```bash
just activate
```

---

## NixOS host onboarding (clan-managed)

Use this for NixOS servers: cinnabar, electrum, galena, scheelite.

NixOS hosts are managed by [clan](/concepts/clan-integration), which provides:
- Unified deployment commands
- Automatic secrets generation (clan vars)
- Multi-machine service coordination
- The private network, a tincr mesh

### Prerequisites

Before starting, ensure you have:
- SSH access to deploy machine (or physical access for initial install)
- A root key or the recovery key, for encrypting secrets to the new host; no account's own key reads every file
- Cloud provider credentials (for new VMs):
  - Hetzner: API token
  - GCP: Service account JSON

### Step 1: Provision infrastructure (new VMs only)

For cloud VMs, provision the infrastructure first using terranix:

```bash
# Provision Hetzner or GCP infrastructure, once its definition is on main
just terraform plan
just terraform apply

# This creates the VM and outputs the IP address
```

For Hetzner VMs (cinnabar, electrum):
- Creates VPS with specified server type
- Configures networking and SSH keys
- Outputs IP address for deployment

For GCP VMs (galena, scheelite):
- Creates compute instance
- Configures firewall and SSH
- Outputs external IP

Skip this step if deploying to existing infrastructure.

### Step 2: Verify clan machine configuration

Check that the machine is registered in clan:

```bash
# List all registered machines
clan machines list

# Verify specific machine configuration exists
ls modules/machines/nixos/<hostname>/default.nix
```

Each machine's configuration is `modules/machines/nixos/<hostname>/default.nix`, and its record (system, class, inventory tags) is in `modules/lib/hosts.nix`; `modules/clan/machines.nix` derives the clan machines from those records.

### Step 3: Generate secrets (clan vars)

Clan vars handles system-level secrets automatically:

```bash
# Generate secrets for the machine
clan vars generate <hostname>

# Examples:
clan vars generate cinnabar
clan vars generate galena
```

This generates:
- SSH host keys
- The key of the private network
- Other machine-specific secrets

Generated secrets are stored encrypted with age.
The machine's own are in `vars/per-machine/<hostname>/`, and those of a generator marked as shared, such as the certificate authority `otel-ca`, are in `vars/shared/`.

#### Machine age keys (critical distinction)

**Machine age keys are NOT derived from SSH host keys.**
Understanding this distinction prevents a common configuration mistake.

**Two separate key types**:
- **SSH host keys**: `/etc/ssh/ssh_host_ed25519_key.pub` - Used for SSH connection authentication
- **sops-nix age keys**: `/var/lib/sops-nix/key.txt` - Used for decrypting clan vars secrets

**Common mistake to avoid**:
```bash
# WRONG: This gets SSH host key, not the sops-nix age key
ssh-keyscan -t ed25519 <machine-ip> | ssh-to-age
```

This extracts the SSH host key and converts it to age format, but the machine's actual age private key at `/var/lib/sops-nix/key.txt` is different.

**Correct method**:
```bash
# CORRECT: Extract from deployed machine's sops-nix age key
ssh root@<machine> 'cat /var/lib/sops-nix/key.txt | age-keygen -y'
```

**Why this matters**: If you register the SSH host key as the machine's age key in the repository, clan vars encrypted with that key cannot be decrypted on the machine.
The machine has a different age private key at `/var/lib/sops-nix/key.txt`, so decryption will fail with "Error getting data key: 0 successful groups required, got 0".

### Step 4: Initial installation (new machines)

For fresh machines (bare metal or new VMs):

```bash
# Install NixOS via clan
clan machines install <hostname> --target-host root@<ip>

# Examples:
clan machines install cinnabar --target-host root@49.13.68.78
clan machines install galena --target-host root@34.82.xxx.xxx
```

This:
- Partitions disks (if using disko)
- Installs NixOS with your configuration
- Deploys clan vars secrets to `/run/secrets/`
- Starts the daemon of the private network ([Joining the private network](#joining-the-private-network))

### Step 5: Update existing machines

For machines already running NixOS:

```bash
# Update configuration
clan machines update <hostname>

# Examples:
clan machines update cinnabar
clan machines update electrum
```

This:
- Rebuilds and deploys NixOS configuration
- Updates secrets if changed
- Restarts affected services

### Step 6: Confirm user secret key delivery

User-level secrets (API keys, tokens) live in the legacy sops tree, but a clan-managed NixOS host needs no hand-provisioned `~/.config/sops/age/keys.txt`.
The `hm-sops-bridge` module decrypts `secrets/bridge/<id>-age-key.enc` with the machine's clan age key during system activation, writes it to `/run/secrets/<id>-age-key` owned by the user with mode `0400`, and points that user's home-manager `sops.age.keyFile` at it, overriding the XDG default set by `base-sops`.

Enrolling a user on this host therefore means three declarations rather than a manual key copy:
- `flake.users.<user>.meta.sopsAgeKeyId` is set in `modules/home/users/<user>/meta.nix`
- the user is attached to the host in `modules/lib/host-users.nix` (`flake.fleet.hosts.<host>.users.<user> = { };`), whose `sopsBridge` defaults to true on NixOS; the `home-manager-integration` aspect then enrolls the user in `hm-sops-bridge` and builds the home
- `secrets/bridge/<id>-age-key.enc` exists and is encrypted to this machine's age key (add the machine's anchor to the `secrets/bridge/` rule and run `just secrets update-all-keys`; the host's evaluation fails until it is)

Verify on the host after deployment:

```bash
ls -l /run/secrets/<id>-age-key
systemctl status home-manager-<user>.service
```

Encrypting new secrets for a user is still an operator task performed from a workstation holding its own age key.
See [Legacy sops tree](#legacy-sops-tree-user-secrets) below for details.

### Step 7: Verify the private network

The deploy made the host a member of the private network.
Check it once cinnabar and magnetite run a commit that has this host's key ([Joining the private network](#joining-the-private-network)):

```bash
# SSH to the host over the private network
ssh cameron@<hostname>.sciexp.internal

# The daemon, and the members it reaches
systemctl status tincr-vanixiets
sudo tinc -n vanixiets dump reachable nodes
```

### Step 8: Verify deployment

On the deployed machine:

```bash
# System packages
which git gh just

# Secrets available
ls /run/secrets/

# Private network up
ping -c 3 cinnabar.sciexp.internal

# Home-manager (if configured)
echo $HOME_MANAGER_GENERATION
```

### NixOS onboarding complete

Your NixOS host is now:
- Running clan-managed NixOS configuration
- Using clan vars for system secrets
- A member of the private network

For updates, run:

```bash
clan machines update <hostname>
```

---

## Machine maintenance operations

After initial onboarding, you may need to manage machine age keys and re-encrypt secrets.
This section covers critical maintenance operations that preserve existing secret values while updating encryption.

### Re-encrypting vars after key changes

Understand when to use `clan vars fix` versus `clan vars generate`:

| Command | Purpose | Effect |
|---------|---------|--------|
| `clan vars generate <machine>` | Initial generation or regeneration | Creates NEW secret values |
| `clan vars fix <machine>` | Re-encryption only | Preserves existing values, updates encryption keys |

**When to use each**:
- Use `generate` for: New machines, intentional secret rotation
- Use `fix` for: Correcting registered age key, adding machines to shared vars

**Example workflow**: After correcting a machine's registered age key:
```bash
# Update the registered key in the repository
clan secrets machines add <machine> --age-key "age1..."

# Re-encrypt existing vars with the new key (preserves values)
clan vars fix <machine>

# Deploy the updated configuration
clan machines update <machine>
```

### Verifying age key correspondence

Before troubleshooting decryption issues, verify the registered key matches the deployed key:

```bash
# Get registered key from repository
registered=$(jq -r '.[0].publickey' sops/machines/<machine>/key.json)

# Get actual key from deployed machine
actual=$(ssh root@<machine> 'cat /var/lib/sops-nix/key.txt | age-keygen -y')

# Compare
if [ "$registered" = "$actual" ]; then
  echo "Keys match - decryption should work"
else
  echo "MISMATCH - run: clan secrets machines add <machine> --age-key \"$actual\""
  echo "Then: clan vars fix <machine>"
fi
```

This verification script shows exactly which key is wrong and how to fix it.

### Troubleshooting machine secrets

Common issues when working with machine age keys and clan vars:

**"Error getting data key: 0 successful groups required, got 0"**

This error means the machine cannot decrypt vars because the registered age key doesn't match the actual key on the machine.

Diagnosis:
```bash
# Check which key is registered
jq -r '.[0].publickey' sops/machines/<machine>/key.json

# Check which key the machine actually has
ssh root@<machine> 'cat /var/lib/sops-nix/key.txt | age-keygen -y'
```

Solution:
```bash
# Extract the correct key from the machine
actual_key=$(ssh root@<machine> 'cat /var/lib/sops-nix/key.txt | age-keygen -y')

# Update the registered key
clan secrets machines add <machine> --age-key "$actual_key"

# Re-encrypt vars (preserves values)
clan vars fix <machine>

# Deploy
clan machines update <machine>
```

**"WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED"**

This warning appears when clan vars deploys a new SSH host key but the SSH daemon hasn't restarted yet.

Cause: The vars deployment updated `/etc/ssh/ssh_host_ed25519_key`, but sshd is still using the old key in memory.

Solution:
```bash
# Restart SSH daemon on the machine
ssh root@<machine> 'systemctl restart sshd'

# Or reboot the machine
ssh root@<machine> 'reboot'

# Update your known_hosts
ssh-keygen -R <machine-hostname>
ssh-keygen -R <machine-ip>
```

After the SSH daemon restarts with the new key, SSH connections will work normally.

---

## Secrets management

Secrets live in two sops trees; the root keys and the recovery key read every file of both.
See the [Secrets Management Guide](/guides/secrets-management) for procedures and [Clan Integration](/concepts/clan-integration#secrets-management) for how clan fits in.

### Clan vars (machine secrets)

**Purpose**: Machine-specific, generated secrets

**Contents**:
- SSH host keys
- Keys of the private network
- LUKS/ZFS encryption passphrases
- Service credentials and certificates

**Generation**:
```bash
clan vars generate <machine>
```

**Deployment**: `clan machines install` or `clan machines update` on NixOS; on darwin, `clan vars upload <host>` installs the machine key once and `just activate` installs the vars

**Location on target**: `/run/secrets/`

**Platforms**: NixOS and darwin

### Legacy sops tree (user secrets)

**Purpose**: User-specific, hand-written secrets

**Contents**:
- GitHub tokens and API keys
- Git signing keys
- Personal credentials
- MCP server secrets

**Setup**: generate your home age key on the host ([Workstation age key](/guides/secrets-management#workstation-age-key)), then edit your file:
```bash
sops secrets/home-manager/users/<username>/secrets.yaml
```

**Configuration**: Home-manager sops module (`sops.defaultSopsFile` in `modules/home/users/<username>/default.nix`)

**Location on target**: `~/.config/sops-nix/secrets/`

**Platforms**: All (darwin and NixOS), with the home key provisioned differently per platform: generated in the account into the XDG path on darwin, and delivered by `hm-sops-bridge` from `/run/secrets/<id>-age-key` on NixOS.

### Platform secret comparison

| Aspect | Darwin | NixOS |
|--------|--------|-------|
| Clan vars | `clan vars generate`; machine key via `clan vars upload`; `/run/secrets/` | `clan vars generate`, `/run/secrets/` |
| User secrets | Personal key at XDG path + home-manager | Personal key bridged by `hm-sops-bridge` + home-manager |
| SSH host keys | macOS-managed, pinned in `flake.lib.darwinHostKeys` | Clan vars generated |
| Private network key | Clan vars generated | Clan vars generated |

---

## Deferred module structure

Host configurations follow the [deferred module composition pattern](/concepts/deferred-module-composition):

```
modules/
├── machines/
│   ├── darwin/
│   │   ├── stibnite.nix      # stibnite-specific config
│   │   ├── blackphos.nix     # blackphos-specific config
│   │   ├── rosegold.nix      # rosegold-specific config
│   │   └── argentum.nix      # argentum-specific config
│   └── nixos/
│       ├── cinnabar.nix      # cinnabar-specific config
│       ├── electrum.nix      # electrum-specific config
│       ├── galena.nix        # galena-specific config
│       └── scheelite.nix     # scheelite-specific config
├── darwin/                    # Shared darwin modules (all hosts)
├── nixos/                     # Shared nixos modules (all hosts)
└── home/                      # Shared home-manager modules (all users)
```

Machine-specific files contain only truly unique settings.
Shared features are defined in aspect-based modules (`darwin/`, `nixos/`, `home/`).

---

## Clan inventory integration

Each host's record in `modules/lib/hosts.nix` is the source of its clan machine: `modules/clan/machines.nix` builds `flake.clan.machines.<host>` from the record's `system` and imports `modules/machines/<class>/<host>/default.nix`, and `modules/clan/inventory/machines.nix` builds the inventory machine from the record's tags and description; neither file names a host.

Service instances assign machines to roles, by name or, as here, by the tags of those records:

```nix
# modules/clan/inventory/services/sshd.nix (shortened)
flake.clan.inventory.instances.sshd = {
  roles.server.tags."nixos" = { };
  roles.client.tags."nixos" = { };
};
```

These role assignments enable coordinated multi-machine deployments and service discovery.

---

## Troubleshooting

### Darwin: activation fails

**Symptom**: `just activate` fails with build errors, or stops with "Machine key check failed"

**Diagnosis**:
```bash
# Verify configuration builds
nix build .#darwinConfigurations.<hostname>.system --show-trace
```

**Common causes**:
- Machine key missing or stale: install it as [Step 5](#step-5-install-the-machine-key-hosts-with-clan-vars) says; the activation prints the command for the host
- Missing Xcode CLT: `xcode-select --install`
- Flake not trusted: Answer `y` to trust prompts
- Nix store corruption: `sudo nix-store --verify --repair`

### Darwin: Secrets not decrypting

**Symptom**: `sops -d` fails with "no key could be found" or "could not decrypt data key"

**Diagnosis**:
```bash
# Your public keys
age-keygen -y ~/.config/sops/age/keys.txt

# The file's recipients
yq '.sops.age[].recipient' secrets/home-manager/users/<username>/secrets.yaml
```

**Solution**: generate your key if it is missing ([Workstation age key](/guides/secrets-management#workstation-age-key)); if your anchor is in `.sops.yaml` but not among the file's recipients, run `just secrets update-all-keys` with a root key or the recovery key.

### NixOS: clan machines install fails

**Symptom**: Installation fails or hangs

**Diagnosis**:
```bash
# Verify SSH access
ssh root@<ip> 'echo ok'

# Check clan vars generated
ls vars/per-machine/<hostname>/
```

**Common causes**:
- SSH key not authorized on target
- Vars not generated: Run `clan vars generate <hostname>` first
- Network issues: Check firewall allows SSH

### Both: the host is not in the private network

**Symptom**: `<hostname>.sciexp.internal` does not answer, or the host is missing from another member's list of reachable nodes

**Diagnosis**:
```bash
# On the host, and again on cinnabar: which members does it reach?
sudo tinc -n vanixiets dump reachable nodes

# The daemon's log, on NixOS
journalctl -u tincr-vanixiets -n 50

# The daemon's log, on a Mac
sudo tail -n 50 /var/log/tincr-vanixiets.log
```

**Common causes**:
- cinnabar or magnetite does not run a commit with the host's key yet: deploy them
- The two ends run commits with different `meshCrypto` for one of them: deploy both from the same commit
- A firewall on the way blocks TCP and UDP 655 to cinnabar and magnetite

### Both: Flake trust prompts

**Symptom**: Repeated prompts about substituters and trusted-public-keys

**Solution**: Answer `y` to all four prompts (allow + permanently trust for both settings).
This is a one-time setup per machine.

---

## Success criteria

A successful darwin onboarding:
- [ ] Nix installed with flakes enabled
- [ ] Machine key installed ([Step 5](#step-5-install-the-machine-key-hosts-with-clan-vars)) if the host has one
- [ ] `just activate` completes without errors
- [ ] Home age key at `~/.config/sops/age/keys.txt`, generated in the account on this host
- [ ] `ping6 cinnabar.sciexp.internal` answers
- [ ] Secrets decrypting via sops-nix

A successful NixOS onboarding:
- [ ] `clan machines install` completes without errors
- [ ] Clan vars secrets at `/run/secrets/`
- [ ] cinnabar's list of reachable nodes names the host
- [ ] SSH access via `.sciexp.internal` hostname

---

## See also

- [Deferred Module Composition](/concepts/deferred-module-composition) - Module organization pattern
- [Clan Integration](/concepts/clan-integration) - Multi-machine coordination
- [Getting Started](/guides/getting-started/) - Initial repository setup
- [User Onboarding](/guides/home-manager-onboarding/) - Standalone home-manager for non-admin users
