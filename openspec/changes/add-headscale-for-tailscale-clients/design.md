## Context

The fleet's overlay network is the tincr mesh of `migrate-mesh-to-tincr`: every enrolled NixOS and nix-darwin host joins it from the clan inventory, and pixel11 joins through tincapp.
Its contract (the mesh fields of `flake.lib.hosts`, `flake.lib.meshInterfaces`, the `vanixiets.internal` zone and its two name services, the mesh certificate subjects) belongs to that change; this design reads it, and changes it only where its owner agreed, as recorded under each decision.
Every fleet service is reached by a canonical name `<label>.vanixiets.internal`; cinnabar serves the labels `flake.lib.hosts.cinnabar.services` lists (`matrix`, `hermes`, `ntfy`, `omnigraph`, a TLS front for magnetite's graph server, and `radicle`) through caddy with its internal CA on its mesh addresses, one site per label from the generator `sitesUnder` (`modules/machines/nixos/cinnabar/caddy.nix`).
Each NixOS and darwin host answers the zone from a hosts file generated from `flake.lib.meshRecords`, and cinnabar and magnetite also answer it with dnsmasq, which holds one `address=` entry per record and forwards every other name to quad9 (`modules/nixos/mesh-dns.nix`).
Listeners such as sshd, radicle's node on 8776 and tincr's port bind every address.
ZeroTier still runs beside tincr: every use moves onto tincr and rides there for days to weeks before ZeroTier is turned off, a step `migrate-mesh-to-tincr` owns.
This design assumes nothing about when that happens: while ZeroTier runs, every enrolled host carries three overlays, and the tailnet is built, tested and accepted with ZeroTier still up.

The operator's aim is a second network beside tincr, which stays the primary one: every NixOS and nix-darwin host joins a tailnet coordinated by a self-hosted headscale, and phones and tablets that cannot run tincr join it too.
headscale (nixpkgs 0.29.8, BSD-3) is an open implementation of Tailscale's control server; Tailscale's clients on iOS, tvOS, Android, Windows, Linux and macOS can be pointed at it.
clan-core and clan-community ship no headscale or Tailscale service.
Fleets that run headscale with clan or agenix (sini/nix-config, SBEE-Lab/infra, onixcomputer/onix-core, mulatta/dots, T0PSH31F/NFP) join hosts with a pre-authentication key created on the server and pasted into a secret by hand or by an operator-side generator; none ships a key generated elsewhere, because headscale only issues keys itself (A724).

Constraints:
- No standing credential is created before the operator's standing-credentials decision; each credential below says whether it waits on it.
- A step with system-level effects on a person's Mac runs only after a darwin clone test of it has passed.
- The NixOS hosts are deployed from `origin/main` with `just host update-ask <host>`; the Macs are activated by the operator.
- The binding CI cost is evaluation; the additions to checking are two obligations, one runtime test and one darwin clone test.

Stakeholders: the operator, who registers hosts and devices and holds the policy; christophersmith and janettesmith, the primary users of argentum and rosegold; the people whose phones and tablets are admitted; the owner of the mesh contract.

## Goals / Non-Goals

**Goals:**

- Every enrolled NixOS and nix-darwin host is a tailnet member, declared from the clan inventory as it is for tincr.
- tincr stays primary: traffic from a fleet host to an overlay address never moves to the tailnet, and the overlay network works whether the tailnet is up or not.
- A phone or tablet the operator admits reaches the services the policy admits on cinnabar by their canonical names, as in the first revision.
- Each fleet host is reachable over the tailnet only on the ports the inventory names for it, from the sources it names; the default is nothing.
- The policy is default-deny and generated from the repository.
- Every credential is named with its location, creator, persistence, rotation entry and whether it waits on the standing-credentials decision.

**Non-Goals:**

- Replacing tincr, or the tailnet as a deploy path: the service exports nothing to clan's network selection, and the mesh owner's deploy targets are unchanged.
- Exit nodes, Taildrop, Funnel; Tailscale SSH unless the operator chooses it (Q4).
- Subnet routes from any host but cinnabar's own overlay /128.
- Burst nodes, which Namespace's Tailscale integration ties to Tailscale's hosted control server.
- blackphos, which is not enrolled.
- Retiring ZeroTier, or any step that depends on its absence; the tailnet's acceptance (D15) is one input to that decision, which belongs to `migrate-mesh-to-tincr`.

## Decisions

### D1: headscale on cinnabar, every fleet host a tailnet member

- **Choice**: headscale and its embedded relay and STUN server run on cinnabar behind a public caddy site; every enrolled NixOS and darwin host runs tailscaled and is a tailnet member; phones and tablets join as devices.
- **Rationale**: cinnabar has a public address and already hosts the services devices are for; every host on the tailnet is the operator's choice, and it gives each host a tailnet identity that Tailscale-integrated tools use, without a router in between.
- **Alternatives considered**:
  - The first revision's scope, only cinnabar on the tailnet as a gateway for devices: replaced by the operator's choice; its device access is kept here (D7).
  - One or two subnet routers advertising the mesh /64 into the tailnet instead of tailscaled on every host: no per-host join and no Mac changes, but it needs forwarding and address translation on the routers, makes every overlay member reachable subject only to the policy, and gives hosts no tailnet identity; rejected.
  - headscale on magnetite: rejected because magnetite carries CI, the binary cache, telemetry and the graph store, and an outage there would stop CI and tailnet admission together.
  - The tailnet replacing tincr: rejected; the operator keeps tincr primary, and the tailnet's single control server would bring back the single point of control the mesh migration removed.

### D2: A first-party clan service with roles `server` and `peer`

- **Choice**: `modules/clan/services/headscale/` defines `flake.clan.modules.headscale` (`clan.service`, with a README stating its trust boundary), shaped like `modules/clan/services/tincr/`:
  - role `server`, one machine, cinnabar: headscale, its settings, the policy generated from the instance (D12), the public caddy site, the relay; its tag `tag:<server>` is derived from the role's member, so renaming the server changes one place;
  - role `peer` (every enrolled NixOS and darwin host, by the filter `modules/clan/inventory/services/tincr.nix` uses, `class != "android" && enrolled`): tailscaled with the configuration file of D4, the firewall of D6, and per-machine settings `tailnetPorts` (port, protocol, allowed sources), empty by default;
  - `perMachine` imports the secrets module and declares the server's key generator through `vanixiets.secrets`.
  The instance lives in `modules/clan/inventory/services/headscale.nix`; cinnabar is both `server` and `peer`.
  A host's public interfaces are a property of the host like its `endpoints`, so they are read from `flake.lib.hosts.<name>.uplinks`, a list of interface names, default `[ ]`, added by the owner of `migrate-mesh-to-tincr`'s registry in a small change of its own when this change is approved, with an assertion that a NixOS member has `uplinks` exactly when it has `endpoints`; until then nothing here reads it, and the service carries no second source for it.
  `tailnetPorts` and the server role's machine are host lists written by hand, so `checks.x86_64-linux.host-list-keys` gains them: each key must name a registry member.
- **Rationale**: `modules/README.md` "Where an addition goes" makes a server service with roles on several hosts a clan service; membership then follows the inventory exactly as tincr's does, and the policy is generated from the instance that configures each peer, so a NixOS peer's firewall and the policy rule for it cannot disagree.
- **Alternatives considered**: plain named modules per class with a hand-kept host list, rejected as a second membership list beside the inventory; a membership field in `flake.lib.hosts`, rejected because the inventory filter already says who is a member.
- **Boundary**: vendored-versus-first-party: headscale, tailscale, nixpkgs' `services.headscale` and `services.tailscale` and nix-darwin's `services.tailscale` are third-party; the service, the policy generator and the darwin launchd override are first-party.
  The service exports no `networking` entry, so clan's network selection, and the darwin deploy path that uses it (mesh design D13), are unchanged.

### D3: How a host joins

- **Choice**: the operator registers each host once.
  The host's tailscaled starts with the login server set by its configuration file (D4) and no key, and waits for login; the operator reads the pending login on the host over tincr and, on cinnabar, registers it under the user `fleet` and then tags it, with the commands of the pinned headscale: at 0.29 `headscale nodes register --user fleet --key <key>` followed by `headscale nodes tag --identifier <id> --tags tag:fleet,tag:<host>`, and at 0.30 `headscale auth register --user fleet --auth-id <id>` followed by the same tag command; every tag must already be in the policy's `tagOwners`, which D12 generates.
  The node key then lives in `/var/lib/tailscale` (`/Library/Tailscale` on a Mac) and does not expire, because the server's `node.expiry` is `0s`, which `tailnetServerObligations` checks; tagging it later does not change its expiry.
  Nobody types a secret on a Mac: the Mac's step is the activation that starts tailscaled, and the registration is a command the operator runs on cinnabar right after that activation, reading the Mac's pending login over tincr (`tailscale status` on the Mac, run as its deploy user); a Mac activated while the operator is away stays pending, with tincr unaffected, until he registers it.
- **Rationale**: this creates no standing credential, so hosts can join before the standing-credentials decision; the fleet has under a dozen enrolled hosts.
  The cost against tincr is plain: tincr's membership is evaluated from the inventory and holds at deploy, while here membership is the operator's act and its state lives only in headscale's database.
  So every host's enrolment is a manual step on cinnabar after its first deploy or activation with the peer role; a host is not a member until registered; a reinstall needs the step again; and a lost headscale database means re-registering every host and device by hand.
- **Alternatives considered** (Q2):
  - One reusable pre-authentication key tagged `tag:fleet`, created on cinnabar and pasted into a shared clan vars prompt, read by `services.tailscale.authKeyFile` on NixOS and by an activation step on darwin: no step per host and automatic rejoin after a reinstall; a standing credential admitting any machine that holds it, so it waits on the decision.
  - One key per host, the same with a per-host prompt: limits what one leaked key admits; one standing credential per host, waiting on the decision.
  - Keys generated elsewhere and shipped as vars: impossible, headscale only issues keys itself (A724).

### D4: tailscaled is configured from one file per host

- **Choice**: each peer's tailscaled runs with `--config=<store file>` (tailscale's `ConfigVAlpha`, `ipn/conf.go`) holding `ServerURL = "https://headscale.scientistexperience.net"`, `Hostname` set to the host's registry name, `AcceptRoutes = false`, `AcceptDNS` as below, `AdvertiseRoutes` empty except on cinnabar, `NetfilterMode = "off"` on NixOS, `RunSSHServer` as Q4 decides and always off on darwin, no `AuthKey` under D3, and `Locked = true`, so `tailscale set` cannot drift it.
  `AcceptDNS` follows the host's resolver: tailscaled keeps its resolver to the tailnet's own domains only where the host resolves names through systemd-resolved, NetworkManager or macOS, and otherwise makes 100.100.100.100 the host's only resolver; so on NixOS `AcceptDNS = config.services.resolved.enable`, which every NixOS host evaluates true today through tincr's module, and on darwin `AcceptDNS = true`.
  On NixOS the file is passed through `services.tailscale.extraDaemonFlags`, with `useRoutingFeatures = "none"` and `openFirewall = false`.
  On darwin, nix-darwin's `services.tailscale` has no option for daemon flags and turns its launchd `command` into `ProgramArguments = [ "/bin/sh" "-c" "... exec <command>" ]`, so appended arguments would reach the shell, not tailscaled; the service sets `launchd.daemons.tailscaled.command` with `lib.mkForce` to tailscaled with `--config` and the tun of D8.
