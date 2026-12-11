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

### Requirement: A724 — headscale issues pre-authentication keys only itself

It is true of headscale, independent of what this fleet builds, that a pre-authentication key is generated by the server when it is created and cannot be supplied by the caller, so a key cannot be generated elsewhere and later accepted by the server.
A requirement relying on this assumption SHALL name it.

#### Scenario: Read in headscale's source and changelog

- **WHEN** headscale's `cmd/headscale/cli/preauthkeys.go`, its API request type and its changelog's 0.30 entry were read
- **THEN** the create request had no key field and the changelog described keys as server-generated randomness, never user-chosen

#### Scenario: Keys can be imported

- **WHEN** a headscale release accepts a caller-supplied key value
- **THEN** this assumption is void, and the requirements relying on it lose only their motivation

### Requirement: A725 — headscale gives a subnet route only to the peers its policy lets reach it

It is true of headscale, independent of what this fleet builds, that the routes in a node's network map are reduced to those the policy lets that node reach, so a node with no rule to an advertised route does not receive it.
A requirement relying on this assumption SHALL name it.

#### Scenario: Read in headscale's source

- **WHEN** headscale's `State.RoutesForPeer` and `policy.ReduceRoutes` were read
- **THEN** a peer's routes were filtered by the viewing node's access under the policy

#### Scenario: Routes reach every node

- **WHEN** a node receives a route the policy gives it no access to
- **THEN** this assumption is void, and the requirements relying on it lose their discharge

### Requirement: A726 — An accepted tailnet route wins over another route to the same address

It is true of Tailscale's client, independent of what this fleet builds, that on Linux the routes it accepts sit in a table consulted before the main routing table, and on macOS are installed as interface routes that win by longest prefix, so an accepted route to an address another network also reaches draws that address's traffic onto the tailnet.
A requirement relying on this assumption SHALL name it.

#### Scenario: Read in Tailscale's source

- **WHEN** Tailscale's `wgengine/router/osrouter/router_linux.go` and `router_userspace_bsd.go` were read
- **THEN** Linux routes went into table 52 behind an ip rule ahead of the main table, and macOS routes were added per prefix on the tailnet interface

#### Scenario: Routing precedence changes

- **WHEN** an accepted route no longer takes precedence over a less specific route of another network
- **THEN** this assumption is void, and the requirements relying on it lose only their motivation

### Requirement: A727 — Tailscale's client sends only its own domains to the tailnet resolver when no default resolver is given

It is true of Tailscale's client, independent of what this fleet builds, that when the control server gives no global name server and does not override local DNS, the client sends only the tailnet's base domain and reverse zones to 100.100.100.100 and leaves every other name to the host's own resolvers.
**Scope**: on Linux with systemd-resolved it sets those domains on its own link without a default route; on macOS without the App Store app it writes one resolver file per domain, marked as its own, and removes only files so marked.
A requirement relying on this assumption SHALL name it.

#### Scenario: Read in Tailscale's source

- **WHEN** Tailscale's `net/dns/manager.go`, `resolved.go` and `manager_darwin.go` were read
- **THEN** the split path set link domains without a default route on Linux and wrote `# Added by tailscaled` resolver files on macOS

#### Scenario: The client takes over other names

- **WHEN** a client with this configuration answers or routes names outside the tailnet's own domains, or removes a resolver file it did not write
- **THEN** this assumption is void, and the requirements relying on it lose their discharge

### Requirement: A728 — macOS uses the resolver file with the most matching domain components

It is true of macOS, independent of what this fleet builds, that among resolver files for nested domains, a name is resolved through the file whose domain matches the most of its components, so a file for a subdomain takes precedence over one for its parent.
A requirement relying on this assumption SHALL name it.

#### Scenario: Read in Apple's resolver documentation

- **WHEN** Apple's `resolver(5)` was read
- **THEN** its search strategy chose the client with the maximum number of matching domain components

#### Scenario: Selection changes

- **WHEN** a macOS release resolves a name under a subdomain through its parent's resolver file
- **THEN** this assumption is void, and the requirements relying on it lose their discharge on macOS

### Requirement: A729 — Tailnet members keep talking while the control server is down

It is true of Tailscale's clients, independent of what this fleet builds, that while the control server is unreachable, connected members keep their cached keys and policy and existing paths keep working, while no member can join, no policy change arrives, a member that restarts has no network map unless map caching is enabled, and a relay on the control server's host is unavailable with it.
A requirement relying on this assumption SHALL name it.

#### Scenario: Read in Tailscale's documentation

- **WHEN** Tailscale's "coordination server down" and "client-side netmap caching" references and headscale's DERP reference were read
- **THEN** they described this behaviour

#### Scenario: Members stop when the control server stops

- **WHEN** connected members lose their existing paths while the control server is down
- **THEN** this assumption is void, and the requirements relying on it lose their discharge

### Requirement: Designation records for tailnet access

The corpus SHALL provide one designation record for each term the `tailnet-access` requirements introduce, recording the term, the sense where a term carries more than one, the phenomenon it denotes and whether that phenomenon is world-only, shared or machine-only, in addition to the records of the requirement `Grounded vocabulary for behavioral requirements`.

#### Scenario: The added designation records are read

- **WHEN** the designation records this requirement adds are read
- **THEN** they are the rows of this table

| Term | Sense | Phenomenon it denotes | Status |
|---|---|---|---|
| tailnet | — | the private network, separate from the overlay network, that the fleet's NixOS and nix-darwin hosts and admitted devices join through the fleet's own control server | world-only |
| tailnet device | — | a phone, tablet, television box or computer that the tailnet admits and the overlay network does not | world-only |
| tailnet member host | — | a host, in the fleet sense, that belongs to both the overlay network and the tailnet | world-only |
| tailnet port | — | one port at which a tailnet member host accepts connections over the tailnet, with the sources allowed to open it, as the operator declares | shared |
| control server | tailnet | the service that admits tailnet devices, gives each its address and its peers, and distributes the tailnet policy | shared |
| tailnet policy | — | the operator's statement of which tailnet devices may open which addresses and ports, everything else being refused | shared |
| admitted service | tailnet | a fleet service the tailnet policy and the service's host both let tailnet devices open | shared |
| relay | tailnet | the service through which two tailnet participants exchange encrypted packets when they cannot reach each other directly | shared |
| register | tailnet | the operator's act of admitting one tailnet device or tailnet member host to the tailnet | world-only |
| tailnet server | — | the one overlay member that also runs the control server and the relay and offers the admitted services to the tailnet (cinnabar) | shared |
| tailnet client | — | the Tailscale application or daemon on a tailnet device that joins the tailnet and enforces the tailnet policy it is sent | shared |
| fleet's root certificate | — | the certificate authority whose certificates the fleet's services present under their canonical names, which a device must trust to accept them | shared |
