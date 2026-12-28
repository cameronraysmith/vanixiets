# fleet-dashboard Specification

## Purpose

This capability (stratum: `behavioral`) states what the fleet requires of its dashboard service: that an admitted person views the fleet's signals and the dev-loop history by host; that a person outside the dashboard group is refused, and one removed from it loses access within 8 hours; that nobody changes the views except by a committed change; that no store credential reaches a person and the dashboard service only reads; and that the dashboard service stays inside its memory envelope and its failures reach a person.

## Requirements

### Requirement: An admitted person views the fleet's signals and the dev-loop history by host

An admitted person SHALL be able to open the dashboard service at its hostname from a browser.
There the person SHALL find one view of each collecting host, selectable by the name of the host.
That view SHALL cover memory, compressed swap, per-process memory and out-of-memory kills, and file systems, storage pools, units and disk health.
The person SHALL also find one view that follows a change through the dev-loop history from its first CI build to its deployment.

**Discharged by**: `fleet-dashboard-interface` requirements `The dashboard service runs the vendor's release with its pinned plugins`, `The dashboard service listens on loopback behind one vhost`, `The telemetry store is read only through two global datasources`, `Committed files are the only source of views and datasources` and `The view files lint clean at the shipped plugins`, resting on world assumption `A58 — Perses 0.55.1 removes its write routes in read-only mode, proxies with the stored credential and fixed headers, and refreshes a session without depending on the identity provider's answer`; the lint check, the container runtime test's query and views cases and the operator's recorded observation at first deployment discharge it.

#### Scenario: The operator opens both views after admission

- **WHEN** at first deployment the operator, admitted, opens the host view and the dev-loop view
- **THEN** the host view shows series for magnetite, cinnabar and pyrite told apart by the name of the host, the dev-loop view shows rows from the dev-loop history, and the operator records both

#### Scenario: A view's query fails or returns nothing

- **WHEN** the container runtime test runs every committed view's query through its datasource against the telemetry store
- **THEN** each query succeeds and each host-view query returns series, and the same case over a view whose query names a series the telemetry store does not hold fails rather than showing an empty chart as success

#### Scenario: A host joins the fleet's collection

- **WHEN** a host begins sending its signals to the telemetry store under its own name
- **THEN** the host view offers that name without a change to any view, because the view selects hosts from the stored names

### Requirement: An admitted person views the release each server runs

An admitted person SHALL find in the dashboard service one view that gives, for each server that takes releases, the release it runs, whether it is overdue and how its latest deployments ended.

**Discharged by**: the container runtime test's case over the deployments view, which compares its rows for servers in nine states, and the `perses-config` check, which holds the servers the view names to the convergence plan.

#### Scenario: A server has not taken a release that is due

- **WHEN** the container runtime test stores a release signed 9 hours ago and an always-on server whose last deployment is of an older one
- **THEN** the deployments view counts that server as overdue and names the older release it runs

### Requirement: A number without a record reads as unknown

The dev-loop view and the deployments view SHALL show a number whose source holds no record as unknown, and never as 0.

**Discharged by**: the container runtime test's cases over empty tables, which compare each query's rows.

#### Scenario: Nothing was recorded yet

- **WHEN** the container runtime test runs the queries of the dev-loop view and the deployments view over empty tables
- **THEN** each number reads as unknown, each table says that nothing is known or has no row, and none reads as 0

### Requirement: The address of a renamed view reaches the view that replaced it

The dashboard service SHALL bring an admitted person who opens the address of a renamed view to the view that replaced it.

**Discharged by**: the serving predicate's redirect clause with its mutants, and the container runtime test's redirect case.

#### Scenario: A person opens the address of a renamed view

- **WHEN** the container runtime test requests, through the vhost, the old address of each renamed view with a query string
- **THEN** the answer is a 301 to the address of the view that replaced it, with the query string kept

#### Scenario: A redirect is missing or leads to no view

- **WHEN** magnetite's configuration lacks a renamed view's redirect, or redirects to a view that is not provisioned
- **THEN** magnetite's evaluation fails on the serving predicate, which its mutants show

### Requirement: A person outside the dashboard group is refused

The identity provider SHALL refuse to admit to the dashboard service any person who is not a member of the dashboard group, and the dashboard service SHALL show nothing to a person it has not admitted.

**Discharged by**: `fleet-dashboard-interface` requirements `The identity provider admits only the dashboard group` and `The dashboard service listens on loopback behind one vhost`, resting on world assumptions `A56 — Kanidm refuses an authorization whose scopes no group of the person maps` and `A57 — Dashboard-group membership is kept in the running identity provider`; the serving predicate's client and authentication clauses, the container runtime test's unauthenticated case and the operator's recorded refusal at first deployment discharge it.

#### Scenario: The operator tries before joining the group

- **WHEN** at first deployment the operator, not yet a member of the dashboard group, tries to log in to the dashboard service
- **THEN** the identity provider refuses with Access Denied, and the operator records the refusal before joining