- **Rationale**: the login server cannot be set by `tailscale set`, and nixpkgs' `extraUpFlags` apply only with an auth key; the configuration file sets every preference declaratively, the same on both classes, and the obligation reads it as one evaluated value (D10).
  `AcceptRoutes = false` is written out because tailscaled's configuration-file comment and code disagree on its default.
- **Alternatives considered**: `extraUpFlags` and `extraSetFlags`, rejected because the login server would then be set only by a hand-run `tailscale up`; an activation script running `tailscale up` on darwin (sini/nix-config), kept as the fallback if `--config` does not work on macOS in the clone test.
- **Boundary**: source-versus-delivered: the file is in the store and read at evaluation; what tailscaled applied is read on the host with `tailscale debug prefs` after deploy.

### D5: tincr stays primary

- **Choice**:
  - No fleet host accepts tailnet subnet routes (`AcceptRoutes = false` everywhere, cinnabar included, so its own /128 is never routed back to itself).
  - No host but cinnabar advertises a route, and cinnabar advertises only its own overlay address as a /128, for devices (D7).
  - No host advertises or uses an exit node.
  - No host enables forwarding or address translation for the tailnet (`useRoutingFeatures = "none"`, no forwarding sysctl or networkd key on, no masquerade or SNAT rule naming `tailscale0`).
  - The policy grants the /128 to devices only, and headscale gives a route only to the peers the policy lets reach it (A725).
