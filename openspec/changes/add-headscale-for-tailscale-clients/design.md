## Context

The fleet's overlay network is the tincr mesh of `migrate-mesh-to-tincr`: six NixOS hosts and the Macs join it from the clan inventory, and pixel11 joins through tincapp.
Its contract (the mesh fields of `flake.lib.hosts`, `flake.lib.meshInterfaces`, the `vanixiets.internal` zone and its two name services, the mesh certificate subjects) belongs to that change; this design reads it and changes none of it, and its points of contact were agreed with the contract's owner.
Every fleet service is reached by a canonical name `<label>.vanixiets.internal`; cinnabar serves the labels `flake.lib.hosts.cinnabar.services` lists (`matrix`, `hermes`, `ntfy`, `omnigraph`, a TLS front for magnetite's graph server, and `radicle`) through caddy with its internal CA, listening only on its mesh addresses, one site per label from the generator `sitesUnder` (`modules/machines/nixos/cinnabar/caddy.nix`), and answers the zone with dnsmasq bound to its overlay address (`modules/nixos/mesh-dns.nix`).
Other listeners on cinnabar bind every address: sshd, radicle's node on `[::]:8776` and tincr's port.

A device that cannot run tincr has no path to any of this.
headscale (nixpkgs 0.29.8, BSD-3) is an open implementation of Tailscale's control server: Tailscale's own apps on iOS, tvOS, macOS, Android and Windows can be pointed at it (headscale `docs/usage/connect/`).
clan-core and clan-community ship no headscale or Tailscale service, and none of the clan configurations read (clan-infra, Mic92, pinpox, Qubasa, Enzime, jfly, onix-core) runs a self-hosted control server.
The fleet does not use clan-community's `statelessdns`, whose Tailscale handling (`--accept-dns=false`) exists to keep MagicDNS out of a machine's resolver path.

Constraints:
- No credential is created before the operator decides on standing credentials, so every credential below is listed with whether it waits on that decision.
- cinnabar is deployed from `origin/main` with `just host update-ask cinnabar`, which asks the operator interactively; no other host changes.
- The binding CI cost is evaluation; one new runtime test and one new obligation are the only additions to checking.

Stakeholders: the operator, who registers devices and holds the policy; the people whose devices would be admitted (open question Q1); the owner of the mesh contract.

## Goals / Non-Goals

**Goals:**

- A device the operator admits, running a stock Tailscale app, reaches the services the policy admits on cinnabar by their canonical names, and nothing else in the fleet.
- The tailnet adds no path into the mesh: no forwarding and no address translation on cinnabar, checked at evaluation.
- The policy is default-deny and lives in the repository.
- Every credential is named with its location, creator, persistence and whether it waits on the standing-credentials decision.
- tincr and every host other than cinnabar are unchanged.

**Non-Goals:**

- Fleet hosts or pixel11 on the tailnet (O3 below).
- Macs as tailnet devices: trusting caddy's root and installing Tailscale's network extension on a Mac are system-level effects, which this repository runs on a person's Mac only after a darwin clone test; a later change adds that test if a Mac is wanted.
- Replacing tincr; that remains `migrate-mesh-to-tincr`'s fallback branch, a change of its own.
- Exit nodes, Tailscale SSH, Taildrop, funnel-style public exposure.
- Burst nodes, which Namespace's Tailscale integration ties to Tailscale's hosted control server.
- Single sign-on for tailnet admission before the standing-credentials decision.

## Decisions

### D1: An interop gateway on cinnabar (O1)

- **Choice**: headscale runs on cinnabar with its embedded relay and STUN server, behind a public caddy site; cinnabar also runs tailscaled as the tailnet's only fleet node.
  Tailnet devices reach cinnabar's services through it; no other fleet host joins the tailnet.
- **Rationale**: cinnabar has a public address (`flake.lib.hosts.cinnabar.endpoints`), already hosts the services the tailnet is for (ntfy, Matrix), and is the site `migrate-mesh-to-tincr` names for a headscale fallback, so the same host would carry a wider headscale if that branch is ever taken.
  The tailnet then adds devices without adding a second overlay among fleet hosts.
- **Alternatives considered**:
  - O2, the same on magnetite, where kanidm runs: rejected as the lead because magnetite carries CI, the binary cache, telemetry and the graph store; a second public control plane there widens what one compromise reaches, and an outage of magnetite would stop CI and tailnet admission together. Single sign-on does not need co-location: kanidm's OIDC endpoint is public (`accounts.scientistexperience.net`).
  - O3, a full second mesh with every NixOS host and Mac on the tailnet: rejected unless the tincr cutover is rejected. It needs a standing auth key per host (clan vars), gives every host a tailnet address outside the registry and a second answerer for host names, and on a Mac nix-darwin's tailscale module declares no auth key or login server, so registration would be manual. Its gains, redundancy and Tailscale SSH, duplicate what tincr and the mesh recovery paths already give.
  - headscale reachable only over tincr with caddy's internal CA: rejected, because a device without tincr could not reach its control server.

### D2: A plain named module, not a clan service

- **Choice**: `flake.modules.nixos.headscale` in `modules/nixos/headscale.nix`, imported by `modules/machines/nixos/cinnabar/default.nix`; it configures headscale, cinnabar's tailscaled, the public caddy site, the `tailscale0` firewall and the policy file, and the tailnet matcher is added in caddy's site generator (D4).
- **Rationale**: `modules/README.md` "Where an addition goes" makes a server service with roles on several hosts a clan service and a feature for some hosts a named module; here both the control server and the router are on one host.
- **Alternatives considered**: a first-party clan service `modules/clan/services/headscale/` with roles `server` and `router`, sharing the server URL and the route through the instance; deferred until a second fleet host joins the tailnet, which is its trigger. clan has no such service upstream to vendor.
- **Boundary**: vendored-versus-first-party: headscale, tailscale and their NixOS modules are third-party, taken from the pinned nixpkgs; the module and the policy are first-party.

### D3: The route is cinnabar's own overlay address, with no forwarding and no translation

- **Choice**: cinnabar's tailscaled advertises exactly `flake.lib.hosts.cinnabar.address` as a /128, approved by the policy's `autoApprovers` for cinnabar's tag only.
  Packets for that address are delivered locally.
  Its flags are set through `services.tailscale.extraSetFlags` (`--advertise-routes=<address>/128`, `--accept-dns=false`, `--netfilter-mode=off`), which nixpkgs applies with `tailscale set` at every start, not through `extraUpFlags`, which apply only to an automatic first login this design does not use (D8).
  `services.tailscale.useRoutingFeatures` is `"none"`; no IPv4 or IPv6 forwarding is enabled; no masquerade or SNAT rule names `tailscale0`.
  A fleet obligation on cinnabar's machine check fails if any of these change (D9).
- **Rationale**: caddy already listens on cinnabar's overlay address and the zone already answers every service label with it, so a route to that one address lets a tailnet device open cinnabar's services by their canonical names with no new address or certificate subject.
  A local /128 needs no forwarding; IPv6 forwarding on Linux would also change how cinnabar treats router advertisements, which could drop its public IPv6, and would make cinnabar a router between `tailscale0` and the mesh (mesh owner).
- **Alternatives considered**: the mesh /64 with forwarding and translation, rejected because every overlay member would become reachable from the tailnet subject only to the policy; it returns to the mesh owner if a service on another host is ever wanted.
  Listening on cinnabar's tailnet address instead, with tailnet names for each service: kept as the fallback if task 3.3 shows a local /128 is not delivered, because it needs new names and certificate subjects; the client accepts a /128 (`net/netutil/routes.go` checks only parse and host bits), but local delivery with forwarding off is not confirmed from source.
  What could break it: NixOS's firewall keeps strict reverse-path filtering (`networking.firewall.checkReversePath`, which nixpkgs loosens only for `useRoutingFeatures` `client` or `both`), and tailscaled routes tailnet addresses through its own policy-routing table, so a reply route the strict check does not find would drop the packet; task 3.3 runs with the strict default and, if that is the failure, the remedy is `checkReversePath = "loose"`, which enables no forwarding.
- **Boundary**: source-versus-delivered: the sysctls, networkd settings and nftables rules are read from the evaluated configuration by the obligation, and from the running host after deploy (task 4.2).

### D3a: cinnabar's own firewall is the port boundary on `tailscale0`

- **Choice**: tailscaled on cinnabar runs with `--netfilter-mode=off`, so it inserts no rules, and the NixOS firewall's opening on `tailscale0`, TCP 443 only, is the port boundary on cinnabar for tailnet sources, at the overlay /128 and at cinnabar's tailnet address alike.
- **Rationale**: by default tailscaled puts its own chain at the head of INPUT with `-i tailscale0 -j ACCEPT` (tailscale `util/linuxfw/iptables_runner.go`; the nftables runner does the same), which makes per-interface openings inert and leaves the policy, as cinnabar's own tailscaled enforces it, as the only boundary; sshd, radicle's node on 8776 and tincr's port listen on every address and would then be one policy error away from the tailnet.
- **Alternatives considered**: the default netfilter mode with the policy stated as the only port boundary, rejected because a single policy edit would expose every all-address listener; `--netfilter-mode=nodivert`, which installs tailscale's chains without jumping to them, rejected as rules present but unused.
- **Consequence**: tailscaled's own drop of `100.64.0.0/10` sources arriving on other interfaces is not installed; cinnabar's services do not admit by that range except caddy's tailnet matcher, which only refuses.

### D4: Default-deny policy in the repository, ntfy and Matrix first

- **Choice**: headscale runs `policy.mode = "file"` with a HuJSON policy generated from Nix and placed in the store (it holds no secret).
  The policy always has an `acls` key, so traffic no rule matches is denied (A719).
  Its first rules admit the operator's devices (group `group:operator`) to `cinnabar-route:443`, where `cinnabar-route` is a `hosts` alias for cinnabar's overlay address; other people's devices get the same once Q1 names them.
  The first services admitted at caddy are `ntfy` and `matrix`.
  Caddy's site generator `sitesUnder` adds, to every site it generates from `flake.lib.hosts.cinnabar.services`, a `remote_ip` matcher over headscale's prefixes answering 403, except for labels in one list `tailnetAdmitted = [ "ntfy" "matrix" ]`; a site added to cinnabar later is therefore refused to the tailnet until it is added to that list.
  Devices may not reach each other: no rule has a tailnet device as destination.
- **Rationale**: headscale with no policy allows everything (A719), and a policy rule matches addresses and ports, never an HTTP host name (A720), so admitting 443 on cinnabar admits every caddy site there, including `omnigraph`, which proxies to magnetite.
  Per-service admission therefore lives at caddy, in the generator, so refusal is the default for every site rather than an addition to each.
  ntfy and Matrix are the services a phone or tablet is for.
- **Alternatives considered**: `policy.mode = "database"`, rejected because the policy would then be edited at runtime and live outside review; separate tailnet-only caddy listeners per service, rejected as more surface than one matcher.

### D5: Admitted names answered by the control server, MagicDNS in a sibling zone

- **Choice**: headscale answers the admitted services' names itself: `dns.extra_records` holds one AAAA record per label in `tailnetAdmitted`, `<label>.${flake.lib.fleet.domain}` to cinnabar's overlay address, generated from `flake.lib.meshRecords`; no split DNS sends a tailnet device's queries to a fleet name service, and nothing on `tailscale0` answers port 53.
  `dns.magic_dns = true` with `dns.base_domain = "${flake.lib.fleet.label}-tailnet.internal"`; `dns.override_local_dns = false`, so a device keeps its own resolver for everything else.
  cinnabar's tailscaled runs with `--accept-dns=false`.
- **Rationale**: split DNS to cinnabar's dnsmasq would hand a tailnet device every `flake.lib.meshRecords` name, the `.zt` records and a recursive resolver: the names and addresses of every fleet member, which a device that sees two services has no use for.
  The records come from the same `flake.lib.meshRecords` the zone renders, so the two answer the admitted names alike, and a label leaves both when it leaves the registry.
  A MagicDNS subtree inside `vanixiets.internal` would need the registry to reserve its label against every member and service name, a new invariant for something the mesh does not use (mesh owner); a sibling under `.internal` needs nothing, and `.internal` is reserved for private use (A128).
  `--accept-dns=false` on cinnabar keeps its resolver path as systemd-resolved, its generated hosts file and dnsmasq, so `meshHostsObligations` on `nixos-cinnabar` keeps holding.
- **Alternatives considered**: split DNS of `vanixiets.internal` to cinnabar's name service, agreed with the mesh owner first and withdrawn for the exposure above, which also removes the change to the mesh requirement "Two name services answer the zone from the registry" that it needed; a second dnsmasq answering only admitted names on `tailscale0`, rejected as a second resolver to run for two records; `override_local_dns = true`, rejected because it sends every query of a device through cinnabar.
- **Boundary**: the mesh contract is read, not changed. This design reads three things from it: the shape of `flake.lib.meshRecords`, a list of `{ name; address; }`; the service labels in `flake.lib.hosts.cinnabar.services`, which `tailnetAdmitted` must be a subset of; and `flake.lib.hosts.cinnabar.address`. A change to any of the three reaches the tailnet's answers, and the mesh owner gives notice before making one.

### D6: The control server at a public name through caddy, with a public certificate

- **Choice**: `server_url = "https://headscale.scientistexperience.net"`, a CNAME to `cinnabar.scientistexperience.net` in `modules/terranix/cloudflare.nix`; caddy terminates TLS with an ACME certificate on cinnabar's public addresses and proxies to headscale on `127.0.0.1:8080` with websocket upgrades; headscale's own ACME is unused.
  The firewall opens TCP 80 and 443, UDP 3478 and tailscaled's UDP 41641 on the public interface, never on a mesh key; 41641 is opened there by hand because with netfilter off (D3a) tailscaled does not open it, and without it every device's traffic would go through the relay.
- **Rationale**: a device reaches the control server before it is on any overlay, and clients verify the server against the operating system's roots (A718), so a public certificate avoids a CA install before first contact.
  caddy already runs on cinnabar and handles ACME; nixpkgs' headscale service grants `CAP_NET_BIND_SERVICE` only when its own port is below 1024, so headscale's built-in ACME on port 80 would need extra unit settings.
  The `base_domain` differs from the server URL's domain, as headscale requires.
- **Alternatives considered**: headscale's built-in ACME, rejected above; a name under `vanixiets.internal`, rejected because a device off the mesh cannot resolve it.
- **Boundary**: source-versus-delivered: the public certificate is obtained by the running caddy and read on the host after deploy (task 4.2).

### D7: Self-hosted relay only

- **Choice**: `derp.server.enabled = true` on cinnabar (`region_id` 900, STUN on UDP 3478, `verify_clients = true`, its default, so only registered nodes use the relay) and `derp.urls = [ ]`, so no Tailscale-operated relay is used.
- **Rationale**: traffic through a relay stays WireGuard-encrypted either way, but Tailscale's relays would learn which devices talk and when; with cinnabar the only node every device talks to, cinnabar is also the only useful relay.
- **Alternatives considered**: Tailscale's public relay map beside the embedded one, kept as an answer to Q4 if a device's network blocks UDP and cinnabar's relay proves unreachable.

### D8: Admission by the operator; single sign-on after the standing-credentials decision

- **Choice**: no pre-authentication key is created.
  A device runs `Use custom coordination server` (or `tailscale login --login-server`) and the operator registers it on cinnabar (`headscale nodes register --user <user> --key <key>` at 0.29; `headscale auth register` at 0.30).
  cinnabar's own tailscaled is registered the same way once, by the operator, with tag `tag:cinnabar`.
  Node key expiry stays disabled (headscale's default `node.expiry = 0s`); removal is `headscale nodes delete`.
  kanidm OIDC is the later admission path, after the standing-credentials decision (Q3).
- **Rationale**: an operator registration creates no standing secret, and the tailnet is a handful of devices.
  `services.tailscale.authKeyFile` would need a reusable key on disk, and nixpkgs' `extraUpFlags` (where `--login-server` would go) apply only at first login.
- **Alternatives considered**: pre-authentication keys held in clan vars, rejected as a standing credential with no need; OIDC now, deferred under the standing-credentials decision.

### D9: Checks

- **Choice**:
  - An obligation `tailnetRouterObligations` (registered under `fleetObligations`, asserted on `nixos-cinnabar`), one mutant per conjunct:
    - `services.tailscale.useRoutingFeatures` is `"none"`;
    - no `boot.kernel.sysctl` key among `net.ipv4.ip_forward`, `net.ipv4.conf.<any>.forwarding` and `net.ipv6.conf.<any>.forwarding` is on, and no `systemd.network.networks.<any>.networkConfig` sets `IPForward`, `IPv4Forwarding` or `IPv6Forwarding` on;
    - no nftables or iptables rule text matches `masquerade` or `snat` with `tailscale0`;
    - `extraSetFlags` holds `--netfilter-mode=off`, `--accept-dns=false` and exactly one `--advertise-routes` naming cinnabar's address as a /128;
    - `networking.firewall.interfaces.tailscale0` opens TCP 443 and nothing else, and `tailscale0` is not in `flake.lib.meshInterfaces cinnabar`;
    - every caddy site generated from cinnabar's labels, except those in `tailnetAdmitted`, carries the tailnet matcher;
    - headscale's settings carry `derp.urls = [ ]`, `verify_clients = true`, a policy with an `acls` key whose destinations are only `cinnabar-route:443`, and `extra_records` only for `tailnetAdmitted`;
    - `noise.private_key_path` and `derp.server.private_key_path` are strings outside the store.
    What it cannot see: a unit or script that runs `sysctl -w` or adds rules at runtime; the runtime test reads the running node for that.
  - A runtime test `vmTests.x86_64-linux.headscale-tailnet`, medium until measured: a headscale node standing in for cinnabar with caddy, dnsmasq, sshd, a listener on 8776 and tailscaled as configured by the module; a tailnet client; and a second overlay member on a tincr link to cinnabar. Its first assertion is D3's local delivery with strict reverse-path filtering; then the client resolves `ntfy.vanixiets.internal` and opens it, gets 403 from `omnigraph.vanixiets.internal`, gets no answer for `magnetite.vanixiets.internal`, is refused on 22 and 8776 at both the overlay /128 and cinnabar's tailnet address, cannot reach the second member's overlay address, and `/proc/sys/net/ipv{4,6}/conf/all/forwarding` read 0 on the running node.
  - Size-class entries for the test and its `vm-test-evaluates-headscale-tailnet` check.
- **Rationale**: the obligation is the cheapest rung that sees a forwarding or translation regression at evaluation; only a runtime test sees the route, the policy and DNS together.
- **Alternatives considered**: a check restating the policy file's contents, rejected as vacuous.

### D10: Credentials

| Credential | Where it lives | Created by | Persists | Rotation entry (`flake.secretRotation.secrets`) | Waits on the standing-credentials decision |
|---|---|---|---|---|---|
| headscale noise private key (the control server's identity) | clan vars on cinnabar, generator `headscale-keys`, file `noise`, secret, deployed to a `/run/secrets` path that `noise.private_key_path` names as a string | the generator, running the pinned headscale's key generator | across rebuilds and reinstalls | `vars:headscale-keys`, class `host-identity`, procedure `regenerate`; regenerating breaks every client until its daemon restarts and refetches the key | yes |
| embedded relay private key | same generator, file `derp`, `derp.server.private_key_path` | as above; must differ from the noise key | as above | covered by the same entry | yes |
| caddy's ACME account key and the control server's certificate key | caddy's data directory on cinnabar | caddy at its first public ACME order; cinnabar's caddy has no public site today, so both are new | across rebuilds, not reinstalls; re-created on demand | none: runtime state caddy re-creates, outside clan vars | no |
| headscale database (users, nodes, tailnet addresses, route approvals, hashed keys) | `/var/lib/headscale/db.sqlite` on cinnabar | headscale at runtime | across rebuilds, not reinstalls; no backup | none: not a secret input | no |
| cinnabar's tailscaled node and machine keys | `/var/lib/tailscale` on cinnabar | tailscaled at first start, registered by the operator | across rebuilds, not reinstalls | none: runtime state | no |
| each device's Tailscale keys | the device | the Tailscale app | on the device | none | no |
| kanidm OIDC client secret (only if Q3 chooses OIDC) | clan vars on cinnabar, `oidc.client_secret_path` | a kanidm provisioning entry on magnetite and its generator | yes | its own entry, class `service-shared`, procedure `regenerate` | yes |
| headscale API keys and pre-authentication keys | none | none | — | — | none are created |

- **Rationale**: headscale creates both private keys on first start if absent (A723), so without vars they would live only in `/var/lib/headscale` and be lost with a reinstall; generating them as clan vars makes the encrypted vars in the repository their backup, and the generator lands with its rotation entry, which `secret-rotation-entries` requires.
  The database is the only record of registrations, tailnet addresses and route approvals, and it is not backed up: losing it means the operator re-registers every device (one login on the device and one `headscale nodes register` each, a few minutes per device for a handful of devices), cinnabar's route is re-approved by `autoApprovers` without a step, and devices may get new tailnet addresses, which nothing in the fleet records.
  A backup is added if the tailnet grows past what re-registering by hand covers.
- **Alternatives considered**: keys created on first start and left in `/var/lib/headscale` (no new credential now), acceptable for a trial before the standing-credentials decision and recorded as the interim if the operator wants to try the tailnet before deciding, at the cost of re-registration after a reinstall.
- **Boundary**: source-versus-delivered: the keys reach cinnabar only at deploy; task 2.2 reads the deployed paths.

### D11: Devices

- **Choice**: a tailnet device installs caddy's internal root certificate (on iOS, a configuration profile plus "Enable full trust for root certificates", A721), installs the stock Tailscale app, points it at the control server and is registered by the operator.
  Devices are phones, tablets, television boxes and Windows machines; Macs are out of scope (Non-Goals).
  pixel11 stays on tincapp: Android runs one VPN at a time (A722), so a phone uses either the mesh or the tailnet, and the tailnet is for devices with no tincr client.
- **Rationale**: the canonical names' certificates come from caddy's internal CA, so trusting that root is what lets a device open them; the control server's own certificate is public (D6).
- **Alternatives considered**: public certificates for the services, rejected because they would publish the service names in certificate-transparency logs (as `migrate-mesh-to-tincr` D2 records).

## Risks / Trade-offs

- [Risk] cinnabar becomes a public control plane and relay → Mitigation: headscale listens on loopback behind caddy; only TCP 80 and 443 and UDP 3478 and 41641 are public; the policy is default-deny; no API key exists.
- [Risk] A compromised admitted device reaches the admitted services on cinnabar → Mitigation: the policy admits only 443 on one address, cinnabar's firewall admits only 443 on `tailscale0` (D3a), caddy admits only ntfy and Matrix, and each service keeps its own login.
- [Risk] tailscaled may not deliver a local /128 with forwarding off, or strict reverse-path filtering may drop it → Mitigation: task 3.3's first assertion; the reverse-path remedy is in D3; D3's other fallback, tailnet-address listeners, goes back to the mesh owner before it is built.
- [Risk] Clients enforce the policy on their side (trust boundary) → Mitigation: cinnabar's firewall on `tailscale0`, with tailscaled's netfilter off, and caddy's matcher enforce on the server side whatever a device does.
- [Risk] A later caddy site on cinnabar is opened to the tailnet by accident → Mitigation: the generator refuses tailnet sources on every site not in `tailnetAdmitted`, and the obligation checks it.
- [Risk] One control server: while cinnabar is down no device is admitted and the relay is gone → accepted: the services the tailnet reaches are on cinnabar too, and tincr does not depend on it.
- [Risk] A lost database means re-registering every device by hand → accepted while the tailnet is a handful of devices (D10).
- [Risk] Installing a root CA on a person's device lets that CA vouch for any name on it → Mitigation: caddy's internal CA is used only for `vanixiets.internal` names; recorded for each person in Q1's answer; a name-constrained intermediate is a later option.
- [Trade-off] A second overlay technology in the fleet → accepted because no fleet host joins it and it serves only devices tincr cannot.
- [Trade-off] headscale's CLI changes between 0.29 and 0.30 (`nodes register` becomes `auth register`) → the runbook names the command for the version the pinned nixpkgs carries.

## Migration Plan

1. After the operator answers Q1–Q6 and decides on standing credentials: build the module, the obligation and the runtime test (tasks groups 1–3); nixbot green.
2. Add the CNAME (`nix run .#terraform`, operator-confirmed).
3. Deploy cinnabar from `origin/main` with `just host update-ask cinnabar`; no other host's closure changes, because the module is imported only by cinnabar and no shared registry value changes.
4. The operator registers cinnabar's tailscaled, then each device (task group 5).
- Rollback: remove the import from cinnabar and redeploy; tincr and the mesh are untouched throughout; devices are removed with `headscale nodes delete` or simply lose their control server.

## Open Questions

For the operator; each has a recommendation.

1. Q1 Purpose and scope: which devices and people the tailnet serves (the operator's iPhone and iPad, family devices, an Apple TV, a Windows machine, guests); Macs are excluded until a darwin clone test exists for them.
   Recommendation: O1, for devices with no tincr client, starting with the operator's own.
2. Q2 Placement, public name and public exposure: cinnabar, `headscale.scientistexperience.net`, and TCP 80 and 443 and UDP 3478 and 41641 opened publicly on cinnabar.
   Recommendation: as stated.
3. Q3 Admission: operator registration only, kanidm OIDC (one more client secret), or pre-authentication keys.
   Recommendation: operator registration now; OIDC after the standing-credentials decision if more than a handful of devices join.
4. Q4 Relay: cinnabar's embedded relay only, or also Tailscale's public relays.
   Recommendation: embedded only; its cost is cinnabar as the sole relay.
5. Q5 Names: the MagicDNS zone `vanixiets-tailnet.internal`, and only the admitted services' `vanixiets.internal` names answered to tailnet devices, by headscale itself.
   Recommendation: yes to both; the zone is agreed with the mesh owner.
6. Q6 Ordering: whether this waits for the tincr cutover decision.
   Recommendation: independent, because it adds to tincr and replaces nothing; it does depend on cinnabar's caddy sites on its overlay address, which `migrate-mesh-to-tincr` has deployed.

Unknowns the build resolves: local delivery of a /128 with forwarding off and strict reverse-path filtering (task 3.3); the exact key-generation command at the pinned headscale (task 2.1).
