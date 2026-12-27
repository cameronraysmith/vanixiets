---
description: vanixiets machine and user conventions, covering provisioning state, admin-username split, and where the authoritative fleet inventory lives.
---

## Machine configuration

Each cloud machine carries an `enabled` boolean in `modules/lib/cloud-machines.nix`, which `modules/terranix/` reads.
Setting it to `false` and running `nix run .#terraform`, which runs `tofu apply` on the configuration rendered from the current tree and asks for confirmation, removes the cloud resources while leaving the machine's full NixOS configuration, clan inventory entry, and disko layout in the repository.
A machine present in `machines/` is therefore not necessarily provisioned, and agents should not assume any machine is reachable or attempt remote operations against one.

From an agent session on a Mac, reach fleet services by their `*.vanixiets.internal` (tincr) names, not `*.zt`.
Local Network privacy on macOS refuses ZeroTier's Ethernet-like `feth` interface to a Nix-built client (the store's curl or python, for instance) whose responsible program, herdr for instance, holds no Local Network grant, failing in milliseconds with "No route to host".
The tincr tunnel interface is outside that privacy.

Two admin-username conventions coexist: older machines force the username `crs58`, and newer ones use `cameron` as a home-manager alias for the same account.
Modules that hardcode a username are following one convention or the other, and which one is a property of the machine.

The authoritative fleet inventory is the host registry, `modules/lib/hosts.nix`, one record per machine whose fields include its tags and description; the clan inventory (`modules/clan/inventory/machines.nix`) is computed from those records, and the authoritative user list is the set of directories under `modules/home/users/`.
A new service takes its hosts from `flake.fleet.hosts`, the host-user relations in `modules/lib/host-users.nix`, or a clan service role's member list; do not write a second machine list for it.
Before adding a host, person, class-wide setting, feature or fleet rule, follow `modules/README.md` §Where an addition goes.