- **Rationale**: on Linux tailscaled's routes sit in table 52, which an ip rule consults before the main table, so an accepted route to an overlay address would win over tincr whatever its prefix length; on macOS the /128 would win over tincr's /64 by longest prefix (A726).
  With these rules every fleet host reaches an overlay address over tincr, and the tailnet carries only traffic to tailnet addresses.
  IPv6 forwarding on Linux would also change how a host treats router advertisements, which could drop cinnabar's public IPv6, and would make a host a router between `tailscale0` and the mesh.
- **Alternatives considered**: relying on the defaults (Linux and open-source tailscaled on macOS both default to not accepting routes), rejected because the configuration-file default is ambiguous and a default is not checked.
- **Agreed with the mesh owner**: these rules, including cinnabar's own `AcceptRoutes = false`.

### D6: Each NixOS host's firewall is the boundary; the policy is the boundary on darwin

- **Choice**:
  - NixOS: `NetfilterMode = "off"`, so tailscaled adds no rule, and `networking.firewall.interfaces.tailscale0` opens exactly the host's `tailnetPorts`, nothing by default; cinnabar adds TCP 443 for devices.
    `tailscale0` is never added to `flake.lib.meshInterfaces`.
    UDP 41641, which tailscaled does not open with netfilter off, is opened per interface on each of the host's `flake.lib.hosts.<name>.uplinks` (`networking.firewall.interfaces.<uplink>.allowedUDPPorts`), never in the global `allowedUDPPorts`, which would open it on `tinc-vanixiets` and `tailscale0` too; a host without uplinks, behind a router, reaches peers by the outbound hole punching the firewall's connection tracking admits, and through the relay otherwise.
    On hosts that run NetworkManager (pyrite), `interface-name:tailscale0` is added to `networking.networkmanager.unmanaged`.
  - darwin: macOS has neither the NixOS firewall nor netfilter, so the policy each client enforces is the only boundary for tailnet sources reaching a Mac, and every service listening on all addresses (sshd, anything a person runs) is reachable from any tailnet source the policy admits to that Mac.
    The policy therefore grants sources a Mac only its `tailnetPorts`, nothing by default, and `RunSSHServer` is off on every Mac; a Tailscale client drops inbound packets its policy does not allow on every platform, which is the enforcement a Mac has.
