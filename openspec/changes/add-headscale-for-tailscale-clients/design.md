## Context

The fleet's overlay network is the tincr mesh of `migrate-mesh-to-tincr`: every enrolled NixOS and nix-darwin host joins it from the clan inventory, and pixel11 joins through tincapp.
Its contract (the mesh fields of `flake.lib.hosts`, `flake.lib.meshInterfaces`, the `vanixiets.internal` zone and its two name services, the mesh certificate subjects) belongs to that change; this design reads it, and changes it only where its owner agreed, as recorded under each decision.
Every fleet service is reached by a canonical name `<label>.vanixiets.internal`; cinnabar serves the labels `flake.lib.hosts.cinnabar.services` lists through caddy with its internal CA on its mesh addresses, one site per label from the generator `sitesUnder` (`modules/machines/nixos/cinnabar/caddy.nix`).
The organization's zone `sciexp.internal` (`flake.lib.fleet.siteDomain`) is answered with cinnabar's address for every name under it; the fleet's names are to move there.
Each NixOS and darwin host answers the zone from a hosts file generated from `flake.lib.meshRecords`, and cinnabar and magnetite also answer it with dnsmasq, which holds one `address=` entry per record and forwards every other name to quad9 (`modules/nixos/mesh-dns.nix`).
Listeners such as sshd, radicle's node on 8776 and tincr's port bind every address.
ZeroTier is retired by a change of its own right after this one is deployed, so the tailnet must stand without it.

The operator's aim is a second network beside tincr, which stays the primary one: every NixOS and nix-darwin host joins a tailnet coordinated by a self-hosted headscale, and phones and tablets that cannot run tincr join it too.
headscale (nixpkgs 0.29.9, BSD-3) is an open implementation of Tailscale's control server; Tailscale's clients on iOS, tvOS, Android, Windows, Linux and macOS can be pointed at it.
clan-core and clan-community ship no headscale or Tailscale service.
Fleets that run headscale with clan or agenix (sini/nix-config, SBEE-Lab/infra, onixcomputer/onix-core, mulatta/dots, T0PSH31F/NFP) join hosts with a pre-authentication key created on the server and pasted into a secret by hand or by an operator-side generator; none ships a key generated elsewhere, because headscale only issues keys itself (A724).

Constraints:
- No key that admits a machine or a device is stored.
- What faces the internet must not share a process with the key of the root certificate our devices trust, which caddy on cinnabar can read.
- The hosts are deployed from signed releases of `main`; the Macs are activated by the operator.
- The binding CI cost is evaluation; the addition to checking is one runtime test.

Stakeholders: the operator, who registers hosts and devices and holds the policy; christophersmith and janettesmith, the primary users of argentum and rosegold; the people whose phones and tablets are admitted; the owner of the mesh contract.

## Goals / Non-Goals

**Goals:**

- Every enrolled NixOS and nix-darwin host is a tailnet member, declared from the clan inventory as it is for tincr.
- tincr stays the main network everywhere, phones that run it included; the tailnet is a second way beside it, and nothing moves over to it.
  A service is on tincr, or on both; it is on the tailnet alone only when a third party's integration supports nothing else.
- Traffic from a fleet host to an overlay address never moves to the tailnet, and the overlay network works whether the tailnet is up or not.
- A phone or tablet the operator admits reaches the services the policy admits on cinnabar by their canonical names, as in the first revision.
- Between hosts the tailnet admits echo requests, and ssh to cinnabar, magnetite and pyrite.
- A host's own firewall holds that against a headscale that has been taken over.
- The policy is default-deny and generated from the repository.
- Every credential is named with its location, creator and persistence.

**Non-Goals:**

- Replacing tincr, or the tailnet as a deploy path: the service exports nothing to clan's network selection, and the mesh owner's deploy targets are unchanged.
- Exit nodes, Taildrop, Funnel, Tailscale SSH.
- Subnet routes other than the /128 the phones use.
- Burst nodes, which Namespace's Tailscale integration ties to Tailscale's hosted control server.
- blackphos, which is not enrolled, and the cloud hosts that have no server.
- Reaching every service of the organization over both networks, which is the operator's wish for later and needs a decision per service.

## Decisions

### D1: headscale on cinnabar, every fleet host a tailnet member

