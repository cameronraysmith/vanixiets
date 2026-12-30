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
- Between hosts the policy admits only echo requests.
  A registered phone reaches only the service labels in `admitted`, at an address on which Caddy serves nothing else.
- headscale writes the policy, so a host does not rely on it.
  On NixOS a firewall chain of its own, `tailnet-guard`, judges what arrives on `tailscale0` before the host's open ports do, and admits echo requests, and on the server TCP 443 of the phones' address.
  A Mac has `ShieldsUp`: it shows as a member and refuses every incoming connection, echo requests included.
  No host takes routes, names, an exit node or Tailscale SSH from the tailnet.
- A phone has no such lock of ours, which is why "Allow incoming connections" is turned off on it.
- The server makes its keys at its first start, in `/var/lib/headscale`, with the list of members.
  Losing that directory means registering every host and phone again.
  The mesh does not depend on it.

## Registering

A host: run `sudo tailnet-join` on it, and on the server, as root, the line it prints.

A phone: in the Tailscale app choose a custom control server and enter the server's address, then run on the server, as root, `tailnet-register phone <user> <id>` with the last part of the address the app opens.
The phone must trust the fleet's root certificate to open the services.
In the app's settings turn "Allow incoming connections" off.

`headscale nodes list` shows the members, and `headscale nodes delete --identifier <id>` removes one.