- **Rationale**: tailscaled's default puts an accept-everything rule for `tailscale0` at the head of the input chain, which would leave sshd, radicle's node and tincr's port on each NixOS host one policy error from the tailnet; with it off, each host's own firewall enforces what the inventory says, whatever the policy a client enforces.
  tailscaled's own drop of `100.64.0.0/10` sources arriving on other interfaces is then not installed; no fleet service admits by that range.
- **Alternatives considered**: the default netfilter mode with the policy as the only boundary everywhere, rejected for the exposure above; macOS packet-filter rules for `utun20`, rejected as a hand-kept firewall with no module behind it, and recorded as the remedy if a Mac needs more than the policy.
- **Agreed with the mesh owner**: `tailscale0` outside `flake.lib.meshInterfaces`, nothing opened on a mesh key, the darwin boundary stated as the policy.

### D7: Devices, as in the first revision

- **Choice**: phones, tablets, television boxes and Windows machines join as devices registered by the operator under a person's name.
  cinnabar's tailscaled advertises its overlay address as a /128, approved for the server's tag by `autoApprovers`; the policy admits devices only to that /128 on TCP 443; caddy's generator answers 403 to sources in `100.64.0.0/10` and `fd7a:115c:a1e0::/48` on every site whose label is not in `tailnetAdmitted = [ "ntfy" "matrix" ]`, so a site added later is refused by default.
  A device installs caddy's root certificate (on iOS with full trust, A721) and the stock Tailscale app.
  Devices never reach each other or any fleet host but cinnabar's /128; pixel11 stays on tincapp (A722).
- **Rationale**: the canonical names' certificates and addresses work unchanged for devices, and a policy rule cannot tell two sites on one port apart (A720), so per-service admission lives at caddy.
  What could break delivery of the /128: NixOS keeps strict reverse-path filtering (`networking.firewall.checkReversePath`), and tailscaled routes tailnet addresses through its own table; the runtime test runs with the strict default, and if that is the failure the remedy is `checkReversePath = "loose"`, which enables no forwarding.
- **Alternatives considered**: public certificates for the services, rejected because they would publish the service names in certificate-transparency logs (mesh design D2); listening on cinnabar's tailnet address with tailnet names for each service, the fallback if the /128 is not delivered, which needs new names and certificate subjects and goes back to the mesh owner.

### D8: darwin hosts

- **Choice**: nix-darwin's `services.tailscale` runs tailscaled as a launchd daemon in the system domain; the service gives it a fixed tun, `utun20`, so it never takes tincr's fixed `utun10` (`flake.lib.mesh.interface.darwin`); tailscaled writes `/etc/resolver/<base domain>` itself (marked `# Added by tailscaled`) beside the mesh's `/etc/resolver/vanixiets.internal`, which it leaves alone (A727); nix-darwin's own `/etc/resolver/ts.net` is inert here.
  Order: stibnite first, after the darwin clone test `tailnet-peer` has passed; argentum and rosegold as Q6 decides.
- **Rationale**: tailscaled's default tun takes any free unit and tincr opens a fixed one, so a start order in which tailscaled reached unit 10 first would stop tincr's interface; a fixed unit removes the dependence on order.
  That tailscaled on macOS accepts a fixed unit number is not confirmed from source (it accepts the bare `utun` for any free unit; a fixed number depends on wireguard-go, not read); the clone test starts both daemons in both orders, and if `utun20` is refused the fallback is the bare `utun`, which never takes `utun10` while tincr holds it, with the obligation then checking only that the name is not tincr's unit.
  The launchd daemon, the resolver files and the extra utun are system-level effects on a person's Mac, which the clone test covers before any Mac.
- **Alternatives considered**: the App Store Tailscale app on Macs, rejected because it is configured by hand per person and its network extension is outside nix-darwin.

### D9: Names

- **Choice**: MagicDNS on, with `override_local_dns = false` and no global nameservers, so tailscaled routes only the base domain and the tailnet's reverse zones to 100.100.100.100 and never sets a default resolver (no `~.` on Linux; split resolver files on macOS, A727).
  The base domain is `${flake.lib.fleet.label}-tailnet.internal`, giving `<host>.vanixiets-tailnet.internal`, a zone beside the mesh's `vanixiets.internal` rather than under it; it is derived from the fleet label, never written; `<host>` is the registry name, because each peer's configuration file sets `Hostname` to it (D4).
  For member names the two zones are disjoint, so each resolver file and each resolved routing domain matches one network's names, and no answer depends on which of two nested resolver entries the client prefers.
  The admitted services are the exception: `dns.extra_records` answer the `tailnetAdmitted` names under `vanixiets.internal` with cinnabar's overlay address, generated from `flake.lib.meshRecords`, for devices, where they are the only answer; on a fleet host, including a Mac, where the tailnet's entry for such a name may sit under the mesh's `vanixiets.internal` entry, the host answers from its hosts file first, and the tailnet's entry agrees with it, so the host does not route that address over the tailnet (D5).
