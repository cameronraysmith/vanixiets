## Why

The tincr mesh admits only machines that can run tincr, so an iPhone, an iPad or a Windows machine cannot reach a fleet service at all, and no fleet host has an identity that Tailscale-integrated tools can use.
A self-hosted headscale on cinnabar coordinates a second network, a tailnet, that every NixOS and nix-darwin host and the operator's phones and tablets join, while tincr stays the primary network between hosts and nothing on it depends on the tailnet.

## What Changes

A clan service `headscale` runs the control server on cinnabar and a client on every host.

**Every NixOS and nix-darwin host**
- From: a host is reached only over tincr and the public internet.
- To: every enrolled NixOS and nix-darwin host that runs also has tailscaled, declared from the clan inventory and registered once on the operator's word; it takes no route, no name and no exit node from the tailnet and refuses every connection from it, echo requests on NixOS excepted.
- Reason: the operator wants every host on the tailnet beside tincr.
- Impact: every host's closure changes; a second daemon and interface on every host.

**Phones and tablets**
- From: a device that cannot run tincr has no path to any fleet service, and one that can has only tincr.
- To: a phone or tablet the operator registers reaches ntfy and Matrix on cinnabar by their `sciexp.internal` and `vanixiets.internal` names, and nothing else.
- Reason: the tincr mesh has no client for some platforms.
- Impact: additive; a phone that runs tincr stays on it and has the tailnet as a second way.

**cinnabar**
- From: cinnabar serves its caddy sites on the mesh only.
- To: cinnabar also runs headscale with an embedded relay, which answers the internet itself and not through caddy, and offers registered devices ntfy and Matrix at an address on which caddy serves nothing else.
- Reason: cinnabar has a public address and already hosts the services devices are for; caddy can read the key of the root certificate our devices trust, so it stays off the internet.
- Impact: new public ports on cinnabar's IPv4 address (TCP 443 and UDP 3478).

**Names**
- From: hosts and services are named only under `vanixiets.internal`, from the registry.
- To: tailnet names come from headscale under `sciexp-tailnet.internal`, a zone beside the others, which are unchanged.
- Reason: tailnet addresses are assigned at registration and cannot come from the registry.
- Impact: none on the mesh registry; the two zones are disjoint.

## Capabilities

### New Capabilities

- `tailnet-access` (stratum: `behavioral`): which hosts and devices are on the tailnet, that only the operator admits them, that the overlay network stays the path between overlay members and does not depend on the tailnet, which tailnet connections a host accepts, and which services devices reach.
- `tailnet-access-interface` (stratum: `interface`): what a tailnet client can observe: the control server's address and certificate, each peer's routes and exit-node state, the route to the admitted services' address, the tailnet resolver's names, what each peer answers, the relay list.
  Trust boundary: headscale is trusted to admit only what was registered; no host relies on it for what it accepts: each NixOS host's firewall and each Mac's own client refuse on the receiving side, whatever policy headscale gives out.
  Nothing here authenticates the person holding an admitted device, protects a host from a compromised tailnet member beyond what the policy and that host's firewall allow, or hides the tailnet's membership from the control server's host, cinnabar.
  Traffic between members is end-to-end encrypted by WireGuard, directly or through the relay.

### Modified Capabilities

- `world-assumptions` (stratum: `world`): adds A718–A729 (Tailscale clients and a self-hosted control server; headscale's policy semantics; address-and-port rules; iOS root trust; one VPN at a time on Android; headscale's registrations and keys; server-issued keys only; policy-filtered routes; an accepted route's precedence; the client's split DNS; macOS resolver-file precedence; members during a control-server outage) and the designation records for the tailnet terms. Renumbered at close-out if another change has taken the numbers.

## Impact

- New: `modules/clan/services/headscale/` and its instance `modules/clan/inventory/services/headscale.nix`; the runtime test `vmTests.x86_64-linux.headscale` with its size-class entries; an `A` record for `headscale` in `modules/terranix/cloudflare.nix`.
- Changed: `modules/lib/topology-facts.nix` declares cinnabar's two public ports.
- Vars: none; headscale makes its own keys at its first start.
- Mesh contract: unchanged.
- Out of scope: replacing tincr, the tailnet as a deploy path, exit nodes, burst nodes, blackphos.
