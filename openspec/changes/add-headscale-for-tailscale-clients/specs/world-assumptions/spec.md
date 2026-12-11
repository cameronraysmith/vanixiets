## ADDED Requirements

### Requirement: A718 — A Tailscale client accepts a self-hosted control server and trusts it through the operating system's roots

It is true of Tailscale's clients on iOS, tvOS, macOS, Android, Windows and Linux, independent of what this fleet builds, that each can be pointed at a control server other than Tailscale's and accepts its certificate when the certificate chains to a root the operating system trusts.
**Scope**: whether the iOS client accepts a control server over plain HTTP is not determined.
A requirement relying on this assumption SHALL name it.

#### Scenario: Read in headscale's and Tailscale's sources

- **WHEN** headscale's `docs/usage/connect/apple.md` and `docs/usage/connect/android.md` and Tailscale's `net/tlsdial/tlsdial.go` were read
- **THEN** they described `Use custom coordination server` on iOS, an alternate coordination server on tvOS and Android, `--login-server` on macOS and Linux, and a certificate check against the system root pool, then extra roots, then built-in Let's Encrypt roots

#### Scenario: A client stops accepting another control server or another root

- **WHEN** a Tailscale client on one of these platforms offers no way to name another control server, or refuses a certificate that chains to a root its operating system trusts
- **THEN** this assumption is void for that platform, and the requirements relying on it lose their discharge for devices on it

### Requirement: A719 — headscale allows all traffic without a policy, and denies unmatched traffic once a policy has rules

It is true of headscale, independent of what this fleet builds, that with no policy loaded, or a policy with neither an `acls` nor a `grants` key, it lets every node reach every node on every port, and that once either key is present, traffic that no rule matches is denied, an empty list denying everything.
A requirement relying on this assumption SHALL name it.

#### Scenario: Read in headscale's source and documentation

- **WHEN** headscale's `hscontrol/policy/v2/filter.go` and `docs/ref/policy.md` were read
- **THEN** a policy without `acls` or `grants` compiled to an accept-everything filter, and `"grants": []` was documented as blocking all traffic

#### Scenario: Default-deny stops holding

- **WHEN** a headscale release lets traffic through that no rule of a policy carrying an `acls` key matches
- **THEN** this assumption is void, and the requirements relying on it lose their discharge

### Requirement: A720 — A tailnet policy rule matches addresses and ports, never a name inside a connection

It is true of the filter rules a Tailscale client enforces, independent of what this fleet builds, that they match the source by address or capability and the destination by address, port range and protocol only, so that two web sites served on one address and port are admitted or refused together.
A requirement relying on this assumption SHALL name it.

#### Scenario: Read in Tailscale's source

- **WHEN** Tailscale's `tailcfg.FilterRule` was read
- **THEN** its fields were source addresses, destination address and port ranges, protocols and capability grants, and nothing matched an HTTP host name

#### Scenario: Rules gain name matching

- **WHEN** a Tailscale client enforces a rule that distinguishes connections to one address and port by a name they carry
- **THEN** this assumption is void, and the requirements relying on it lose only their motivation, not their discharge

### Requirement: A721 — An iOS device trusts a manually installed root for TLS only after full trust is enabled

It is true of iOS and iPadOS, independent of what this fleet builds, that a root certificate installed from a configuration profile by hand is not trusted for TLS until the person enables full trust for it under Certificate Trust Settings, while one installed through Apple Configurator or device management is trusted at once.
A requirement relying on this assumption SHALL name it.

#### Scenario: Read in Apple's support documentation

- **WHEN** Apple's support article 102390 on trusting manually installed certificate profiles was read
- **THEN** it said such a certificate is not automatically trusted for SSL and described the full-trust switch

#### Scenario: The trust step changes

- **WHEN** an iOS release trusts a manually installed root for TLS without the switch, or offers no way to trust one
- **THEN** this assumption is void, and the requirements relying on it lose their discharge for iOS devices

### Requirement: A722 — Android runs one VPN at a time

It is true of Android, independent of what this fleet builds, that connecting one VPN application disconnects any other, so a phone is on either the mesh through tincapp or the tailnet through Tailscale, never both.
A requirement relying on this assumption SHALL name it.

#### Scenario: Observed with two VPN applications

- **WHEN** tincapp was connected on pixel11 while the ZeroTier application was connected
- **THEN** the ZeroTier application was disconnected

#### Scenario: Android allows two VPNs

- **WHEN** an Android release keeps two VPN applications connected at once
- **THEN** this assumption is void, and the requirements relying on it lose only their motivation

### Requirement: A723 — headscale keeps its registrations only in its database and creates missing keys on start

It is true of headscale, independent of what this fleet builds, that its users, nodes, node addresses, route approvals and hashed keys are stored only in its database, and that on start it creates its noise and relay private keys when their files do not exist, so that a server started without its earlier key files presents a new identity to every client.
A requirement relying on this assumption SHALL name it.

#### Scenario: Read in headscale's source

- **WHEN** headscale's `hscontrol/db/schema.sql` and `hscontrol/app.go` were read
- **THEN** the schema held the users, nodes, routes and credentials tables, and `readOrCreatePrivateKey` wrote a new key when the file was missing

#### Scenario: Storage or key handling changes

- **WHEN** a headscale release keeps registrations outside its database, or refuses to start without existing key files
- **THEN** this assumption is void, and the requirements relying on it lose their discharge

### Requirement: Designation records for tailnet access

The corpus SHALL provide one designation record for each term the `tailnet-access` requirements introduce, recording the term, the sense where a term carries more than one, the phenomenon it denotes and whether that phenomenon is world-only, shared or machine-only, in addition to the records of the requirement `Grounded vocabulary for behavioral requirements`.

#### Scenario: The added designation records are read

- **WHEN** the designation records this requirement adds are read
- **THEN** they are the rows of this table

| Term | Sense | Phenomenon it denotes | Status |
|---|---|---|---|
| tailnet | — | the private network, separate from the overlay network, that devices running a Tailscale client join through the fleet's own control server | world-only |
| tailnet device | — | a phone, tablet, television box or computer that the tailnet admits and the overlay network does not | world-only |
| control server | tailnet | the service that admits tailnet devices, gives each its address and its peers, and distributes the tailnet policy | shared |
| tailnet policy | — | the operator's statement of which tailnet devices may open which addresses and ports, everything else being refused | shared |
| admitted service | tailnet | a fleet service the tailnet policy and the service's host both let tailnet devices open | shared |
| relay | tailnet | the service through which two tailnet participants exchange encrypted packets when they cannot reach each other directly | shared |
| register | tailnet | the operator's act of admitting one tailnet device to the tailnet under a person's name | world-only |
| tailnet server | — | the one overlay member that also runs the control server and the relay and offers the admitted services to the tailnet (cinnabar) | shared |
| tailnet client | — | the Tailscale application or daemon on a tailnet device that joins the tailnet and enforces the tailnet policy it is sent | shared |
| fleet's root certificate | — | the certificate authority whose certificates the fleet's services present under their canonical names, which a device must trust to accept them | shared |
