## ADDED Requirements

### Requirement: The control server answers at one public URL with a publicly trusted certificate

The control server SHALL be reachable at `https://headscale.scientistexperience.net` on TCP 443 with a certificate that chains to a public root, and its relay's STUN service on UDP 3478 at the same name.

**Relies on**: A718.
**Trust boundary**: a client that reaches this URL is trusted to be talking to the fleet's control server only as far as the public certificate system is; nothing here pins the server's key on the device.

#### Scenario: A client off the fleet connects

- **WHEN** `curl -sI https://headscale.scientistexperience.net/health` runs from a machine outside the fleet
- **THEN** it answers 200 and the certificate verifies against the machine's public roots

### Requirement: A tailnet device is given exactly one route, to the tailnet server's overlay address

The network map a registered tailnet device receives SHALL contain exactly one subnet route, `flake.lib.hosts.cinnabar.address` as a /128, and SHALL list only the fleet's relay in its relay map.

#### Scenario: A device's network map is read

- **WHEN** a registered client's `tailscale status --json` and `tailscale netcheck` are read
- **THEN** the only subnet route is cinnabar's overlay address with prefix length 128, and the only relay region is cinnabar's

### Requirement: A tailnet device is answered only the admitted services' names

A registered tailnet device's DNS SHALL answer `<label>.vanixiets.internal` with cinnabar's overlay address for each admitted label (`ntfy` and `matrix` at first), and SHALL answer no other name under `vanixiets.internal`; tailnet member names SHALL be under the base domain derived from the fleet domain, whose choice is open (design Q1).

**Relies on**: A128 (`.internal` is reserved for private use).

#### Scenario: Admitted and other names are looked up

- **WHEN** a registered client resolves `ntfy.vanixiets.internal`, `omnigraph.vanixiets.internal` and `magnetite.vanixiets.internal`
- **THEN** only the first answers, with cinnabar's overlay address

### Requirement: From a tailnet source, cinnabar answers only TCP 443

A connection from a tailnet source address to cinnabar, at its overlay address or its tailnet address, SHALL be accepted only on TCP 443.

**Trust boundary**: enforced by cinnabar itself, independent of the policy a client enforces; holds for cinnabar's deployed configuration and not for one changed on the running host by hand.

#### Scenario: Other ports are tried

- **WHEN** a registered client opens TCP 22, TCP 8776, TCP 53 and UDP 53 at cinnabar's overlay address and at its tailnet address
- **THEN** none is accepted

### Requirement: Sites that are not admitted refuse tailnet sources

Every HTTPS site cinnabar serves under `vanixiets.internal` other than the admitted ones SHALL answer 403 to a request from a tailnet source address.

**Relies on**: A720.

#### Scenario: A tailnet source opens omnigraph

- **WHEN** a registered client requests `https://omnigraph.vanixiets.internal`
- **THEN** the answer is 403

### Requirement: Nothing beyond cinnabar is reachable from a tailnet source

No packet from a tailnet source address SHALL be delivered to any overlay address other than cinnabar's.

#### Scenario: Another member's overlay address is tried

- **WHEN** a registered client sends to magnetite's overlay address
- **THEN** nothing is delivered and no reply comes back

### Requirement: A fleet host takes no tailnet route and no exit node

On every peer of the headscale instance, `tailscale debug prefs` SHALL show `RouteAll` false and no exit node, and `AdvertiseRoutes` empty on every host but cinnabar and exactly cinnabar's overlay address as a /128 there.

**Relies on**: A726.

#### Scenario: A host's route to cinnabar is read

- **WHEN** `ip route get <cinnabar's overlay address>` runs on a NixOS peer, or `route -n get <cinnabar's overlay address>` on a darwin peer
- **THEN** the interface named is the mesh interface, `tinc-vanixiets` or `utun10`

### Requirement: Tailnet names are under the base domain, resolved only by the tailnet resolver

A peer SHALL resolve every registered member's tailnet name `<host>.<base domain>` through 100.100.100.100, and SHALL send no name outside the base domain and the tailnet's reverse zones to it.

**Relies on**: A727, A728.

#### Scenario: A peer's resolver configuration is read

- **WHEN** `resolvectl status tailscale0` runs on a NixOS peer, or `scutil --dns` on a darwin peer
- **THEN** the tailnet resolver serves only the base domain and the tailnet's reverse zones, with no default route on Linux, and `vanixiets.internal` still goes to the mesh resolvers

### Requirement: A peer answers tailnet sources only at its declared tailnet ports

A connection from a tailnet source to a peer's tailnet address SHALL be accepted only at a port the peer's `tailnetPorts` setting names, from a source that entry allows.

**Trust boundary**: on a NixOS peer, enforced by the peer's own firewall; on a darwin peer, only by the policy the connecting client enforces.

#### Scenario: Declared and undeclared ports are tried

- **WHEN** an allowed source opens a declared port and an undeclared port on a peer
- **THEN** only the declared port answers
