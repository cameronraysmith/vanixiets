# headscale

A tailnet beside the tincr mesh: [headscale](https://headscale.net), an open implementation of Tailscale's control server, on the machine in the `server` role, and `tailscaled` on every machine in the `peer` role.
The mesh stays the main network everywhere, and the tailnet is a second way beside it: what is offered on the tailnet is offered on the mesh too, unless a third party's integration supports Tailscale alone.
No host takes a route or a resolver from the tailnet, so traffic to a mesh address never moves onto it.

## Trust boundary

- headscale alone answers the internet, on TCP 443 and UDP 3478 of one IPv4 address, as its own user and with a public certificate it obtains itself.
  Caddy, which can read the key of the root certificate our devices trust, does not listen there.
- The unit cannot reach the host's loopback services or a private network.
- Anybody can ask to join, and nobody is a member until root on the server registers them.
  No key that admits a machine is stored anywhere.
- Between hosts the policy admits echo requests, and ssh to the hosts in `sshTargets`.
- A registered phone reaches the service labels in `admitted`, at an address on which Caddy serves only them.
- headscale writes the policy, so a host does not rely on it.

A phone has no lock of its own against the tailnet.
That is why "Allow incoming connections" is turned off on it.

On NixOS a firewall chain of its own, `tailnet-guard`, judges what arrives on `tailscale0` before the host's open ports do.
It admits echo requests, and two ports:

- on the server, TCP 443 of the phones' address;
- on an ssh target, TCP 22 of its own tailnet address.

The chain cannot tell who asks for port 22, because members get their addresses from headscale.
A stranger who took over headscale could therefore reach a target's sshd, where they still need a login key.

A Mac has `ShieldsUp`: it shows as a member and refuses every incoming connection, echo requests included.
No host takes routes, names, an exit node or Tailscale SSH from the tailnet.

The server makes its keys at its first start, in `/var/lib/headscale`, with the list of members.
Losing that directory means registering every host and phone again.
The mesh does not depend on it.

## Operations

The runbook `packages/docs/src/content/docs/development/operations/tailnet.md` says how to close the tailnet by hand, register a host or a phone, remove a member, and start again after a reinstall.
