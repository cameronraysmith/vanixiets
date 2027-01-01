# tincr service

Clan service `tincr` runs one tincr mesh per instance on every machine in its `peer` role, NixOS and darwin alike.
The fleet runs one instance, `vanixiets` (`modules/clan/inventory/services/tincr.nix`).
tincr is Mic92's Rust implementation of tinc 1.1, taken as the flake input `tincr`; the service imports its `nixosModules.tincr` and `darwinModules.tincr` and configures `services.tincr.networks.<instance>` on each machine.

## Settings

The `peer` role takes three settings.

- `endpoints`: the addresses other peers dial this machine at, each `"<name or address> [port]"`, written as `Address` lines in its host file; empty behind NAT. The inventory reads them from `flake.lib.hosts.<name>.endpoints`.
- `devices`: members outside clan, keyed by name, each with the `publicKey` its tinc client generated; every peer carries a host file for each.
- `crypto`: per machine, `"default"` (ChaCha20-Poly1305 and X25519, no extra lines) or `"pq"` (`SPTPSCipher = aes-256-gcm` and `SPTPSKex = x25519-mlkem768`), written into that machine's host file on every peer.
  The inventory reads it from `flake.lib.hosts.<name>.meshCrypto`, whose default is `flake.lib.mesh.crypto`.
  On a link, tincr applies the `pq` lines only when both ends' host files carry them (tincr `docs/COMPAT.md`).
  So a link between two `pq` peers takes the hybrid exchange and every other link, including every link to a device, the classical one.
  Both ends of a link must agree on the setting each renders, and changing one machine's value changes its host file on every peer.
  So switching a single machine is a rollout of that machine and every peer it links to, which in this mesh is every peer.
  The switch cannot be done by deploying that machine alone, and until both ends of a link are deployed the link fails with `BadKex`.
  A device's host file never carries the lines: a phone's `meshCrypto` defaults to `"default"` whatever the fleet default, and the registry fails evaluation on a phone set to `"pq"`.

## Addresses, keys and host files

Every member's address is `flake.lib.mesh.addressOf <instance> <name>`, the instance's ULA `/64` plus 64 bits of sha256 of the name, so nothing reads a vars file to learn an address.
The service asserts that the instance is `flake.lib.mesh.instance`, that no two peers or devices derive the same address, and that no two share an Ed25519 public key.
Each machine's Ed25519 key is the per-machine clan var `tincr-<instance>`, with the secret `ed25519_key.priv` and the public `ed25519_key.pub`.
Its generator runs nixpkgs' `tinc_pre` (C tinc 1.1, `tinc generate-ed25519-keys`), because `clan vars generate` builds a generator for the system it runs on, and `tinc_pre` is in cache.nixos.org for aarch64-darwin and x86_64-linux while tincr has no binary cache.
tincr reads the tinc 1.1 key format, which `vmTests.x86_64-linux.tincr-mesh` exercises by connecting with keys made by this generator.