- **Rationale**: headscale assigns tailnet addresses at registration, so tailnet names cannot be generated from the registry and come from MagicDNS; keeping them under the reserved `.internal` domain (A128) keeps them private.
  A sibling zone costs the mesh contract nothing: no label is reserved in `flake.lib.hosts`, and `meshHostsObligations` and `flake.lib.meshRecords` keep holding every name under `vanixiets.internal` to the registry.
  A zone under `vanixiets.internal` would have bought nothing on the certificate side, since no fleet CA (`caddy-root-ca`, `nix-grpc-ca`, `otel-ca`) carries X.509 name constraints and no host certificate lists a tailnet name.
  Split DNS of `vanixiets.internal` to the mesh resolvers stays withdrawn: it would give devices every member's name and address and a recursive resolver.
- **Alternatives considered**: the child zone `ts.vanixiets.internal`, one namespace with the mesh, rejected because it needs a `ts` reservation and an exemption in the mesh's name checks, and its correctness on macOS rests on choosing the resolver file with the most matching labels, which `resolver(5)` and Apple's published mDNSResponder describe but no fleet Mac has shown; `.vanixiets.tailnet`, rejected because `.tailnet` is not reserved; `AcceptDNS = false` with generated resolver entries, impossible because tailnet addresses are not known at evaluation.
- **Boundary**: this design reads from the mesh contract the shape of `flake.lib.meshRecords` (a list of `{ name; address; }`), the labels in `flake.lib.hosts.cinnabar.services`, of which `tailnetAdmitted` is a subset, and `flake.lib.hosts.cinnabar.address`; the mesh owner gives notice before changing any of them.

### D10: Checks

- **Choice**:
  - An obligation `tailnetPeerObligations`, registered under `fleetObligations` with its key added to the literal list of registered obligations in `modules/checks/machines.nix`, and asserted on the machine check of every peer, one mutant per conjunct:
    - the configuration file has the server's `ServerURL`, `Hostname` equal to the host's registry name, `AcceptRoutes = false`, no exit node, `Locked = true`, `AdvertiseRoutes` empty on every host but the server and exactly its overlay /128 there, and `RunSSHServer` as Q4 decided, off on darwin;
    - NixOS: `AcceptDNS` equal to the evaluated `services.resolved.enable`, `NetfilterMode = "off"`, `useRoutingFeatures = "none"`, none of `net.ipv4.ip_forward`, `net.ipv4.conf.<any>.forwarding`, `net.ipv6.conf.<any>.forwarding` on in `boot.kernel.sysctl`, no networkd `IPForward`, `IPv4Forwarding` or `IPv6Forwarding` on, no masquerade or SNAT rule naming `tailscale0`, `tailscale0` opening exactly the host's `tailnetPorts` (plus TCP 443 on the server) and absent from `flake.lib.meshInterfaces`, UDP 41641 absent from the evaluated global `allowedUDPPorts` and from every mesh interface's and `tailscale0`'s openings and present on exactly the host's `uplinks`, `tailscale0` unmanaged where NetworkManager runs;
    - darwin: `AcceptDNS = true`; the daemon's launchd `command` runs tailscaled with `--config` and a `--tun` other than tincr's unit; the generated policy grants the host exactly its `tailnetPorts` and nothing else.
    What it cannot see: a unit or script changing sysctls or rules at runtime; the runtime test reads the running nodes.
  - An obligation `tailnetServerObligations`, keyed the same way and judging only the host that holds the server role: `derp.urls = [ ]`, `verify_clients = true`, `node.expiry = "0s"`, `dns.base_domain` equal to `${flake.lib.fleet.label}-tailnet.internal`, a policy with an `acls` key whose rules are exactly those the instance generates, `extra_records` only for `tailnetAdmitted`, the caddy generator's matcher on every site not in `tailnetAdmitted`, key paths outside the store.
  - A runtime test `vmTests.x86_64-linux.headscale-tailnet`, medium with `measured = false` as the repository's rule gives an unmeasured test, with cinnabar's stand-in (headscale, caddy, dnsmasq, tincr, sshd, a listener on 8776), two NixOS peers on tincr and the tailnet, one with a `tailnetPorts` entry, and a device; its headscale-stopped case waits on no key or session expiry, so it stays one test:
    - first, the device's delivery of the /128 with strict reverse-path filtering;
    - `ip route get <cinnabar overlay address>` on each peer names `tinc-vanixiets`;
    - peers resolve each other under the base domain, and the peer with a port entry answers on it from the allowed source and on nothing else;
    - the device reaches ntfy by name, gets 403 from omnigraph, no answer for a member's name, and nothing on 22 or 8776 at the /128 or cinnabar's tailnet address;
    - after a tailscaled restart, no `ts-input` chain on any node; `/proc` forwarding reads 0;
    - with headscale stopped, tincr traffic is unaffected and an existing tailnet path between the peers stays up.
  - A darwin clone test `darwinVmTests.aarch64-darwin.tailnet-peer`: tailscaled from the module beside tincr, started in both orders, leaves `utun10` to tincr and takes its own unit; it reaches the pending-login state with the configured server and no key; `/etc/resolver/<base domain>` is written and `/etc/resolver/vanixiets.internal` unchanged; `route -n get <cinnabar overlay address>` names `utun10`; from another peer, a port outside the Mac's `tailnetPorts` is refused.
    It runs in the darwin clone-test framework, which has its own owner.
  - Size-class entries for the runtime test and its `vm-test-evaluates-headscale-tailnet` check, and for the clone test's `darwin-vm-test-evaluates-tailnet-peer` check.
