# Remote builders

Remote builders are one Clan service, `nix-builders` (`clan/services/nix-builders/`, instance in `clan/inventory/services/nix-builders.nix`).
A change takes effect only after both the dispatcher and the builder are activated.
Paths in this file are relative to `modules/`.

## Builders

A `builder` machine runs `nix-grpc-daemon` from nix-grpc-store on TCP 50051 in front of its nix-daemon, reachable over ZeroTier only.
NixOS opens the port on the `zt+` interfaces; Darwin, which has no per-interface firewall, binds the daemon to its ZeroTier address.

A NixOS builder runs `nix-sandbox-reaper` (`nixos/nix-sandbox-reaper.nix`), which removes the build directories a reset or a killed worker leaves behind, at boot and every 10 minutes.

launchd orders no job after another.
A Darwin builder's job therefore runs `/bin/wait4path` on the store, then polls once a second, for at most 60 seconds.
It polls for each daemon argument that is one of the machine's sops secrets or templates (its TLS key).

Only then does it exec the daemon, rather than failing once at boot before sops-install-secrets has written the key.
`/bin/wait4path` re-checks only when the mount table changes, so it is right for the store volume and can wait forever for a file.
A key that never appears costs the 60 seconds, after which the daemon fails and is relaunched as before (`flake.lib.launchdSecretPoll`).

The daemon requires a client certificate signed by the instance CA and grants the `trusted` role to each dispatcher's certificate CN.
`trustClients` makes its proxy user a Nix trusted user, so builds can import the unsigned paths a dispatcher sends.
The CA is the shared `nix-grpc-ca` clan var, whose private key is never deployed.
Every machine of the service has a `nix-grpc-cert` var signed by it, named by machine name and, on builders, by ZeroTier address.

## Dispatchers, and which work goes where

The drawing shows which machine sends which work to which other one.

```mermaid
flowchart LR
  S[Stibnite] -->|x86_64-linux| M[Magnetite]
  S -->|x86_64-linux, and all that needs kvm| P[Pyrite]
  M -->|aarch64-darwin| S
  P -->|x86_64-linux| M
  P -->|aarch64-darwin| S
```

A `dispatcher` machine loads the `grpc://` store plugin and gets a `nix.buildMachines` entry, `grpc://[<zerotier address>]:50051` with the CA and its own certificate, for every builder it does not exclude.
Its plugin set also carries a build for the nix that `clan` wraps, from clan-core's own nixpkgs.
The plugin loads only into the libnixstore version it was built for, and `clan` runs from a different nixpkgs than the system.

- Stibnite dispatches x86_64-linux work to Magnetite and Pyrite, and Pyrite's entry is the only one advertising `kvm` for x86_64-linux.
- Magnetite dispatches aarch64-darwin work, nixbot's required darwin checks included, to Stibnite only, and excludes Pyrite.
- Pyrite dispatches x86_64-linux work to Magnetite and aarch64-darwin work to Stibnite, and builds what it can itself when neither is reachable.
- Rosegold and Argentum stay excluded from Magnetite until the binary cache holds nixbot's darwin outputs; deleting a name from Magnetite's `exclude` and redeploying Magnetite re-admits that machine, whose builder side is already in place.

## Laptops as builders, and an unreachable builder

The Darwin builders are laptops and serve builds opportunistically, on battery or AC; their nix-daemon runs at `Background` QoS with low-priority I/O so a dispatched build yields to the owner's work.
Unreachability is therefore ordinary, and nix 2.35 handles it in two ways:
- A build the caller or another builder can perform continues.
  The build hook logs `cannot build on '<store uri>'`, marks that machine disabled for the rest of its lifetime, and reconsiders the remaining machines or falls back to a local build.
- A build no remaining machine can perform fails outright, as an x86_64-linux build requiring `kvm` does while Pyrite is offline.
  It reports `missing system features` with `Required features: {kvm}` and never degrades into an unaccelerated or emulated build.

That second case is intended: vmTests are opt-in and outside PR gating, so an offline laptop costs a manual re-run rather than a red pull request.
Every builder URI sets `connect-timeout=5`, so a sleeping or off-network laptop is declared unreachable in seconds instead of after the plugin's default 30.
Once a builder has answered, the plugin rides out a dropped connection for its default `restart-grace` of 120 seconds before failing the build.

## The Linux builder on stibnite

`darwin/linux-builder.nix` gives stibnite an aarch64-linux builder: nixpkgs' `linux-builder-vz`, a NixOS VM on Apple's Virtualization framework.
It builds what the NixOS tests that run on the Mac itself need, `vmTests.aarch64-darwin.*`, whose guests are aarch64-linux; the tests run under QEMU on macOS, not in the builder.

- When it runs: on demand, neither at boot nor kept alive.
  Only a small listener runs from boot, a launchd daemon on `127.0.0.1:31022`; the VM boots when a build on stibnite needs aarch64-linux and powers off 5 minutes after the last one.
