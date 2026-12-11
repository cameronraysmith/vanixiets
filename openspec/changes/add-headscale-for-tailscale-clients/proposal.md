## Why

The tincr mesh admits only machines that can run tincr: the NixOS hosts, the Macs, and an Android phone through tincapp.
An iPhone, an iPad, an Apple TV, a Windows machine or another person's phone cannot reach a fleet service such as ntfy or Matrix at all.
A self-hosted headscale on cinnabar lets those devices use the stock Tailscale apps to reach a chosen set of services on cinnabar by their canonical names, under a default-deny policy, while tincr stays the fleet's only overlay network and no fleet host joins the tailnet.

## What Changes

This change is a design; nothing in it is built until the operator answers its open questions and decides on standing credentials.

**Devices without a tincr client**
- From: such a device has no path to any fleet service.
- To: a device the operator admits to a tailnet coordinated by headscale on cinnabar reaches the services the tailnet policy admits on cinnabar, by their `vanixiets.internal` names.
- Reason: the tincr mesh has no client for these platforms.
- Impact: additive; no fleet host, Mac or phone on the mesh changes.

**cinnabar**
- From: cinnabar serves its caddy sites on the mesh only.
- To: cinnabar also runs headscale with an embedded relay behind a public caddy site, and tailscaled advertising only its own overlay address, with no forwarding, no address translation and its own firewall rules off; headscale answers the admitted services' names; caddy refuses tailnet sources on every site not admitted.
- Reason: cinnabar has a public address and already hosts the services the tailnet is for.
- Impact: new public ports on cinnabar (TCP 80 and 443, UDP 3478) and a new interface, `tailscale0`, on which only TCP 443 is opened; the mesh contract is read and not changed.

## Capabilities

### New Capabilities

- `tailnet-access` (stratum: `behavioral`): which devices may reach which fleet services through the tailnet, that the tailnet gives no path to any other overlay member, that only the operator admits a device, and that the overlay network does not depend on the tailnet.
- `tailnet-access-interface` (stratum: `interface`): what a tailnet device can observe of the fleet: the control server's address and certificate, the one route it is given, the relay list, the names it is answered and their addresses, which ports on cinnabar answer it, and which sites refuse it.
  Trust boundary: headscale is trusted to admit only devices the operator registered and to distribute the policy; each Tailscale client is trusted to enforce the policy it receives, which is the only enforcement on the device side, and cinnabar's firewall and caddy are the enforcement on the server side.
  Nothing here authenticates the person holding an admitted device, protects a service from a compromised admitted device beyond what the policy and caddy allow, or keeps the tailnet's existence or membership from the relay's operator, which is cinnabar itself.
  Traffic between a device and cinnabar is end-to-end encrypted by WireGuard whether it passes directly or through the relay.

### Modified Capabilities

- `world-assumptions` (stratum: `world`): adds A718–A723 (Tailscale clients accept a self-hosted control server and trust the operating system's roots; headscale's default-allow and default-deny policy semantics; policy rules match addresses and ports only; iOS trusts a manually installed root only after full trust is enabled; Android runs one VPN at a time; headscale's registrations live only in its database) and the designation records for the tailnet terms. Renumbered at close-out if another change has taken the numbers.

## Impact

- New, when built: `modules/nixos/headscale.nix` (headscale, cinnabar's tailscaled, the public caddy site, the `tailscale0` firewall, the policy file, the `headscale-keys` generator and its `flake.secretRotation` entry), imported by `modules/machines/nixos/cinnabar/default.nix`; a `headscale` CNAME in `modules/terranix/cloudflare.nix`; a runtime test `vmTests.x86_64-linux.headscale-tailnet` with its size-class entries; a fleet obligation on cinnabar's tailnet settings.
- Changed, when built: `modules/machines/nixos/cinnabar/caddy.nix`, whose site generator refuses tailnet sources on every site not admitted.
- Vars, after the standing-credentials decision: the noise and relay private keys of headscale on cinnabar; optionally a kanidm client secret.
- Devices: each tailnet device installs caddy's root certificate and the Tailscale app, and is registered by the operator.
- Unchanged: the tincr mesh, its registry fields, its zone, its certificate subjects, every other host.
- Out of scope: fleet hosts and Macs on the tailnet, exit nodes, Tailscale SSH, burst nodes, replacing tincr.
