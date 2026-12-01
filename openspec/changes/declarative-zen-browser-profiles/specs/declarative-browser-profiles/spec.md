## ADDED Requirements

### Requirement: Every opted-in person gets the fleet baseline

Every person whose account on a host has a browser opt-in SHALL find the fleet baseline in that host's browser profile, as the first scenario lists it.
A person MAY decide otherwise on any baseline choice, and that decision MUST prevail over the baseline for that person.

**Discharged by**: `declarative-browser-profiles-interface` requirements `The fleet baseline` and `Three layers, least to most specific`; on darwin hosts, add-on and policy delivery rests on A541.

#### Scenario: A person opts in with no choices of their own

- **WHEN** a person who has stated no browser choices gains a browser opt-in on a host and the host is deployed
- **THEN** that host's browser profile has the baseline add-ons (Bitwarden, uBlock Origin, Foxy Calculator, Paperpile, Raindrop.io, Dark Reader and DownThemAll!), saves no passwords or form data, does not use DNS over HTTPS, sends no telemetry and does not update the browser from within

#### Scenario: A person decides against a baseline choice

- **WHEN** a person states a value for a choice the fleet baseline also makes
- **THEN** each of that person's browser profiles carries the person's value, and every other opted-in person's profile keeps the baseline value

### Requirement: A person's browser choices follow them

A person's browser choices SHALL be stated once for that person and SHALL apply in the browser profile of every account of that person that has a browser opt-in, on darwin and NixOS hosts alike, whichever of the person's names the account carries.
A preference a person changes in the browser that contradicts a stated choice MUST return to the stated choice no later than the browser's next start (A546).

**Discharged by**: `declarative-browser-profiles-interface` requirements `Person data lives on the person entity` and `Three layers, least to most specific`; resting on A546.

#### Scenario: One person, two accounts

- **WHEN** a person who works as `crs58` on stibnite and as `cameron` on pyrite states an add-on, a preference and a search keyword
- **THEN** after both hosts deploy, both browser profiles have that add-on, preference and keyword

#### Scenario: Compact mode is off at startup for crs58 everywhere

- **WHEN** the person steering opens the browser on stibnite and on pyrite after both deploy
- **THEN** neither starts in compact mode, and pyrite, which started in compact mode before, no longer does

#### Scenario: A choice changed in the browser comes back

- **WHEN** the person changes a stated preference in the browser's settings and restarts the browser
- **THEN** the preference has its stated value again

### Requirement: Opting in takes one statement

A person's account on a host SHALL take the browser with the fleet baseline and that person's browser choices through exactly one browser opt-in for that host and account, and no account SHALL take the browser without one.
Hosts on which a person holds an account without a browser opt-in MUST NOT gain the browser, and a browser opt-in MUST be refused on a host the fleet does not record as a workstation, such as its servers.

**Discharged by**: `declarative-browser-profiles-interface` requirement `The opt-in is a field of the host-user attachment`.

#### Scenario: A second person opts in

- **WHEN** the operator adds one browser opt-in for another person's account on a laptop
- **THEN** after that laptop deploys, that account's browser profile has the fleet baseline and that person's stated choices, and no other host or account changes

#### Scenario: A server is untouched

- **WHEN** a person with a browser opt-in on a laptop also holds an account on a server without one
- **THEN** the server gains no browser and no browser profile

### Requirement: Browsing state survives adoption and every later deploy

Adopting a host's existing browser profile, and every later deploy, SHALL keep that profile's browsing state: its open, pinned and essential tabs, folders, history, cookies, saved logins, sync sign-in, add-on data and add-ons' enabled or disabled state.
Before the first adoption on a host, the operator MUST be able to restore every file the adoption replaces from a copy taken while the browser was closed.

**Discharged by**: `declarative-browser-profiles-interface` requirements `Only declared files and rows are written`, `Workspaces are declared only by their stored ids` and `The profile guard refuses an activation that would write into a profile the browser does not open`; add-on enabled state rests on A545.

#### Scenario: stibnite's profile is adopted

- **WHEN** stibnite deploys for the first time with crs58's browser opt-in, with the browser closed and the pre-adoption copy taken
- **THEN** the browser opens the same profile with its 5 workspaces, its pinned and essential tabs, its sync sign-in and its add-ons' enabled or disabled state as before

#### Scenario: Rolling back

- **WHEN** the browser opt-in is removed and the host deploys again
- **THEN** the browser still opens the same profile, and every replaced file can be restored from the pre-adoption copy

### Requirement: No secret and no browsing state is stated in the fleet description

The fleet description SHALL state no secret, no sync account and no browsing state for any browser profile. Sync sign-in, saved logins, cookies, history, tabs, pins, folders, add-on data and add-on enabled state MUST remain the person's to manage in the browser.

**Discharged by**: `declarative-browser-profiles-interface` requirements `Person data lives on the person entity` and `The browser obligation`.

#### Scenario: Someone tries to state a sync account

- **WHEN** a person's stated choices include a sync, account-identity or credential preference
- **THEN** the fleet description fails to evaluate, naming the preference

### Requirement: A wrong profile is refused rather than written

When a host's browser opt-in names a profile that the browser on that host does not open, the deploy SHALL stop before writing anything for that account, and SHALL name the profile the browser does open.

**Discharged by**: `declarative-browser-profiles-interface` requirement `The profile guard refuses an activation that would write into a profile the browser does not open`; resting on A544.

#### Scenario: A mistyped profile name on a Mac

- **WHEN** a darwin host's browser opt-in names a profile directory that the browser's per-installation defaults do not name
- **THEN** the deploy of that account's home stops, prints the directories the browser opens, and changes no file of the account's browser

### Requirement: Browser profiles are deleted only by the person, with the person steering present

No automation and no agent SHALL delete a browser profile or any file in one. A profile that is no longer used SHALL be deleted by hand, after the pre-adoption copy exists, in a session with the person steering present, from a list that names each profile's location, size and last use.

**Discharged by**: a manual procedure carried out with the person steering; no requirement of `declarative-browser-profiles-interface` deletes anything.

#### Scenario: stibnite's unused profiles

- **WHEN** the pre-adoption copy on stibnite exists and the person steering is present
- **THEN** the four unused profiles are reviewed one by one from the list, and only those the person steering approves are deleted, by hand
