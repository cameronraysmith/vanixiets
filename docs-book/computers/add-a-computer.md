# Add a computer

This page is for a new server, or another computer with NixOS.
For a Mac, follow [Set up a new Mac](../set-up/set-up-a-new-mac.md), and use this page only for [the lists](#host-lists-to-update) and [the private network](#joining-the-private-network).

You need a root key for the secrets, and for a computer of your own a way to log in to it as `root`.
Work in the folder that has `flake.nix`, in [a fresh clone](../people/secrets-and-keys.md#in-a-fresh-clone), and first run `export CLAN_DIR="path:$PWD"`.

1. [Describe the computer](#describe-the-computer).
2. [Make its key and secrets](#generated-steps-in-order).
3. [Propose the change](../configuration/work-on-a-change.md), and have it merged.
4. [Rent the server](#rent-a-server), which also installs it, or [install a computer of your own](#install-a-computer-of-your-own).
5. [Release](../configuration/release-to-the-servers.md#release), so that the others accept it.
6. [Check it](#check-it).

## Describe the computer

A computer is described in two places:

- **its record** in `modules/lib/hosts.nix`: system, kind, memory, tags and a description;
- **what it takes**, in `modules/machines/nixos/<hostname>/default.nix`, a list of modules. Copy the one of a computer like it.

Who has an account there is in `modules/lib/host-users.nix`: see [A person on a server](../people/add-or-remove-a-person.md#a-person-on-a-server).

`stateVersion` is the version of NixOS with which the computer is first installed.
It never changes afterwards.
This prints the present one:

```bash
nix eval --raw .#nixosConfigurations.magnetite.config.system.nixos.release
```

### Host lists to update

Some lists name every computer.
A check fails until the new one stands there, and says which list it misses.

- `modules/lib/cloud-machines.nix`, for rented ones: provider, type and place. The type decides the price.
- `modules/lib/observability-hosts.nix`, for every computer: a row, with `collect = false` until the first deploy has gone well.
- `logins` in `modules/home/core/ssh.nix`, for every computer: the account with which you log in.
- `modules/checks/structure/flake-shape.nix`, for every computer: the name and its class.
- `modules/checks/machines.nix`, for every computer: `nixos-<hostname> = { class = "medium"; measured = false; };`, with `darwin-` for a Mac.
- `.sops.yaml`, for NixOS: the public half of the machine key, and its place in the rules.
- `modules/lib/secret-rotation/machines.nix`, for every computer: the same key, and the name in the list of stored keys.
- `modules/lib/darwin-host-keys.nix`, for Macs: the Mac's `/etc/ssh/ssh_host_ed25519_key.pub`, once its machine key is there.
- `modules/lib/commit-signing.nix`, `commitSigningLegacyMachines`, for Macs without a machine key: the name, until the key is there.
- `modules/lib/fleet-deployer.nix`, `excluded`, for Macs that take no releases: the name.

No check looks at these two: `updateHosts` in `pkgs/by-name/with-sops-identity/package.nix`, without which `just host update-ask` refuses the computer, and the table in `modules/lib/README.md`.

### Generated steps, in order

Nobody writes these by hand, and each needs the one before:

1. **The machine key and the secrets:**

   ```bash
   with-root-key --alone clan vars generate <hostname> --flake "path:$PWD"
   git add sops vars
   ```

   This makes the key of the computer, its SSH keys, its key for the private network, and the secrets of its services.
   The public half of the key is in `sops/machines/<hostname>/key.json`; write it into the two lists above.
   It is another key than the one of SSH, so never make it from that one.
2. **The files that the computer has to read**, such as the home keys of the people on it: with its key in `.sops.yaml`, run `just secrets update-all-keys` with a root key.
3. **The map of the computers:** `just docs topology-generate`.

## Rent a server

**Read the plan before you apply it.**
An apply costs money, and it can destroy a server.

```bash
with-root-key just terraform plan
with-root-key just terraform apply
```

Both read `main`, so the computer has to be merged before.
The apply creates the server, writes its address to DNS as `<hostname>.scientistexperience.net`, and installs NixOS on it.

Afterwards it leaves its new state as a commit on a branch, and names both.
Have that commit merged at once: `just terraform` refuses to run again before.

### Switch a server off and on

`enabled` in `modules/lib/cloud-machines.nix` says whether a server exists.

**`enabled = false` deletes the server at the next apply, with everything on its disk.**
A server at Hetzner is protected from that: an earlier apply first has to set its `delete_protection` and `rebuild_protection` to false.
Its description stays in the repository, and `enabled = true` makes a new and empty server from it.

If an apply cannot log in to the provider, see whether your root key opens the token:

```bash
with-root-key sops decrypt sops/secrets/hetzner-api-token/secret >/dev/null && echo ok
```

## Install a computer of your own

**This erases every disk of the computer at that address.**
Compare the name and the address before you answer with `y`.

```bash
with-root-key clan machines install <hostname> --target-host root@<address>
```

It partitions the disks, installs NixOS, brings the machine key and starts the private network.

If it fails, see whether `ssh root@<address> true` works, and whether `vars/per-machine/<hostname>/` has the secrets.

## Joining the private network

No command joins a computer.
Every computer whose machine key is in the repository is a member, and its address follows from its name.

But each member only talks to those whose key it has.
So cinnabar and magnetite need a release that has the new computer, because the others find each other through them, and they also answer the names `<hostname>.sciexp.internal`.
Every other computer reaches it after its own next release or activation.

If it does not answer:

```bash
sudo tinc -n vanixiets dump reachable nodes        # on both ends: whom does it reach?
journalctl -u tincr-vanixiets -n 50                # NixOS
sudo tail -n 50 /var/log/tincr-vanixiets.log       # Mac
```

The usual causes are that cinnabar or magnetite does not run that release yet, or that a firewall on the way blocks port 655, for TCP and UDP.
If the computer's `meshCrypto` was changed, both ends need a release with the change.

## Check it

```bash
ssh <user>@<hostname>.sciexp.internal
```

There:

```bash
systemctl --failed
ls /run/secrets/
systemctl status tincr-vanixiets home-manager-<user>
```

Then set `collect = true` in `modules/lib/observability-hosts.nix`, so that its measurements and alerts arrive.
From the next release on, [it takes releases by itself](../configuration/release-to-the-servers.md#enroll-a-server) once you enroll it.

If SSH warns that the key of the computer has changed right after an installation, restart its `sshd`, and remove the old key with `ssh-keygen -R <hostname>`.
Otherwise take the warning seriously: compare the key with the one in `vars/per-machine/<hostname>/openssh/`.