- **Choice**: headscale with its embedded relay and STUN server runs on cinnabar and answers the internet itself (D13); every enrolled NixOS and darwin host that runs has tailscaled and is a tailnet member; phones and tablets join as devices.
- **Rationale**: cinnabar has a public address and already hosts the services devices are for; every host on the tailnet is the operator's choice, and it gives each host a tailnet identity that Tailscale-integrated tools use, without a router in between.
- **Alternatives considered**:
  - Only cinnabar on the tailnet as a gateway for devices: replaced by the operator's choice; its device access is kept (D7).
  - One or two subnet routers advertising the mesh /64 into the tailnet instead of tailscaled on every host: needs forwarding and address translation on the routers, makes every overlay member reachable subject only to the policy, and gives hosts no tailnet identity; rejected.
  - headscale on magnetite: rejected because magnetite carries CI, the binary cache, telemetry and the graph store, and an outage there would stop CI and tailnet admission together.
  - The tailnet replacing tincr: rejected; the operator keeps tincr primary, and the tailnet's single control server would bring back the single point of control the mesh migration removed.
- **Accepted**: tincr's meeting point for hosts behind routers and headscale stand on the same machine, so while cinnabar is down a phone and a roaming laptop lose both ways in.

### D2: A first-party clan service with roles `server` and `peer`

- **Choice**: `modules/clan/services/headscale/` defines `flake.clan.modules.headscale` (`clan.service`, with a README stating its trust boundary):
  - role `server`, one machine, cinnabar: headscale, its settings, the policy generated from the instance (D12), the relay, the address the phones use (D7), and the command `tailnet-register`;
  - role `peer`, every enrolled host that runs: tailscaled with the settings of D4, the firewall of D6 and the command `tailnet-join`.
  The instance lives in `modules/clan/inventory/services/headscale.nix`; cinnabar is both `server` and `peer`.
- **Rationale**: `modules/README.md` "Where an addition goes" makes a server service with roles on several hosts a clan service; membership then follows the inventory as tincr's does.
- **Alternatives considered**: plain named modules per class with a hand-kept host list, rejected as a second membership list beside the inventory.
- **Boundary**: vendored-versus-first-party: headscale, tailscale, nixpkgs' `services.headscale` and `services.tailscale` and nix-darwin's `services.tailscale` are third-party; the service, the policy generator and the darwin launchd override are first-party.
  The service exports no `networking` entry, so clan's network selection is unchanged.

### D3: How a host joins

- **Choice**: the operator's word admits each host once.
  The host's tailscaled starts with the login server set and no key, and waits for login; `sudo tailnet-join` on the host starts the login and prints one line, `tailnet-register host <name> <id>`, which root on cinnabar runs.
  That command registers the host under the user `fleet`, sets its name, gives it `tag:fleet`, `tag:<name>` and on the server `tag:server`, and undoes the registration when the machine that asked does not call itself by that name.
  The node key then lives in the host's own state directory and does not expire.
- **Rationale**: no standing credential is created, and the fleet has under a dozen enrolled hosts.
  The cost against tincr is plain: tincr's membership is evaluated from the inventory and holds at deploy, while here membership is an act on cinnabar and its state lives only in headscale's database.
  A reinstall needs the step again, and a lost headscale database means registering every host and device again.
- **Alternatives considered**: a reusable pre-authentication key, for the fleet or per host, in a shared secret: no step per host, and a standing credential admitting any machine that holds it; rejected.
  Keys generated elsewhere and shipped as vars: impossible, headscale only issues keys itself (A724).

### D4: tailscaled is configured from one file per host

- **Choice**: each peer's tailscaled runs with a configuration file from the store holding the server's URL, `Hostname` set to the registry name, `acceptRoutes`, `acceptDNS`, `RunSSHServer`, `RunWebClient` and `RemoteConfig` false, no exit node, `NetfilterMode = "off"` on NixOS, `ShieldsUp = true` on darwin, and `Locked = true`, so a setting cannot drift on the host.
  Only cinnabar advertises a route, the /128 of D7.
  No host takes names from the tailnet: hosts have tincr's names, and a resolver entry that headscale writes would be one more thing a taken-over headscale could change.
