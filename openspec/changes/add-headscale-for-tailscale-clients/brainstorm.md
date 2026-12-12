<!--
Raw capture of the design exchange for this change.
It was held as a written exchange between the change's author, the vanixiets orchestrator and the owner of the tincr mesh contract (`migrate-mesh-to-tincr`), not as an interactive brainstorming session with the operator, whose questions are collected in design.md "Open Questions".
-->

# Headscale beside the tincr mesh: decision log

## Background

The operator asked whether and how a self-hosted headscale, an open implementation of the Tailscale control server, fits this fleet beside the tincr mesh.
`migrate-mesh-to-tincr` records headscale with self-hosted DERP only as the fallback if its cutover decision rejects tincr (its D18), and `attach-burst-nodes-over-ssh` D11 found no case for it under the burst-node contract.
This change asks a different question: what headscale adds while tincr stays the fleet's overlay network.

Until the operator decides on standing credentials, this change is design only: no module, package, key, secret, account or service is created.

## What was read

- nixpkgs: `nixos/modules/services/networking/headscale.nix`, `nixos/tests/headscale.nix`, `pkgs/by-name/he/headscale/package.nix` (headscale 0.29.8, BSD-3), `nixos/modules/services/networking/tailscale.nix`.
- nix-darwin `modules/services/tailscale.nix`: options `enable`, `package`, `overrideLocalDns` only; resolver file hard-coded to `ts.net`.
- headscale source (development 0.30.0) and docs: policy semantics, registration, DERP, routes, split DNS, client connection guides.
- tailscale source (1.105.0): control-client key handling, `tlsdial` root pools, route parsing, DNS manager on iOS.
- clan-core `clanServices/` (no headscale or tailscale service), clan-community (none; `services/statelessdns` adds `--accept-dns=false` to tailscale), and the clan configurations of clan-infra, Mic92, pinpox, Qubasa, Enzime, jfly and onix-core (no self-hosted headscale; Enzime keeps hosted-Tailscale auth keys in clan vars).
- This repository: `modules/README.md`, `migrate-mesh-to-tincr` (proposal, design, the name-service requirement), `modules/lib/hosts.nix`, `modules/machines/nixos/cinnabar/caddy.nix`, `modules/nixos/mesh-dns.nix`, `modules/nixos/kanidm.nix`, `modules/terranix/cloudflare.nix`.

The fleet does not import clan-community or statelessdns, so its `--accept-dns=false` is not applied here; the reason behind it, keeping MagicDNS out of a host's resolver path, applies to any fleet host that runs tailscaled.

## What each gives

Headscale gives what tincr does not:
- Tailscale's clients, on iPhone, iPad, Apple TV, Windows and the stock Android app; tincr has no iOS client and tincapp is Android only.
- Admission at runtime, without redeploying every peer as `StrictSubnets` requires of tincr.
- Per-person identity, tags and an address-and-port policy.
- Its own relays (DERP) and NAT discovery (STUN).

tincr gives what headscale does not:
- No controller; headscale is one control server, and while it is down nothing is admitted and peers learn no changes.
- Addresses and names computed at evaluation from the host registry; headscale assigns addresses at runtime in its database.
- Post-quantum key exchange between clan peers, and fewer credentials.

Headscale also does not serve burst nodes: Namespace's Tailscale integration works only with Tailscale's hosted control server.

## Options

- O1: an interop gateway on cinnabar.
  headscale with embedded DERP and STUN behind caddy at a public name; cinnabar also runs tailscaled and advertises a route to fleet services; fleet hosts do not join the tailnet.
- O2: the same on magnetite, where kanidm already runs.
  Rejected as the lead: magnetite carries CI, the binary cache and telemetry, a second public ingress there widens what one compromise reaches, and an outage there would stop CI and tailnet admission together.
- O3: a full second mesh, every NixOS host and Mac also on the tailnet.
  Rejected unless the tincr cutover is rejected: a standing auth key per host, tailnet addresses outside the registry, two answerers for host names, and darwin registration nix-darwin cannot declare.
- Rejected outright: headscale reachable only over tincr with the internal CA, which no device without tincr could reach.

O1 is the lead.

## Decision chain

1. Lead option: O1, agreed by the orchestrator; O2, O3 and the rejected option are argued in the design.
2. Credentials: each one listed with where it lives, who creates it, whether it persists and whether it waits on the operator's standing-credentials decision; the noise and DERP keys are state that must survive a rebuild, so their backup is stated; a kanidm client secret waits on that decision (orchestrator).
3. Exposure: the route on cinnabar exposes fleet services to every tailnet device the policy admits, so the policy is default-deny and names the first services admitted (orchestrator).
4. The route is cinnabar's own overlay address as a /128, delivered locally: no forwarding, no SNAT, no other overlay member reachable from the tailnet (proposed by the author, accepted by the mesh owner).
   The mesh owner added that IPv6 forwarding on cinnabar stays off, stated as a requirement with a check: forwarding is not needed for a local /128, it changes how Linux treats router advertisements and could drop cinnabar's public IPv6, and it would make cinnabar a router between the tailnet and the mesh.
   Widening to the /64 goes back to the mesh owner.
