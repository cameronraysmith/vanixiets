## ADDED Requirements

### Requirement: A tailnet device reaches each admitted service by its canonical name

A tailnet device SHALL reach every admitted service by the same canonical name an overlay member uses, without joining the overlay network and with nothing installed on it beyond a tailnet client and the fleet's root certificate.

**Relies on**: A718 (a tailnet client accepts the fleet's control server), A721 (an iOS device trusts the fleet's root certificate only after full trust is enabled).
**Scope**: admitted services hosted on the tailnet server; a service on another overlay member is not reachable from the tailnet.

#### Scenario: A person opens the notification service from an iPhone

- **WHEN** a registered iPhone that trusts the fleet's root certificate opens `https://ntfy.sciexp.internal`
- **THEN** the notification service answers, and the iPhone accepts the certificate it presents

### Requirement: The tailnet refuses everything the tailnet policy does not admit

A tailnet device SHALL be refused every address and port the tailnet policy does not admit and every service on the tailnet server that is not an admitted service, SHALL learn no canonical name other than those of the admitted services, and SHALL NOT reach another tailnet device.

**Relies on**: A719 (unmatched traffic is denied once the policy has rules), A720 (rules cannot tell two web sites on one address apart, which is why the tailnet server also refuses services that are not admitted).

#### Scenario: A service that is not admitted is opened

- **WHEN** a registered tailnet device opens `https://omnigraph.vanixiets.internal` on cinnabar
- **THEN** the request is refused

#### Scenario: A remote login is tried on the tailnet server

- **WHEN** a registered tailnet device opens a remote-login connection to cinnabar
- **THEN** no connection is made

#### Scenario: Another member's name is looked up

- **WHEN** a registered tailnet device looks up `magnetite.vanixiets.internal`
- **THEN** it gets no address

#### Scenario: One tailnet device tries another

- **WHEN** one registered tailnet device opens any port on another
- **THEN** no connection is made

### Requirement: The tailnet gives no path to any other overlay member

No tailnet device SHALL reach any overlay member other than the tailnet server, at any address or port, through the tailnet.

**Reason**: the overlay network trusts every member to carry other members' packets, and a tailnet device is not a member.

#### Scenario: A tailnet device tries another overlay member

- **WHEN** a registered tailnet device opens a port on magnetite's overlay address
- **THEN** no connection is made

### Requirement: Only the operator admits to the tailnet

A device or host SHALL join the tailnet only when the operator registers it, and SHALL leave it when the operator removes it.

#### Scenario: A device asks to join

- **WHEN** a device points its tailnet client at the control server
- **THEN** it reaches nothing until the operator registers it

#### Scenario: A host is deployed with the tailnet

- **WHEN** a host is first deployed as a tailnet member host
- **THEN** it reaches nothing over the tailnet until the operator registers it, and no secret is entered on it

### Requirement: Every NixOS and nix-darwin host the fleet enrols is a tailnet member host

Every host, in the fleet sense, that the fleet enrols and that runs NixOS or nix-darwin SHALL be a tailnet member host once deployed and registered, and phones SHALL NOT be tailnet member hosts.

#### Scenario: Two hosts find each other on the tailnet

- **WHEN** pyrite and magnetite are both registered
- **THEN** each resolves the other's tailnet name and the tailnet lists both

### Requirement: The overlay network stays the path between overlay members

Traffic from a tailnet member host to any overlay member's overlay address SHALL travel over the overlay network, never over the tailnet.

**Relies on**: A725 and A726 (an accepted route would draw such traffic onto the tailnet).

#### Scenario: A host opens a service on the tailnet server

- **WHEN** pyrite opens `https://ntfy.vanixiets.internal` while both networks are up
- **THEN** the connection travels over the overlay network

### Requirement: A tailnet member host answers only echo requests and remote logins to a server

A tailnet member host SHALL refuse every connection arriving over the tailnet, whatever the tailnet policy admits, with three exceptions:

- a NixOS host answers echo requests;
- cinnabar, magnetite and pyrite answer remote logins;
- the tailnet server serves the admitted services to tailnet devices.

**Reason**: the control server that hands out the tailnet policy answers the internet, so a host does not rely on it.

#### Scenario: A remote login is tried over the tailnet

- **WHEN** a tailnet member host opens a remote-login connection to pyrite over the tailnet
- **THEN** pyrite's sshd answers and asks for a login key

#### Scenario: A remote login to a Mac is tried over the tailnet

- **WHEN** a tailnet member host opens a remote-login connection to stibnite over the tailnet
- **THEN** no connection is made

#### Scenario: A device tries a remote login

- **WHEN** a registered phone opens a remote-login connection to pyrite over the tailnet
- **THEN** no connection is made

#### Scenario: The tailnet policy admits everything

- **WHEN** the control server hands out a policy that admits every connection
- **THEN** no port of a tailnet member host answers but remote login on cinnabar, magnetite and pyrite

### Requirement: The overlay network does not depend on the tailnet

Every overlay member SHALL reach every other overlay member and every service on the overlay network whether the control server and the relay are running or not.

#### Scenario: The control server is stopped

- **WHEN** the control server and the relay on cinnabar are stopped for a bounded window
- **THEN** pyrite still opens `https://ntfy.vanixiets.internal` over the overlay network

### Requirement: Tailnet traffic is relayed only by the fleet

Tailnet traffic that cannot pass directly SHALL be relayed only through the fleet's own relay.

#### Scenario: A device behind a restrictive network

- **WHEN** a registered device cannot reach the tailnet server directly
- **THEN** its traffic passes through the fleet's relay and through no relay outside the fleet