- **Rationale**: every setting is declarative and the same on both classes; each refusal is written out, not left to a default.
- **Boundary**: source-versus-delivered: the file is in the store and read at evaluation; what tailscaled applied is read on the host with `tailscale debug prefs`.

### D5: tincr stays primary

- **Choice**:
  - No fleet host accepts tailnet subnet routes, uses an exit node or enables forwarding or address translation for the tailnet.
  - The one advertised route is an address outside the mesh's prefix, so even an accepted route could not draw mesh traffic onto the tailnet.
- **Rationale**: on Linux tailscaled's routes sit in table 52, which an ip rule consults before the main table, so an accepted route to an overlay address would win over tincr whatever its prefix length; on macOS it would win by longest prefix (A726).

### D6: Each host refuses the tailnet itself; the policy is not trusted for it

- **Choice**: headscale writes the policy that every client enforces, and headscale faces the internet, so each host has a lock of its own.
  - NixOS: a chain `tailnet-guard` judges every packet arriving on `tailscale0`.
  - The chain stands before the ordinary firewall, which opens SSH and tincr's port on every interface.
  - It exists for iptables (cinnabar, magnetite) and nftables (pyrite).
  - `NetfilterMode = "off"` keeps tailscaled from adding rules of its own.
  - The chain lets these pass and drops the rest:
    - established connections and echo requests;
    - on cinnabar, TCP 443 to the address of D7;
    - on cinnabar, magnetite and pyrite, TCP 22 to the host's own tailnet address.
  - darwin: `ShieldsUp = true`, with which the client refuses every incoming connection whatever the policy says; macOS has neither firewall.
  - `tailscale0` is never added to `flake.lib.meshInterfaces`, and UDP 41641 is not opened: cinnabar's relay and the hole punching that connection tracking admits carry what the tailnet is for today.
- **Rationale**: a taken-over headscale then opens sshd on the three servers at most.
  - A stranger still needs a login key there, and cinnabar and magnetite answer port 22 on the internet already.
  - The chain cannot name who may ask, because headscale gives the members their addresses.
  - The test replaces the policy by one that accepts everything, and finds only sshd open.
- **Alternatives considered**: the default netfilter mode with the policy as the only boundary, rejected because it puts an accept-everything rule for `tailscale0` at the head of the input chain; macOS packet-filter rules, rejected as a hand-kept firewall.

### D7: Devices reach two services at an address of their own

- **Choice**: cinnabar holds one more IPv6 address on its loopback interface, computed under a prefix of its own (`mesh.addressOf "sciexp-tailnet" "services"`), on which caddy serves only the sites named in the instance's `admitted`, `ntfy` and `matrix`.
  cinnabar's tailscaled advertises it as a /128, approved for `tag:server`, and the policy admits the devices of `group:operators` to it on TCP 443.
  Both names of each service work there, `<label>.sciexp.internal`, which devices keep, and `<label>.vanixiets.internal`.
  A device installs caddy's root certificate (on iOS with full trust, A721) and the stock Tailscale app, with "Allow incoming connections" off.
  Devices never reach each other or any other address of the fleet; pixel11, the first device, stays on tincapp and connects to the tailnet when it wants the second way, because Android keeps one of the two connected at a time (A722).
  The `sciexp.internal` names answer on both networks, so its applications need no change when it goes from one to the other.
- **Rationale**: a policy rule cannot tell two sites on one port apart (A720), and at an address of its own a site that is added later is absent for devices, with no rule that could be forgotten.
- **Alternatives considered**: cinnabar's mesh address as the /128, with a matcher answering 403 to tailnet sources on every site not admitted: a second list beside caddy's sites, and the refused sites still answer; rejected.
  Public certificates for the services, rejected because they would publish the service names in certificate-transparency logs.
- **Limit**: ntfy knows one address of its own (`base-url`), still the old name; on Android only attachments and links depend on it.

### D8: darwin hosts

- **Choice**: nix-darwin's `services.tailscale` runs tailscaled as a launchd daemon in the system domain; nix-darwin has no option for daemon flags, so the service overrides the daemon's command to pass the configuration file and `--tun=utun`, which takes any free unit and so never tincr's `utun10` while tincr holds it.
  tailscaled writes no resolver file, because the hosts take no names from the tailnet.