- Who can start it: any build on stibnite that needs aarch64-linux, by any account there, so every agent session too.
- What cannot start it: no schedule, check or dispatcher does, nor starts a test.
  Magnetite and Pyrite know stibnite for `aarch64-darwin` alone and without `nixos-test`, which every such test requires; `nix-builders-wiring` pins both, and `aarch64-linux` stays out of the registry and of `flake.lib.gatedSystems`.
  Both servers are trusted to use stibnite's nix-daemon.
- Start a test: `nix build -L .#vmTests.aarch64-darwin.<name>` on stibnite.
- Cost: up to 8 GiB of memory and 6 cores while the VM is on, none after.
  Its disk, `/var/lib/linux-builder/nixos.qcow2`, grows to at most 40 GiB and stays when the VM is off; do not count on macOS getting back what the guest deletes.
  Beside it lies the guest's system, about 1 GiB.
  To get the disk back, turn the builder off as below, delete that file and turn it on again, which makes an empty one.
  The builder's 4 jobs come on top of the 16 that CI may run on stibnite, and share its processors with them while the VM is on.
  Time Machine does not exclude the directory, so a backup copies the disk.
  To exclude it, after the first start: `sudo tmutil addexclusion /private/var/lib/linux-builder`.
- What runs as root: the listener and the VM's monitor `vzvm`, as nix-darwin's module has it.
- Who can reach it: no other machine; the port is on loopback, and the guest's own network is a NAT inside stibnite, shared only with other VMs there.
  Logging in needs `/etc/nix/builder_ed25519`, made on stibnite at the first start and readable by root alone.
  The guest's own host key is public in nixpkgs, so it proves nothing about who answers on the port.
- What it leaves alone: the store cleanup at 03:15 (`harmonia-gc`) deletes nothing the builder needs and does not wake it; the guest's store is its own.
- Logs: `/var/log/linux-builder.log` for the daemon, `/usr/bin/log show --last 10m --predicate 'subsystem == "systems.applicative.vzvm"'` for the VM.
- Turn it off until the next boot: `sudo launchctl bootout system/org.nixos.linux-builder`.
  On again: `sudo launchctl bootstrap system /Library/LaunchDaemons/org.nixos.linux-builder.plist`.
- Turn it off permanently: remove `linux-builder` from the imports in `machines/darwin/stibnite/default.nix` and activate, which also deletes `/var/lib/linux-builder`.
  `/etc/nix/builder_ed25519`, its `.pub` and the log stay and can be deleted by hand.

The guest is nixpkgs' published one, unchanged, because no machine of the fleet, nixbot included, can build an aarch64-linux system, and nixbot builds stibnite's configuration.
It comes from the `nixpkgs-linux-builder` input, one release of `nixpkgs-unstable`, a channel published only once this builder is built, so `cache.nixos.org` has the guest; the fleet's own nixpkgs channel does not wait for it.
The input is pinned to that release, because every move makes stibnite's next activation fetch about 1 GiB, and it gets no updates, security fixes included, until someone moves it:

```sh
curl -sIL https://channels.nixos.org/nixpkgs-unstable | grep -i '^location'  # the current release
# put its URL, followed by /nixexprs.tar.xz, into flake.nix, then:
nix flake lock
nix path-info --store https://cache.nixos.org "$(nix eval --raw .#darwinConfigurations.stibnite.config.nix.linux-builder.package.nixosConfig.system.build.toplevel)"
```

The last command prints the guest's path when it is published and `is not valid` when it is not.
Move the pin when a weekly nixpkgs update brings a security fix in Nix, the kernel or OpenSSH, and otherwise once a quarter.
That is enough only while the builder builds nothing but what stibnite itself evaluates from sources we trust.
Before the builder is offered to CI, to another person or for a foreign flake, the input has to return to the moving channel and its weekly updates.
An unpublished guest shows on the pull request as a red `nixbot/nix-build`, whose failure in `darwin-stibnite` names an aarch64-linux derivation; take another release then.

Settings on the host's side (cores, memory, disk size, port, idle timeout, `vz.package`, `additionalPaths`) leave the guest as it is; its services, networking and `nix.settings` do not.

macOS gives such a guest the Mac's bridge address as its DNS server, where `mDNSResponder` should answer from the wildcard address on port 53, and that bind fails while dnscrypt-proxy holds `127.0.0.1:53`.
The guest therefore runs its own dnscrypt-proxy with stibnite's DNS servers, handed over at each boot as systemd credentials on the kernel command line (`systemd-debug-generator(8)`).
After the first boot, `sudo ssh -o StrictHostKeyChecking=accept-new linux-builder 'cat /etc/resolv.conf; getent hosts cache.nixos.org'` shows whether that DNS works: `nameserver 127.0.0.1` and an address.
When it does not, the login still works, but a build that downloads something fails because it cannot resolve a name.

`checks.<system>.nix-builders-wiring` pins:
- the entries, store URIs, daemon TLS and access rules;
- the port opened only on the mesh interfaces;
- the absence of the retired ssh build accounts across machines, which no single machine's evaluation can see;
- that each Darwin builder's job waits for the store and polls, bounded, for every daemon argument under `/run` before the exec.