Every machine carries one host file per peer and per device, each with exactly one `Subnet`, that member's address as a `/128`, its public key, and its endpoints.
Every node runs `StrictSubnets = yes`, so it routes a subnet only to the node whose host file it comes from, and none runs `TunnelServer`.
Every node also runs `Broadcast = no`: the mesh carries IPv6 unicast only, and krebs' retiolum stopped a mesh-wide packet storm from broadcast loops with it (kartei `modules/retiolum/nixos.nix`).
A machine dials every other peer that has endpoints (`ConnectTo`), and `AutoConnect` finds the rest.
`flake.lib.meshHostFiles` holds every peer's and device's host file, rendered by the same `flake.lib.tincrHostFile` from the same registry values and public vars, for members that carry host files by hand: each phone's `tincapp-network-<phone>` package ships every other member's file in `hosts/`.
A reload does not apply `StrictSubnets` changes (tincr `docs/COMPAT.md`), so tincd restarts whenever its host files change: on NixOS through the unit's restart triggers, on darwin because the launchd definition carries a hash of the host files, so activation reloads the daemon.
`UPnP` (tincr's PCP and UPnP-IGD port mapping) is not enabled, because it opens ports on routers in other people's homes; it is an option if NAT traversal proves weak.

On NixOS the interface is `flake.lib.mesh.interface.nixos`, carrying the machine's address with the mesh `/64`, and the daemon is `tincr-<instance>.service`, which opens `flake.lib.mesh.port` on TCP and UDP.
tincr's module hands the link to systemd-networkd, so the service lists it in `networking.networkmanager.unmanaged` for hosts that also run NetworkManager (pyrite).
The service also pins the link's MTU to 1377 against PMTU black holes over double-NAT relays, as kartei does and as tincr's darwin module defaults to.
tincr's own DNS stub stays off: the zone is answered by the name services built from `flake.lib.meshRecords`.
Every NixOS and darwin peer also answers the zone from its own `/etc/hosts`, generated from the same records (`modules/system/mesh-hosts.nix`), so peers name each other while neither name service is reachable.

Every member and service has a name under `sciexp.internal` (`flake.lib.fleet.domains`), which peers route to the same two name services.
Two services keep one name under `vanixiets.internal` as well, because state is bound to it: `matrix`, whose name ends every account, and `radicle` (`flake.lib.fleet.namesOf`), so peers route that zone there too (`flake.lib.fleet.zones`).
`sciexp.internal` is also the domain of the organization's apps and books (`flake.lib.fleet.siteDomain`): the name services answer it and every name under it that has no record with the mesh address of one host, cinnabar (`flake.lib.fleet.siteHost`), so a new site needs no entry here, and they forward no question about it.
A record in `flake.lib.meshRecords`, as every member has, wins over that wildcard.
A name nobody serves, a mistyped machine name included, therefore also leads to cinnabar, whose web server has to refuse it.
One public domain, the organization's front page, also leads to cinnabar while that page is closed (`flake.lib.exactRecords`, `modules/nixos/homepage.nix`).
The name services answer that name alone, so its mail records and every name below it still come from the public DNS.
A Mac has it in its hosts file as well; a NixOS host does not resolve it.

The hosts files leave the sites' names out on purpose.
When both name services are away, a site's name does not resolve; cinnabar, one of the two, is then away itself, and its sites with it.
When only magnetite is away, cinnabar goes on answering.

On NixOS the service also installs two invitation hooks, both computing the invitee's address with the same slicing of sha256 as `flake.lib.mesh.addressOf`.
With `invitation-created`, `tinc -n <instance> invite <device>` run as the `tincr` user hands the device its address as `Subnet = <address>/128`.
The other hook, `invitation-accepted`, writes the same `Subnet` into the inviter's runtime copy of the device's host file, because tincd writes that copy with only the key and the copy hides the declared file.
An invitation carries only the inviter's host file, so a device gets the rest from `flake.lib.meshHostFiles`, and a device is invited before it is declared, because `tinc invite` refuses a name whose host file exists.

On darwin the network runs as the launchd daemon `org.tincr.<instance>` on `flake.lib.mesh.interface.darwin`, whose unit number the service passes to tincr's module, and tincr's `tinc-up` assigns the address.
launchd orders no job after another, so at boot tincd can start before sops-install-secrets has written its private key.
The daemon's start script therefore polls once a second, for at most 60 seconds, for every `/run/secrets` path that `/etc/tinc/<instance>/` names (`flake.lib.launchdSecretPoll`, which says why not `/bin/wait4path`), and an assertion in the darwin module holds that.
The script then starts tincd, which fails and is relaunched as before if the key is still missing.
The darwin module has no firewall, DNS or socket-activation options, so what reaches a Mac is read on it after activation.
Its daemon writes its pidfile to `/var/run/tincr-<instance>.pid`, where the `tinc` CLI does not look, so the service installs a `tinc` wrapper passing `--pidfile`, and `tinc -n <instance> info` works on a Mac.
Its log, `/var/log/tincr-<instance>.log`, grows without rotation: launchd holds the file open and macOS `newsyslog` has no copy-and-truncate mode, so rotation would need a daemon restart; tincd runs at its default debug level 0, and this is accepted.

## Reaching a service from a Mac

On a Mac, reach the fleet's services by their `*.sciexp.internal` names, which go through tincr's tunnel interface.
macOS has a privacy setting, Local Network, that keeps some programs out of the network the Mac is in.
It refuses a program from the Nix store, such as the store's curl or python, when the program responsible for it has no Local Network grant.
For a shell or an agent session inside herdr, for instance, that program is herdr.
The sign is the error "No route to host" after a few milliseconds.
The setting does not cover tincr's tunnel interface, so a service needs no grant when it is reached by its mesh name.

## Exports

Each instance exports `networking.priority = 1100`, below the iroh service's 3000 and above tor's 10, and each peer exports its `flake.lib.hosts.<name>.fqdn` under `peer.hosts` and its `flake.lib.hosts.<name>.deployUser` under `peer.user`.
Inventory `deploy.targetHost` takes precedence over network selection, so the export does not choose deploy paths for the NixOS hosts while their targets are set.
The Macs set `clan.core.networking.targetHost`, which clan tries only after every network, so `clan machines update <mac>` without `--target-host` reaches a Mac over tincr.
Clan logs in as the export's `user`, root when it is unset, which is why the export carries the Mac's admin account (`cameron` or `crs58`; finding F36).
`flake.lib.networkTargetObligations` (`modules/lib/network-targets.nix`), asserted on every `nixos-<host>` and `darwin-<host>` check, fails a machine that any network export would log in to as another user; `checks.x86_64-linux.network-target-obligations` runs its judge over fixtures and mutants.

## Trust boundary

This service, the capability `fleet-mesh-interface`, guarantees less than a reader might assume.

- Admitted members are trusted to relay one another's packets unread: a member that cannot reach another directly is reached through a third, which forwards packets it cannot decrypt.
- `StrictSubnets` binds an address to the key declared for it in the inventory and nothing more: a packet's source address says which declared key sent it, not which person or process did.
- No sender person or service is authenticated by the mesh; a service that needs to know who called it authenticates the caller itself.
- The name services are trusted to answer from the registry, `flake.lib.meshRecords`; the mesh does not sign or verify answers.
- tincr is trusted for each link's confidentiality and integrity (SPTPS with the configured `crypto`).
- No direct path is guaranteed between members behind NAT: tincr punches UDP holes where both routers allow it and relays through a peer otherwise.

## Tests

`vanixiets.tincr.addresses`, `vanixiets.tincr.publicKeys`, `vanixiets.tincr.devices` and `vanixiets.tincr.crypto` (each peer's `crypto`, keyed by name) are internal options holding what the host files are rendered from, so evaluation overrides reach the assertions and the rendering through the same values.
`addressCollision` forces two peers onto one address and `keyCollision` gives two peers one public key; each fails evaluation with the assertion naming them; a `pq` peer with a device declared leaves the device's host file without `SPTPSCipher` and `SPTPSKex` (`openspec/changes/migrate-mesh-to-tincr/tasks.md` 3.4).

`vmTests.x86_64-linux.tincr-mesh` runs the service on QEMU nodes named after members; it requires kvm, so it builds on pyrite.
Two of the nodes are behind separate NAT gateways, cinnabar answers the zone through the fleet's resolver module `flake.modules.nixos."mesh-dns/cinnabar"`, and cinnabar and pyrite are `pq` and electrum `default`.
The test observes:

- connections with generated keys;
- a direct UDP path between the NATed members;
- the zone;
- an undeclared key refused at authentication;
- a declared node's undeclared subnet routed by no peer;
- the invitation hooks;
- a device joining by invitation that cinnabar then routes;
- a declared device that reaches every member, running C tinc 1.1 (nixpkgs `tinc_pre`, the implementation tincapp embeds) from a directory laid out as its `tincapp-network` bundle;
- that device's `tinc fsck`, which names only the `pq` peers' `SPTPSCipher` and `SPTPSKex` as unknown and exits 0;
- from the size of each handshake, the hybrid exchange between the `pq` peers and the classical one between cinnabar and electrum and between cinnabar and the C tinc device.

`vmTests.x86_64-linux.tincr-mesh-partition` runs the service on cinnabar and magnetite, both answering the zone through their resolver modules, and on pyrite and electrum with `flake.modules.nixos.mesh-hosts`.
It observes that after both resolvers shut down, pyrite and electrum still resolve each other's names and a service name through `getaddrinfo` and reach each other by name.
This test requires kvm, so it builds on pyrite.

## Provenance

This service is first-party code written for this repository from tincr's `nix/module.nix` and `nix/darwin-module.nix` at the locked revision and from the shape of clan-core's `clanServices/wireguard` at clan-core `d718bcf9`.
Qubasa/infra `services/tincr/default.nix` at `a00b9b1` (2026-09-24) was read as a design reference only, for the ideas of hash-derived ULA addressing, a key generator, a host database from every peer's public key, `StrictSubnets` and invitation hooks.
None of its code is copied, because that repository carries no licence file and is therefore all rights reserved.
No licence was asked for (operator decision 2026-11-18): the service is first-party and copies nothing from Qubasa/infra, so it needs no licence from that repository; Qubasa/infra `services/tincr` (read at `a00b9b1`) stays credited as a design reference.

tincr's revision is the one `flake.lock` locks for the input `tincr`; upgrades are deliberate `flake.lock` bumps.
tincr declares GPL-2.0-or-later in `Cargo.toml` and has no root licence file.