- **Rationale**: a fixed unit is not confirmed from the source; the bare `utun` is.
  If tailscaled started before tincr it could take unit 10 only if every lower unit were taken; a person's Mac shows that only when both run.
- **Alternatives considered**: the App Store Tailscale app on Macs, rejected because it is configured by hand per person and its network extension is outside nix-darwin.

### D9: Names

- **Choice**: the tailnet's zone is `sciexp-tailnet.internal`, so a member is `<host>.sciexp-tailnet.internal`; the control server is `headscale.scientistexperience.net`.
  A device keeps the server's name from the day it joins and its applications keep the services' names, so both are the final ones: none contains the name `vanixiets`.
  MagicDNS is on for devices, with no global name server and local DNS not overridden, so a device sends only the tailnet's zone and the admitted names to the tailnet's resolver.
  Each admitted name has an explicit empty route in `dns.nameservers.split`, which makes the client answer it itself from `dns.extra_records`; the client adds such a route by itself only in recent versions.
- **Rationale**: headscale assigns tailnet addresses at registration, so tailnet names cannot be generated from the registry; `.internal` is reserved for private use (A128).
  The zone stands beside `sciexp.internal`, not under it, because cinnabar answers every name under that one with its own address, so a member's name asked over the mesh would lead to cinnabar.
- **Alternatives considered**: `vanixiets-tailnet.internal`, rejected because the fleet's names are moving to the organization's zone; `tailnet.sciexp.internal`, rejected for the reason above.

### D10: Checks

- **Choice**: one runtime test, `vmTests.x86_64-linux.headscale`, with cinnabar, pyrite, a stand-in for a phone and a small ACME server.
  Its header lists what it establishes; each refusal in it stands beside a connection that succeeds.
  `checks.x86_64-linux.topology-ports` holds the two declared public ports to cinnabar's firewall, and each host's machine check evaluates the service.
- **Rationale**: only a runtime test sees routes, names, both firewalls and the policy together.
- **Not covered**: `ShieldsUp` and the tunnel unit on a real Mac, a path through NAT, Let's Encrypt, and a real phone; these are read after the deploy (D15).

### D11: Credentials

| Credential | Where it lives | Created by | Persists |
|---|---|---|---|
| headscale's noise key (the control server's identity) and the relay's key | `/var/lib/headscale` on cinnabar | headscale at its first start | across rebuilds, not reinstalls; no backup |
| headscale's database (users, nodes, tailnet addresses, approved routes) | the same directory | headscale at runtime | as above |
| the control server's certificate, its key and the ACME account key | the same directory | headscale at the first connection that names the server | re-created on demand |
| each host's node and machine keys | tailscaled's state directory on the host | tailscaled at first start, admitted by D3 | across rebuilds, not reinstalls |
| each device's keys | the device | the Tailscale app | on the device |

Two credentials that are not the tailnet's bear on opening cinnabar to the internet:
- the key with which `fleet-deployer` logged in as root on every server is withdrawn and its files on cinnabar are deleted before the port opens;
- the key of caddy's root certificate stays readable by the user `caddy`, whose process answers no public address (D13).

- **Rationale**: nothing here is a stored input, so nothing needs a rotation entry.
  Losing the directory means registering every host and device again, one command each; a backup is added if that becomes a burden.

### D12: The policy is generated from the instance

- **Choice**: the server role renders the policy (`policy.mode = "file"`, in the store, it holds no secret) from the instance:
  - `tagOwners`: `tag:fleet`, `tag:server` and `tag:<host>` for each peer, each with an empty list of owners, because an owner may give a tag to a device of his own and `tag:server` may offer the devices' address; only root on cinnabar gives tags;
  - `autoApprovers`: the /128 of D7 for `tag:server`;
  - `acls`: `tag:fleet` to `tag:fleet` for ICMP, `group:operators` to the /128 on TCP 443, and nothing else, so the policy always has an `acls` key (A719) and devices never reach each other.
- **Alternatives considered**: `policy.mode = "database"`, rejected as edited at runtime and outside review.

### D13: headscale answers the internet itself, not through caddy

