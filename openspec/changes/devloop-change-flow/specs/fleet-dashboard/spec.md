## MODIFIED Requirements

### Requirement: An admitted person views the fleet's signals and the dev-loop history by host

An admitted person SHALL be able to open the dashboard service at its hostname from a browser, and SHALL find there one view of each collecting host's memory, compressed swap, per-process memory, out-of-memory kills, file systems, storage pools, units and disk health, selectable by the name of the host, and the change-flow view over the dev-loop history.

**Discharged by**: `fleet-dashboard-interface` requirements `The dashboard service runs the vendor's release with its pinned plugins`, `The dashboard service listens on loopback behind one vhost`, `The telemetry store is read only through two global datasources`, `Committed files are the only source of views and datasources`, `The view files lint clean at the shipped plugins`, `The change-flow view file replaces the dev-loop view file` and `Every panel query returns its fixture's expected values`, resting on world assumption `A58 — Perses 0.55.1 removes its write routes in read-only mode, proxies with the stored credential and fixed headers, and refreshes a session without depending on the identity provider's answer`; the lint check, the container runtime test's query, views and expectation cases and the operator's recorded observation at first deployment discharge it.

#### Scenario: The operator opens both views after admission

- **WHEN** at first deployment the operator, admitted, opens each view
- **THEN** the host view shows series for magnetite, cinnabar and pyrite told apart by the name of the host, the change-flow view shows rows from the dev-loop history, and the operator records both

#### Scenario: A view's query fails or returns nothing

- **WHEN** the container runtime test runs every committed view's query through its datasource against the telemetry store
- **THEN** each query succeeds and each host-view query returns series, and the same case over a view whose query names a series the telemetry store does not hold fails rather than showing an empty chart as success

#### Scenario: A host joins the fleet's collection

- **WHEN** a host begins sending its signals to the telemetry store under its own name
- **THEN** the host view offers that name without a change to any view, because the view selects hosts from the stored names

## ADDED Requirements

### Requirement: The dev-loop view's old address reaches the change-flow view for 90 days

For 90 days after the change-flow view replaces the dev-loop view, opening the dev-loop view's old address SHALL bring an admitted person to the change-flow view.

**Discharged by**: `fleet-dashboard-interface` requirement `The dev-loop view's address redirects to the change-flow view`; the operator's recorded request of the old address after deploy discharges it.

#### Scenario: A person opens a bookmark of the dev-loop view

- **WHEN** within 90 days of the replacement a person opens the dev-loop view's old address
- **THEN** the dashboard service brings them to the change-flow view

#### Scenario: The window ends

- **WHEN** the 90 days have passed and the close-out has run
- **THEN** the old address no longer redirects, and nothing in the repository names it
