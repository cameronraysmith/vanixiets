## MODIFIED Requirements

### Requirement: The attachment field on the host entity

`modules/lib/host-users.nix` SHALL add a field `users : attrsOf (submodule …)` to the host entity `flake.fleet.hosts.<host>` of `modules/lib/hosts.nix`, and SHALL hold every attachment's value. Each attachment SHALL be keyed by a `flake.users` key and carry the fields with the types and defaults the scenario "The fields have their types" lists. `flake.lib.hostsOfAccount account` SHALL return the sorted names of the hosts with an attachment for `account`.

#### Scenario: The fields have their types

- **WHEN** the attachment submodule is read
- **THEN** it declares `primary : bool` (default false), `admin : bool` (default false), `sopsBridge : bool` (default `class == "nixos"`), `uid : nullOr ints.positive` (default null), `omnigraphClient : bool` (default false), `extraImports : listOf raw` (default `[ ]`) and `overrides : deferredModule` (default `{ }`)

#### Scenario: The attachments are listed

- **WHEN** `nix eval --json .#fleet.hosts --apply 'hs: builtins.mapAttrs (_: h: builtins.attrNames h.users) hs'` runs
- **THEN** cinnabar, electrum and magnetite list `cameron`; galena and scheelite `cameron` and `tara`; pyrite `cameron`; argentum `cameron` and `christophersmith`; rosegold `cameron` and `janettesmith`; stibnite `crs58`; blackphos `crs58` and `raquel`; the phones none

#### Scenario: The darwin fields carry today's values

- **WHEN** `admin`, `primary` and `uid` are read for the darwin attachments
- **THEN** argentum and rosegold have cameron admin with uid 502 and the primary person with uid 501; stibnite has crs58 admin and primary with uid 501; blackphos has crs58 admin with uid 502 and raquel primary with uid 506

#### Scenario: The graph store client marks

- **WHEN** the attachments with `omnigraphClient = true` are listed
- **THEN** they are argentum `cameron`, magnetite `cameron`, pyrite `cameron`, rosegold `cameron` and stibnite `crs58`, and blackphos `crs58` is not marked

### Requirement: The worker relation and what is derived from it

`modules/lib/fleet-workers.nix` SHALL declare `options.flake.fleet.workers : attrsOf (submodule { linearLabels : listOf str; hosts : attrsOf (submodule { containers : attrs; uid : nullOr ints.positive; }); })`, keyed by `flake.users` keys. The omnigent inventory's `roles.host.machines`, the deployer's requesters, each host's worker participants and each NixOS host's worker accounts SHALL be computed from it, and the tables that judge them SHALL stay literals.

#### Scenario: The judged tables stay literals

- **WHEN** `expectedOwners`, `hostMatrix`, `serverMatrix` and `omnigent-acp-spawn-env`'s host list are read
- **THEN** each is written as a literal, not computed from `flake.fleet.workers`

#### Scenario: The declared owners

- **WHEN** `nix eval --json .#fleet.workers` runs
- **THEN** it holds cameron (`personal`, `work`; magnetite uid 1003, pyrite uid 1002, stibnite) and janettesmith (`personal`; magnetite uid 1004, pyrite uid 1003)

#### Scenario: The derived values are unchanged

- **WHEN** the omnigent inventory's `roles.host.machines` settings (as JSON), `flake.lib.fleetDeployer.requesters` names, the three hosts' `participants`, and magnetite's and pyrite's `users.users."omnigent-cameron"` and `users.users."omnigent-janettesmith"` are read before and after
- **THEN** each is equal, magnetite's and pyrite's toplevel drvPaths are unchanged, and `checks.x86_64-linux.omnigent-worker-inventory` and `fleet-deployer-obligations` build

#### Scenario: A NixOS worker host without a uid fails

- **WHEN** a throwaway tree removes `uid` from cameron's pyrite record and evaluates pyrite's `users.users`
- **THEN** evaluation fails naming `flake.fleet.workers.cameron.hosts.pyrite.uid`
