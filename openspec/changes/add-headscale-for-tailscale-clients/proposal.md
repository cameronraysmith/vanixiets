## Why

The tincr mesh admits only machines that can run tincr, so an iPhone, an iPad or a Windows machine cannot reach a fleet service at all, and no fleet host has an identity that Tailscale-integrated tools can use.
A self-hosted headscale on cinnabar coordinates a second network, a tailnet, that every NixOS and nix-darwin host and the operator's phones and tablets join, while tincr stays the primary network between hosts and nothing on it depends on the tailnet.

## What Changes

This change is a design; nothing in it is built until the operator answers its open questions, and its server keys wait on the standing-credentials decision unless he takes their interim.

**Every NixOS and nix-darwin host**
- From: a host is reached only over tincr and the public internet.
- To: every enrolled NixOS and nix-darwin host also runs tailscaled, declared from the clan inventory, registered once by the operator, reachable over the tailnet only at the ports the inventory names for it (none by default), taking no tailnet route and no exit node, so traffic to overlay addresses stays on tincr.
- Reason: the operator wants every host on the tailnet beside tincr.
- Impact: every host's closure changes; a second daemon and interface on every host; on NixOS the host's own firewall bounds the tailnet, on darwin only the policy does; each Mac waits on a darwin clone test.

**Devices without a tincr client**
- From: such a device has no path to any fleet service.
- To: a phone or tablet the operator registers reaches ntfy and Matrix on cinnabar by their `vanixiets.internal` names, and nothing else.
- Reason: the tincr mesh has no client for these platforms.
- Impact: additive.

**cinnabar**
- From: cinnabar serves its caddy sites on the mesh only.
- To: cinnabar also runs headscale with an embedded relay behind a public caddy site, advertises only its own overlay address to devices, and refuses tailnet sources on every caddy site not admitted.
- Reason: cinnabar has a public address and already hosts the services devices are for.
- Impact: new public ports on cinnabar (TCP 80 and 443, UDP 3478 and 41641).

**Names**
- From: hosts and services are named only under `vanixiets.internal`, from the registry.
- To: tailnet names come from headscale under a base domain, `ts.vanixiets.internal` or `vanixiets-tailnet.internal` as the operator chooses; `vanixiets.internal` is unchanged.
- Reason: tailnet addresses are assigned at registration and cannot come from the registry.
- Impact: with `ts.vanixiets.internal`, the mesh registry gains an assertion reserving the label `ts`, made by the mesh change's owner.

## Capabilities

### New Capabilities

- `tailnet-access` (stratum: `behavioral`): which hosts and devices are on the tailnet, that only the operator admits them, that the overlay network stays the path between overlay members and does not depend on the tailnet, which tailnet connections a host accepts, and which services devices reach.
- `tailnet-access-interface` (stratum: `interface`): what a tailnet client can observe: the control server's address and certificate, each peer's routes and exit-node state, the route to cinnabar's overlay address from each host, the tailnet resolver's domains, the ports each peer answers, the sites that refuse tailnet sources, the relay list.
  Trust boundary: headscale is trusted to admit only what the operator registered and to distribute the policy; each Tailscale client is trusted to enforce the policy it receives; each NixOS host's firewall and cinnabar's caddy enforce on the receiving side, and a Mac has no receiving-side enforcement beyond the client's.
  Nothing here authenticates the person holding an admitted device, protects a host from a compromised tailnet member beyond what the policy and that host's firewall allow, or hides the tailnet's membership from the control server's host, cinnabar.
  Traffic between members is end-to-end encrypted by WireGuard, directly or through the relay.

### Modified Capabilities

- `world-assumptions` (stratum: `world`): adds A718–A729 (Tailscale clients and a self-hosted control server; headscale's policy semantics; address-and-port rules; iOS root trust; one VPN at a time on Android; headscale's registrations and keys; server-issued keys only; policy-filtered routes; an accepted route's precedence; the client's split DNS; macOS resolver-file precedence; members during a control-server outage) and the designation records for the tailnet terms. Renumbered at close-out if another change has taken the numbers.

## Impact

- New, when built: `modules/clan/services/headscale/` (roles `server` and `peer`, README, policy generator, darwin launchd override) and its instance `modules/clan/inventory/services/headscale.nix`; a `headscale` CNAME in `modules/terranix/cloudflare.nix`; the obligations `tailnetPeerObligations` and `tailnetServerObligations`; the runtime test `vmTests.x86_64-linux.headscale-tailnet` and the darwin clone test `tailnet-peer`, with their size-class entries.
- Changed, when built: `modules/machines/nixos/cinnabar/caddy.nix` (the site generator refuses tailnet sources on sites not admitted).
- Vars, after the standing-credentials decision: headscale's noise and relay keys on cinnabar; a fleet pre-authentication key only if the operator chooses one.
- Mesh contract: unchanged, except the `ts` label reservation if `ts.vanixiets.internal` is chosen.
- Out of scope: replacing tincr, the tailnet as a deploy path, exit nodes, burst nodes, blackphos.