#### Scenario: A request carries no login

- **WHEN** the container runtime test asks the dashboard service for its projects without having logged in
- **THEN** the dashboard service refuses with HTTP 401

### Requirement: A person removed from the dashboard group loses access within 8 hours

A person removed from the dashboard group SHALL lose access to the dashboard service within 8 hours of the removal.

**Discharged by**: `fleet-dashboard-interface` requirement `The identity provider admits only the dashboard group`, resting on world assumptions `A57 — Dashboard-group membership is kept in the running identity provider` and `A58 — Perses 0.55.1 removes its write routes in read-only mode, proxies with the stored credential and fixed headers, and refreshes a session without depending on the identity provider's answer`; the serving predicate's session clause and its mutant discharge it.

#### Scenario: The session lifetime is lengthened

- **WHEN** the dashboard service's configuration lets the refresh token's lifetime plus the access token's lifetime exceed 8 hours
- **THEN** magnetite's evaluation fails on the serving predicate, which its mutants show

### Requirement: Nobody changes the views except by a committed change

The dashboard service SHALL offer an admitted person no way to create, change or delete a view or a datasource, and after each start of the dashboard service the views and datasources it holds SHALL be exactly those committed to the repository.

**Discharged by**: `fleet-dashboard-interface` requirements `Readers hold only read permission on a read-only server` and `Committed files are the only source of views and datasources`, resting on world assumption `A58 — Perses 0.55.1 removes its write routes in read-only mode, proxies with the stored credential and fixed headers, and refreshes a session without depending on the identity provider's answer`; the serving predicate, the container runtime test's write and planted-view cases and the operator's recorded refused write at first deployment discharge it.

#### Scenario: An admitted person tries to save a view

- **WHEN** an admitted person attempts to create, change or delete a view
- **THEN** the dashboard service refuses, which the container runtime test shows for each of the three and the operator records once at first deployment

#### Scenario: A view not in the repository is present at a start

- **WHEN** the container runtime test plants a view in the dashboard service's state and restarts it
- **THEN** the planted view is gone, and only the committed views remain

### Requirement: No store credential reaches a person, and the dashboard service only reads

No store credential SHALL reach a person's browser through the dashboard service, the dashboard service SHALL read the telemetry store only as the dashboard's store account, and nothing a person sends SHALL reach the telemetry store outside the query paths of its two query languages.

**Discharged by**: `fleet-dashboard-interface` requirements `The telemetry store is read only through two global datasources`, `The dashboard service listens on loopback behind one vhost` and `The dashboard service's secrets arrive only as credentials`, and `telemetry-store-interface` requirement `Credentials exist only as activation-resolved files owned by non-worker users`, resting on world assumptions `A58 — Perses 0.55.1 removes its write routes in read-only mode, proxies with the stored credential and fixed headers, and refreshes a session without depending on the identity provider's answer` and `A59 — GreptimeDB 1.2.1 reads x-greptime-auth before Authorization`; the serving predicate, the container runtime test's proxy, header and bypass cases, and the operator's recorded inspection of browser storage discharge it.

#### Scenario: A person sends a store credential of their own

- **WHEN** the container runtime test sends, through the vhost and also directly to the dashboard service, a request carrying the administrative store account's credential in the header the telemetry store reads first
- **THEN** the telemetry store sees the dashboard's store account both times, and a write through that request is refused; the same request sent directly through a datasource without the header allow-list reaches the telemetry store as the administrative account, which shows the allow-list is what protects it

#### Scenario: A person asks for a store route outside the query paths

- **WHEN** the container runtime test asks the dashboard service to forward a deletion route, a path-traversal form of a query path, a path that extends a query path, or a path that prefixes one
- **THEN** the dashboard service refuses with HTTP 403, and the telemetry store receives nothing

#### Scenario: The operator inspects the browser after logging in

- **WHEN** at first deployment the operator, admitted, inspects the browser's stored data for the dashboard service
- **THEN** it holds no store credential, and the operator records it

### Requirement: The dashboard service stays inside its memory envelope and its failures reach a person

The dashboard service SHALL use no more than 256 MiB of memory, SHALL be stopped by the kernel before the telemetry store when the host runs out of memory, and its failure SHALL produce a failure notice naming it and magnetite.

**Discharged by**: `fleet-dashboard-interface` requirement `The dashboard service runs inside a memory envelope and hands its failures to the notifier`, resting on world assumption `A31 — magnetite's memory is finite and shared with the build service's evaluation work`; the serving predicate's memory clause with its mutant, the notified-unit assertion and the operator's recorded kill at first deployment discharge it.

#### Scenario: The memory ceiling is raised

- **WHEN** magnetite's configuration lets the dashboard service use more than 256 MiB
- **THEN** magnetite's evaluation fails on the serving predicate, which its mutant shows

#### Scenario: The dashboard service is killed

- **WHEN** at first deployment the operator kills the dashboard service
- **THEN** a failure notice naming it and magnetite arrives, the dashboard service starts again, and the operator records both