5. Firewall: `tailscale0` has its own interface key on cinnabar, opening TCP 443 and TCP and UDP 53, and is never added to `flake.lib.meshInterfaces`, which would open every mesh port to the tailnet (accepted).
   The public ports, TCP 80 and 443 for caddy's public site and UDP 3478 for STUN, and UDP 41641 for tailscaled, are never opened on a mesh key.
   Opening 53 on `tailscale0` contradicts the mesh requirement "Two name services answer the zone from the registry", which accepts queries only on the mesh interfaces, so this change carries a modification of that requirement naming `tailscale0` on cinnabar (mesh owner).
6. Names: tailnet devices reach `vanixiets.internal` through headscale's split DNS to cinnabar's name service; MagicDNS uses a sibling zone, `<fleet label>-tailnet.internal`, outside the mesh zone, because a `ts` subtree inside it would need a new registry invariant reserving that label (mesh owner).
7. cinnabar's tailscaled runs with `--accept-dns=false`, so its resolver path stays systemd-resolved, its generated hosts file and dnsmasq (accepted).
8. No certificate subject changes: tailnet devices use the existing canonical names and caddy's internal CA; installing that root on each device is this change's cost (accepted).
9. pixel11 stays on tincapp: Android runs one VPN at a time, and the tailnet serves devices with no tincr client.
10. Packaging: a plain named module, not a clan service, because both roles sit on one host; the trigger for a clan service is a second host on the tailnet.

## Revisions after review

11. tailscaled on cinnabar runs with `--netfilter-mode=off`: by default it inserts `-i tailscale0 -j ACCEPT` at the head of INPUT, which would make the `tailscale0` openings inert and leave the policy as the only port boundary in front of sshd, radicle's node on 8776 and tincr's port, all of which listen on every address.
12. Split DNS to cinnabar's dnsmasq is withdrawn: it would give a tailnet device every member's name and address and a recursive resolver. headscale answers only the admitted services' names through `extra_records`, generated from `flake.lib.meshRecords`; nothing on `tailscale0` answers port 53, so the mesh requirement on the name services is unchanged and this change carries no delta of it. Item 5's port 53 and item 6's split DNS are superseded.
13. The key generator lands with its `flake.secretRotation` entry; the credentials table adds caddy's new ACME account key, the database's recovery cost, and the relay's `verify_clients`.
14. The forwarding obligation covers every forwarding sysctl and networkd key and the routing-features value, and states what it cannot see; the runtime test reads the running node.
15. The tailnet refusal is added in caddy's site generator, so a later site is refused by default, and the obligation checks it.
16. Macs are not tailnet devices in this change: trusting a root and installing Tailscale's network extension are system-level effects that need a darwin clone test first.
17. The behavioral spec designates the tailnet server, tailnet client and the fleet's root certificate and keeps host names in scenarios; one-sided properties moved from the interface spec into the design's obligation.
18. This change archives only after `migrate-mesh-to-tincr`, whose A128 and overlay designations it relies on.

## Revision: every fleet host on the tailnet

The operator chose the whole fleet: every NixOS and nix-darwin host joins the tailnet as well as tincr, tincr stays primary, and phones and tablets that cannot run tincr join too.
He asked for a better architecture than that if one exists.

