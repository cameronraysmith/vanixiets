## MODIFIED Requirements

### Requirement: The attachment field on the host entity

`modules/lib/host-users.nix` SHALL add a field `users : attrsOf (submodule …)` to the host entity `flake.fleet.hosts.<host>` of `modules/lib/hosts.nix`, and SHALL hold every attachment's value. Each attachment SHALL be keyed by a `flake.users` key and carry the fields with the types and defaults the scenario "The fields have their types" lists. `flake.lib.hostsOfAccount account` SHALL return the sorted names of the hosts with an attachment for `account`.

#### Scenario: The fields have their types

- **WHEN** the attachment submodule is read
- **THEN** it declares `primary : bool` (default false), `admin : bool` (default false), `sopsBridge : bool` (default `class == "nixos"`), `uid : nullOr ints.positive` (default null), `omnigraphClient : bool` (default false), `extraImports : listOf raw` (default `[ ]`) and `overrides : deferredModule` (default `{ }`)

#### Scenario: The attachments are listed

- **WHEN** `nix eval --json .#fleet.hosts --apply 'hs: builtins.mapAttrs (_: h: builtins.attrNames h.users) hs'` runs
- **THEN** each host lists exactly the accounts its `flake.fleet.hosts.<host>.users` entries in `modules/lib/host-users.nix` attach, a host with no entry (a phone) lists none, and for each listed account `flake.lib.hostsOfAccount` returns the sorted names of the hosts that list it

#### Scenario: The darwin fields carry today's values

- **WHEN** `admin`, `primary` and `uid` are read for the darwin attachments
- **THEN** argentum and rosegold have cameron admin with uid 502 and the primary person with uid 501; stibnite has crs58 admin and primary with uid 501; blackphos has crs58 admin with uid 502 and raquel primary with uid 506

#### Scenario: The graph store client marks

- **WHEN** the attachments with `omnigraphClient = true` are listed
- **THEN** they are argentum `cameron`, magnetite `cameron`, pyrite `cameron`, rosegold `cameron` and stibnite `crs58`, and blackphos `crs58` is not marked