- **Rationale**: obligations are the cheapest rung that sees a routing, forwarding or firewall regression on every host at evaluation; only a runtime test sees routes, DNS and the policy together, and only the clone test sees macOS.

### D11: Credentials

| Credential | Where it lives | Created by | Persists | Rotation entry (`flake.secretRotation.secrets`) | Waits on the standing-credentials decision |
|---|---|---|---|---|---|
| headscale noise private key (the control server's identity) | clan vars on cinnabar, generator `headscale-keys`, file `noise`, deployed to a `/run/secrets` path named as a string | the generator, running the pinned headscale's key generator | across rebuilds and reinstalls | `vars:headscale-keys`: origin `generated`, place `clan`, class `host-identity`, procedure `regenerate`; regenerating breaks every client until its daemon restarts | yes; interim: created by headscale on first start in `/var/lib/headscale` and lost with a reinstall |
| embedded relay private key | same generator, file `derp` | as above; must differ from the noise key | as above | the same entry | as above |
| each host's tailscaled node and machine keys | `/var/lib/tailscale` on NixOS, `/Library/Tailscale` on darwin | tailscaled at first start, registered by the operator (D3) | across rebuilds, not reinstalls | none: runtime state | no |
| fleet pre-authentication key (only if Q2 chooses a key) | clan vars, shared prompt `headscale-fleet-key`, or one per host | the operator, from `headscale preauthkeys create --tags tag:fleet --reusable` on cinnabar | until it expires or is expired | `vars:headscale-fleet-key`: origin `issued`, place `clan`, class `service-shared`, procedure `reissue-prompt` | yes |
| headscale database (users, nodes, tailnet addresses, route approvals, hashed keys) | `/var/lib/headscale/db.sqlite` on cinnabar | headscale at runtime | across rebuilds, not reinstalls; no backup | none: not a secret input | no |
| caddy's ACME account key and the control server's certificate key | caddy's data directory on cinnabar | caddy at its first public order; cinnabar's caddy has no public site today | across rebuilds; re-created on demand | none: runtime state | no |
| each device's Tailscale keys | the device | the Tailscale app | on the device | none | no |
| kanidm OIDC client secret (only if device admission moves to OIDC) | clan vars on cinnabar | a kanidm provisioning entry on magnetite | yes | its own entry: origin `generated`, place `clan`, class `service-shared`, procedure `regenerate` | yes |

- **Rationale**: under D3 only the server's two keys wait on the decision, and their interim lets the tailnet be built before it if the operator chooses (Q2).
  Losing the database means re-registering every host and device, one command each on cinnabar; tailnet addresses may change, which nothing in the repository records; a backup is added if that becomes a burden.
- **Boundary**: source-versus-delivered: keys reach cinnabar only at deploy; task 2.2 reads the deployed paths.

### D12: The policy is generated from the instance

- **Choice**: the server role renders the HuJSON policy (`policy.mode = "file"`, in the store, it holds no secret) from the instance:
  - `tagOwners`: `tag:fleet`, the server's tag `tag:<server>` derived from the server role's member, and `tag:<host>` for each peer, owned by the operator;
  - `autoApprovers`: the server's /128 for `tag:<server>`;
  - `acls`: for each peer and each `tailnetPorts` entry, its allowed sources (`tag:fleet`, `group:operator`) to `tag:<host>:<port>`; devices (`group:operator`, then the people Q5 names) to `cinnabar-route:443`; nothing else, so the policy always has an `acls` key (A719) and devices never reach each other;
  - `ssh`: present only if Q4 enables Tailscale SSH, from operator devices to `tag:fleet` as each host's deploy user.
- **Rationale**: a NixOS peer's firewall and the policy rule for it come from the same `tailnetPorts` entry; per-host tags make a destination expressible without knowing a host's tailnet address.
- **Alternatives considered**: `policy.mode = "database"`, rejected as edited at runtime and outside review.

### D13: The control server at a public name through caddy

- **Choice**: `server_url = "https://headscale.scientistexperience.net"`, a CNAME to `cinnabar.scientistexperience.net` in `modules/terranix/cloudflare.nix`; caddy terminates TLS with an ACME certificate on cinnabar's public addresses and proxies to headscale on `127.0.0.1:8080` with websocket upgrades.
  cinnabar's declared uplink opens TCP 80 and 443 and UDP 3478 and 41641, never on a mesh key.
- **Rationale**: a device or a new host reaches the control server before it is on the tailnet, and clients verify it against the operating system's roots (A718), so a public certificate avoids a CA install before first contact; caddy already runs on cinnabar and handles ACME, while nixpkgs' headscale service binds a port below 1024 only for its own listen port.
  The base domain differs from the server URL's domain, as headscale requires.
- **Boundary**: source-versus-delivered: the certificate is obtained by the running caddy and read on cinnabar after deploy.

### D14: One self-hosted relay

- **Choice**: `derp.server.enabled = true` on cinnabar (`region_id` 900, STUN on UDP 3478, `verify_clients = true`) and `derp.urls = [ ]`, so no Tailscale-operated relay is used.
- **Rationale**: relayed traffic stays WireGuard-encrypted either way, but Tailscale's relays would learn which nodes talk and when.
  While cinnabar is down, relayed paths and the relay-carried exchange that starts new direct paths are lost; paths already up stay up (A729).
- **Alternatives considered**: a standalone relay on magnetite (`services.tailscale.derper`, verifying clients through magnetite's own tailscaled), added as a second region through `derp.paths` if the single relay proves too little; Tailscale's public relays beside it.

### D15: Acceptance by a soak beside ZeroTier

- **Choice**: the tailnet is accepted only after a soak with every provisioned host and the first device registered, whose length is the operator's call, days to weeks, and which he ends; seven consecutive days is the proposed minimum before he is asked; until then nothing outside this change depends on the tailnet.
  Each day of the soak shows, with the evidence recorded in the change's `verify.md`:
  - from each registered host, `tailscale ping` reaches every other registered host, and `tailscale status --json` gives each peer's current address, which passes when it is a LAN, public or relay address and is neither in tincr's prefix nor in ZeroTier's `10.147.17.0/24` or its IPv6 prefix;
  - from the first device, with only the Tailscale application connected, an ntfy notification arrives and the Matrix client syncs at `https://matrix.vanixiets.internal`;
  - on each host, the overlay address of cinnabar still routes over `tinc-vanixiets` (`utun10` on a Mac), and `meshHostsObligations` and `tailnetPeerObligations` hold on `main`;
  - every fleet alert posted that day is read, and none is left unexplained.
  Within the soak, a headscale restart, a reboot of cinnabar, a reboot of pyrite, and a Mac laptop sleeping, waking on a network other than its home one and waking at home again each leave every node connected again without registering it again.
  A path from a Mac that runs inside ZeroTier while ZeroTier runs there is recorded as inside ZeroTier, decided by that Mac's window, not as a daily failure; for each such Mac the soak adds one bounded window in which ZeroTier is stopped on that Mac alone, and passes it when every path from that Mac moves to a LAN, public or relay address within a minute and the daily checks hold for the window; ZeroTier is started again afterwards.
  Stopping ZeroTier there stops a daemon in launchd's system domain, a system-level effect on a person's Mac, so each window runs only after a darwin clone test of it has passed or under that Mac's primary user's explicit waiver.
- **Rationale**: the runtime and clone tests show the configuration in isolation; only days on the real fleet show that registration, relay, policy and names hold up across restarts, roaming and the other two overlays.
  The address check makes the soak a test of the tailnet itself: tailscaled offers no endpoint on interfaces named `zt*` and offers unique local addresses only when a host has nothing else ([`net/netmon/state.go`](https://github.com/tailscale/tailscale/blob/main/net/netmon/state.go)), so tincr's addresses and ZeroTier's IPv6 addresses never become endpoints; ZeroTier's IPv4 network `10.147.17.0/24` is private IPv4, which tailscaled offers like a LAN address, and on a Mac its interface is named `feth`, which the name rule does not skip, so a path from a Mac may well run inside ZeroTier.
  tailscaled has no setting that skips one interface (`TS_DEBUG_OMIT_LOCAL_ADDRS` drops every local address, LAN ones included), so the per-Mac window shows that such a Mac's paths do not need ZeroTier, without assuming its removal; until ZeroTier's retirement those paths may keep running inside it, which is accepted.
- **Alternatives considered**: accepting on the runtime test and the clone test alone, rejected because neither sees a real outage, roaming or the other overlays; a soak with ZeroTier stopped everywhere, rejected because ZeroTier keeps running until its own retirement; packet-filter rules on the Macs keeping tailscaled off `feth`, rejected as a system-level change for a transitional overlay.

## Risks / Trade-offs

- [Risk] A Mac is reachable from tailnet sources on everything that listens on all addresses, bounded only by the policy each client enforces → Mitigation: the policy admits nothing to a Mac by default; tags are set by the operator at registration; packet-filter rules are the remedy if a Mac needs a port opened.
- [Risk] tailscaled takes tincr's utun unit on a Mac → Mitigation: a fixed unit other than tincr's, or the bare `utun` if a fixed one is refused (D8), checked by the obligation and the clone test.
- [Risk] An accepted route or exit node moves overlay traffic onto the tailnet → Mitigation: D5's rules in every host's configuration file, checked by the obligation and the runtime test.
- [Risk] cinnabar down: no joins, no policy change, no relay, and a peer restarting during the outage has no network map (A729) → accepted: tincr does not depend on the tailnet; network-map caching (`cache-network-maps`) is an option if outages matter.
- [Risk] The interim server keys are lost with a reinstall → every node re-registers; accepted for the interim only.
- [Risk] Installing caddy's root on a person's device lets it vouch for any name there → caddy's internal CA is used only for `vanixiets.internal` names; a name-constrained intermediate is a later option.
- [Risk] A compromised admitted device reaches the admitted services on cinnabar → the policy admits only 443 on one address, cinnabar's firewall admits only 443 and the host's `tailnetPorts` on `tailscale0`, caddy admits only ntfy and Matrix, and each service keeps its own login.
- [Trade-off] Two overlay technologies on every host, and three while ZeroTier runs, each with its own daemon and interface → accepted as the operator's choice; tincr stays primary, and D15's address check shows where each tailnet path runs.
- [Risk] Tailnet paths from a Mac run inside ZeroTier's `10.147.17.0/24` while ZeroTier runs there, and must find another path when it stops → accepted until ZeroTier's retirement: D15's per-Mac window shows each such Mac's paths moving to a LAN, public or relay address within a minute without it.
- [Risk] A phone or tablet running the ZeroTier or tincapp application loses it while Tailscale is connected, because Android runs one VPN at a time (A722), and iOS is expected to behave the same (not recorded as an assumption) → accepted: a device is tested with only Tailscale connected, and switching back is its rollback while ZeroTier runs.
- [Trade-off] A step per host at join → accepted to avoid a standing credential (D3).
- [Trade-off] headscale's CLI changes between 0.29 and 0.30 → the runbook names the command for the pinned version.

## Migration Plan

1. After the operator answers the open questions, and after `migrate-mesh-to-tincr`'s switch to tincr names has landed, on which this change is built: build the service, the obligations and the runtime test; nixbot green.
2. The darwin clone test `tailnet-peer` passes on stibnite, and its record is kept under `/Users/Shared/vanixiets/darwin-vm-test/passed/`.
3. Add the CNAME (`nix run .#terraform`, operator-confirmed).
4. Deploy cinnabar with `just host update-ask cinnabar`, and register it.
5. Deploy magnetite and pyrite, then the other enrolled NixOS hosts, with `just host update-ask <host>`, registering each; every NixOS host's closure changes, because the instance gives each the peer role.
6. The operator activates stibnite and registers it; argentum and rosegold follow as Q6 decides.
7. Register devices.
8. The soak of D15 runs to the operator's word; only then may another change depend on the tailnet.
- Rollback: remove the inventory instance and redeploy; tincr and ZeroTier are untouched throughout; nodes lose their control server.

## Open Questions

For the operator; each has a recommendation; they replace the first revision's questions.

1. Q1 The tailnet's name zone. Answered: `<host>.vanixiets-tailnet.internal`, a sibling of the mesh zone (D9).
2. Q2 How hosts join: the operator registers each host once with one command on cinnabar, run right after the host's first deploy, or for a Mac right after its first activation with the tailnet (no stored secret; with the server keys' interim, buildable before the standing-credentials decision); one fleet key; one key per host.
   Recommendation: the operator registers each host.
3. Q3 What rides the tailnet between fleet hosts: nothing at first, each host's ports added by name in the inventory; or everything, a second full mesh.
   Recommendation: nothing at first.
4. Q4 Tailscale SSH: off; or on from the operator's devices to fleet hosts as the deploy user.
   Recommendation: off; sshd with its certificates stays the one SSH path.
5. Q5 Devices: which phones, tablets and other devices, and whose.
   Recommendation: the operator's own first.
6. Q6 The other Macs: argentum and rosegold a week after stibnite, once their primary users have been told; or stibnite only.
   Recommendation: a week after stibnite.

Placement stays cinnabar, with one relay and public TCP 80 and 443 and UDP 3478 and 41641 (D13, D14).

Unknowns the build resolves: delivery of the /128 to devices with strict reverse-path filtering, and whether fleet hosts route the extra records' names to the tailnet resolver (runtime test); `--config` on macOS (clone test); the key-generation command at the pinned headscale; the address each tailnet path uses on a Mac where ZeroTier's `feth` interface is up (soak).
