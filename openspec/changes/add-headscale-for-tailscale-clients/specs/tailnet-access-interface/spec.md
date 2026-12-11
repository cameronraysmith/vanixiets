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

A registered tailnet device's DNS SHALL answer `<label>.vanixiets.internal` with cinnabar's overlay address for each admitted label (`ntfy` and `matrix` at first), and SHALL answer no other name under `vanixiets.internal`; tailnet device names SHALL be under `vanixiets-tailnet.internal`.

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