19. Alternatives weighed: the first revision's gateway-only scope (replaced by his choice); one or two subnet routers carrying the mesh /64 into the tailnet (no per-host join, but forwarding, translation and no host identity on the tailnet; rejected); the tailnet replacing tincr (rejected, tincr stays primary). Every host on the tailnet with tincr primary is kept.
20. Packaging moves to a clan service with roles `server` and `peer`, membership by tincr's inventory filter, because the service now has roles on many hosts.
21. Joining: headscale issues keys only itself, and every fleet that runs it pastes a server-issued key into a secret. Here the operator registers each host once instead, with no stored key, so hosts can join before the standing-credentials decision; a fleet key and per-host keys stay as options.
22. tailscaled's configuration file (`--config`) sets the login server and every preference declaratively without a key, which `extraUpFlags` cannot; on darwin it is added by overriding nix-darwin's launchd arguments, with `--tun=utun20` so tailscaled never takes tincr's `utun10` (mesh owner).
23. tincr stays primary by no accepted routes on any host, cinnabar included, no other advertised route, no exit node (mesh owner), no forwarding or translation; on Linux an accepted route would otherwise win through table 52, on macOS by longest prefix.
24. NixOS hosts keep netfilter off with their own firewall as the boundary; on darwin there is no such firewall and the policy is the only boundary, stated as such (mesh owner); each host's tailnet ports come from the inventory and generate both its firewall and the policy.
25. Names: MagicDNS with no default resolver; the base domain is the operator's choice between `ts.vanixiets.internal` (the mesh owner accepts it with a `ts` label reservation) and `vanixiets-tailnet.internal` (the mesh owner's preference); macOS picks the most specific resolver file, which removes the risk the mesh owner raised for the subdomain.
26. Macs join only after a darwin clone test; nobody types a secret on a Mac.
27. Prior art read: sini/nix-config (operator-side generator creating a reusable key, darwin `tailscale up` in activation, `/etc/resolver/ts.<domain>`), SBEE-Lab/infra, onixcomputer/onix-core, mulatta/dots (`ts.<domain>` base domain), T0PSH31F/NFP.
28. Review of the whole-fleet design: `uplinks` moves to the host registry, accepted by the mesh owner as a field added in its own change once this change is approved, with an assertion that a NixOS member has uplinks exactly when it has endpoints; `tailnetPorts` and the server role's machine are checked against the registry by `host-list-keys`; the server's tag is derived from the role's member.
29. `AcceptDNS` follows the host's resolver capability, `services.resolved.enable` on NixOS, which evaluated true on cinnabar and magnetite, because tailscaled keeps its resolver to its own domains only with systemd-resolved, NetworkManager or macOS.
30. Registration is the pinned version's register command under the user `fleet`, then `headscale nodes tag`; no expiry comes from the server's `node.expiry = "0s"`, checked, not from tagging.
31. Each peer's `Hostname` is its registry name, and the base domain is derived from the fleet domain.
32. nix-darwin wraps the launchd `command` in `/bin/sh -c`, so the override replaces `command`; a fixed tun number is unconfirmed on macOS, with the bare `utun` as the fallback.
33. The runtime test is medium and unmeasured; the darwin policy grants a Mac exactly its ports, `RunSSHServer` is off on Macs, and the clone test shows an undeclared port refused.
34. Q1 answered: tailnet names are under `vanixiets-tailnet.internal`. Two observations settled it: no fleet CA carries X.509 name constraints, so one name tree buys nothing on the certificate side; and macOS's choice of the resolver file with the most matching labels is documented in `resolver(5)` and in Apple's published mDNSResponder (`BetterMatchForName`) but not observed on a fleet Mac. Disjoint zones make neither matter, and the mesh contract keeps no `ts` reservation.
35. ZeroTier is not retired yet: tincr, the tailnet and ZeroTier run side by side, and ZeroTier is turned off only after uses have moved to tincr and the tailnet has been shown to work. So acceptance is a soak on the real fleet with ZeroTier up (D15), and nothing here assumes ZeroTier is gone. tailscaled offers no endpoint on interfaces named `zt*` and offers unique local addresses only when a host has nothing else, but ZeroTier's IPv4 network `10.147.17.0/24` is private IPv4 and on a Mac sits on `feth` (stibnite has `10.147.17.83` on `feth2256`), so Mac paths may run inside ZeroTier; tailscaled cannot skip one interface, so each such Mac gets a window with ZeroTier stopped on it alone, and riding ZeroTier is accepted until its retirement. A Mac laptop's sleep, wake and roaming is part of the soak.

## Facts that shaped the decisions

- headscale with no policy, or a policy with neither `acls` nor `grants`, allows all traffic; once either key is present, unmatched traffic is denied (`hscontrol/policy/v2/filter.go`, `docs/ref/policy.md`).
- Policy rules match source identities and destination addresses and ports only; nothing matches an HTTP host name (`tailcfg.FilterRule`).
  Admitting cinnabar's 443 therefore admits every caddy site on cinnabar, including `omnigraph`, which proxies to magnetite, unless caddy refuses tailnet sources on the sites not admitted.
- The noise and DERP private keys are created on first start if absent (`hscontrol/app.go` `readOrCreatePrivateKey`); nodes, users, keys and route approvals live only in `db.sqlite`.
- Routes need approval on the server as well as advertisement (`docs/ref/routes.md`); the client accepts a /128.
- Clients check the control server's certificate against the system root pool (`net/tlsdial`); on iOS a manually installed root is trusted for TLS only after "Enable full trust" (Apple support 102390).
- Embedded DERP needs `https://` on 443 and UDP 3478; `derp.urls = []` is supported.
- The nixpkgs tailscale module has `authKeyFile` but no login-server option, and its `extraUpFlags` apply only at first login; `useRoutingFeatures = "server"` turns IP forwarding on.
- Node registration at 0.29 is `headscale nodes register --user <user> --key <key>`; development 0.30 renames it `headscale auth register --user <user> --auth-id <id>`.
