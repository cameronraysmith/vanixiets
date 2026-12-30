## ADDED Requirements

### Requirement: The control server answers at one public URL with a publicly trusted certificate

The control server SHALL be reachable at `https://headscale.scientistexperience.net` on TCP 443 with a certificate that chains to a public root, and its relay's STUN service on UDP 3478 at the same name; cinnabar SHALL answer no other port of its public addresses for the tailnet.

**Relies on**: A718.
**Trust boundary**: a client that reaches this URL is trusted to be talking to the fleet's control server only as far as the public certificate system is; nothing here pins the server's key on the device.

#### Scenario: A client off the fleet connects

- **WHEN** `curl -sI https://headscale.scientistexperience.net/health` runs from a machine outside the fleet
- **THEN** it answers 200 and the certificate verifies against the machine's public roots

### Requirement: A tailnet device is given exactly one route, to the admitted services' address

The network map a registered tailnet device receives SHALL contain exactly one subnet route, `flake.lib.tailnet.serviceAddress` as a /128, and SHALL list only the fleet's relay in its relay map.

#### Scenario: A device's network map is read

- **WHEN** a registered client's `tailscale status --json` and `tailscale netcheck` are read
- **THEN** the only subnet route is that address with prefix length 128, and the only relay region is cinnabar's

### Requirement: A tailnet device is answered only the admitted services' names

A registered tailnet device's DNS SHALL answer `<label>.sciexp.internal` and `<label>.vanixiets.internal` with the admitted services' address for each admitted label (`ntfy` and `matrix` at first), and SHALL answer no other name under either zone; tailnet member names SHALL be under `sciexp-tailnet.internal`.

**Relies on**: A128 (`.internal` is reserved for private use), A727.

#### Scenario: Admitted and other names are looked up

- **WHEN** a registered client resolves `ntfy.sciexp.internal`, `omnigraph.vanixiets.internal` and `magnetite.vanixiets.internal`
- **THEN** only the first answers, with the admitted services' address

### Requirement: From a tailnet source, cinnabar answers only the admitted services

A connection from a tailnet source to cinnabar SHALL be accepted only on TCP 443 of the admitted services' address, where only the admitted sites are served.

**Trust boundary**: enforced by cinnabar itself, whatever policy the control server gives out; holds for cinnabar's deployed configuration and not for one changed on the running host by hand.

#### Scenario: Other ports, addresses and sites are tried

- **WHEN** a registered client opens TCP 22 and TCP 443 at cinnabar's tailnet address, and TCP 22 and TCP 80 at the admitted services' address
- **THEN** no connection is made

#### Scenario: A site that is not admitted is asked for by name

- **WHEN** a registered client requests `https://omnigraph.vanixiets.internal` at the admitted services' address
- **THEN** it gets an empty answer or none, and the request does not reach that service

#### Scenario: The policy admits everything

- **WHEN** the control server gives out a policy that lets every member open every port
- **THEN** cinnabar still answers only the admitted services

### Requirement: Nothing beyond cinnabar is reachable from a tailnet source

No packet from a tailnet source SHALL be delivered to any overlay address.

#### Scenario: Another member's overlay address is tried

- **WHEN** a registered client sends to magnetite's overlay address
- **THEN** nothing is delivered and no reply comes back

### Requirement: A fleet host takes no route, no name and no exit node from the tailnet

On every peer of the headscale instance, `tailscale debug prefs` SHALL show `RouteAll` and `CorpDNS` false and no exit node, and `AdvertiseRoutes` empty on every host but cinnabar and exactly the admitted services' address as a /128 there.

**Relies on**: A726.

#### Scenario: A host's route to cinnabar is read

- **WHEN** `ip route get <cinnabar's overlay address>` runs on a NixOS peer, or `route -n get <cinnabar's overlay address>` on a darwin peer
- **THEN** the interface named is the mesh interface, `tinc-vanixiets` or `utun10`

### Requirement: A peer answers a tailnet source with echo replies and, as an ssh target, sshd at most

A NixOS peer other than the server SHALL answer only echo requests from a tailnet source.
A peer that the server's `sshTargets` names SHALL also answer TCP 22 at its own tailnet address.
A darwin peer SHALL answer nothing.
This holds whatever policy the control server gives out.

**Trust boundary**: on a NixOS peer, enforced by the peer's own firewall; on a darwin peer, by its own client, which refuses every incoming connection.

#### Scenario: A port that is open on every interface is tried

- **WHEN** a peer's firewall opens a port other than 22 on every interface
- **AND** another member opens that port at the peer's tailnet address
- **THEN** no connection is made