- **Choice**: headscale listens on TCP 443 of cinnabar's public IPv4 address and on UDP 3478 for STUN, and obtains its own certificate by TLS-ALPN-01 on that port; an `A` record names the address, there is no `AAAA` record, and port 80 stays closed.
  It runs as its own user with `CAP_NET_BIND_SERVICE` as its only capability; its unit reaches neither loopback, except the resolver, nor any private address; its gRPC and metrics listeners are on loopback.
- **Rationale**: caddy can read the key of the root certificate our devices trust, so a flaw in what faces the internet would let an attacker vouch for any name on those devices; headscale's own process can read only its own state.
  Clients verify the control server against the operating system's roots (A718), so a public certificate avoids installing a root before first contact.
- **Alternatives considered**: a public caddy site in front of headscale on loopback, rejected for the reason above.
- **Boundary**: source-versus-delivered: the certificate is obtained by the running server at the first connection that names it, and read after deploy.

### D14: One self-hosted relay

- **Choice**: headscale's embedded relay (`region_id` 900, STUN on UDP 3478, `verify_clients = true`) and `derp.urls = [ ]`, so no Tailscale-operated relay is used.
- **Rationale**: relayed traffic stays WireGuard-encrypted either way, but Tailscale's relays would learn which nodes talk and when.
  While cinnabar is down, relayed paths and the exchange that starts new direct paths are lost; paths already up stay up (A729).
- **Alternatives considered**: a second relay on magnetite, added if the single relay proves too little.

### D15: Acceptance by faults caused on purpose

- **Choice**: no soak.
  After the deploy these are caused and read, with the commands and their output recorded in the change's `verify.md`:
  - headscale is restarted, and cinnabar is rebooted: every member is connected again without registering again, and the mesh worked throughout;
  - ZeroTier is stopped on one machine at a time, and what used it still works;
  - from cinnabar, an echo request and port 22 at each Mac's tailnet address get no answer;
  - on each Mac tincr still holds `utun10`;
  - from the first device, with only the Tailscale app connected and on a mobile network, ntfy and Matrix open and `https://omnigraph.vanixiets.internal` does not.
- **Rationale**: the operator wants ZeroTier retired in one day, and a fault caused on purpose shows a recovery that quiet days only might.
- **Not shown by it**: a laptop roaming between networks over days, and the certificate's renewal, for which a daily check on cinnabar fails when fewer than 14 days remain.

## Risks / Trade-offs

- [Risk] headscale is taken over through its public port → it can give out a hostile policy, names and routes: each host's own lock holds against the policy, and hosts take no names or routes (D4, D6); it can impersonate the control server and redirect a phone's admitted names, whose certificates it cannot forge.
- [Risk] tailscaled takes tincr's utun unit on a Mac → read on each Mac after its activation; the remedy is stopping tailscaled there.
- [Risk] cinnabar down: no joins, no policy change, no relay, and a peer restarting during the outage has no network map (A729) → accepted: tincr's direct paths do not depend on the tailnet.
- [Risk] headscale's keys and database are lost with a reinstall → every member registers again; accepted.
- [Risk] Installing caddy's root on a person's device lets it vouch for any name there → caddy's internal CA is used only for the fleet's internal names; a name-constrained intermediate is a later option.
- [Risk] A compromised admitted device reaches the admitted services → it reaches one port of one address with two sites, and each service keeps its own login.
- [Risk] A phone running tincapp loses it while Tailscale is connected, because Android runs one VPN at a time (A722) → accepted: a device is on one of the two.
- [Trade-off] Two overlay technologies on every host → accepted as the operator's choice; tincr stays primary.
- [Trade-off] A step per host at join → accepted to avoid a standing credential (D3).
- [Trade-off] headscale's CLI changes between 0.29 and 0.30 → only `tailnet-register` calls it, and the runtime test runs that command.

## Migration Plan

1. The deployer's key is withdrawn and its files on cinnabar are deleted.
2. The `A` record is published and the release with the service is deployed to the servers, then activated on the Macs.
3. Each host is joined and registered, cinnabar first.
4. The operator's phone is registered and set up.
5. The faults of D15 are caused and read; then ZeroTier is retired by its own change.
- Rollback: remove the inventory instance and redeploy; tincr is untouched throughout.

## Open Questions

None. What only the deploy shows is listed under D10 and D15.
