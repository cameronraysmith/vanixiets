## MODIFIED Requirements

### Requirement: The attachment field on the host entity

`modules/lib/host-users.nix` SHALL add a field `users : attrsOf (submodule …)` to the host entity `flake.fleet.hosts.<host>` of `modules/lib/hosts.nix`, and SHALL hold every attachment's value. Each attachment SHALL be keyed by a `flake.users` key and carry the fields with the types and defaults the scenario "The fields have their types" lists. `flake.lib.hostsOfAccount account` SHALL return the sorted names of the hosts with an attachment for `account`.

#### Scenario: The fields have their types

- **WHEN** the attachment submodule is read
- **THEN** it declares:
  - `primary : bool` (default false), `admin : bool` (default false);
  - `sopsBridge : bool` (default `class == "nixos"`);
  - `uid : nullOr ints.positive` (default null);
  - `omnigraphClient : bool` (default false);
  - `zenBrowser : nullOr (submodule { profilePath : strMatching "[^/]+"; })` (default null); its `apply` requires the host's `tags` to be non-null and to contain `"workstation"`, testing `tags == null` first, since a phone's tags is null;
  - `extraImports : listOf raw` (default `[ ]`) and `overrides : deferredModule` (default `{ }`)

#### Scenario: The attachments are listed

- **WHEN** `nix eval --json .#fleet.hosts --apply 'hs: builtins.mapAttrs (_: h: builtins.attrNames h.users) hs'` runs
- **THEN** each host lists exactly the accounts its `flake.fleet.hosts.<host>.users` entries in `modules/lib/host-users.nix` attach, a host with no entry (a phone) lists none, and for each listed account `flake.lib.hostsOfAccount` returns the sorted names of the hosts that list it

#### Scenario: The darwin fields carry today's values

- **WHEN** `admin`, `primary` and `uid` are read for the darwin attachments
- **THEN** argentum and rosegold have cameron admin with uid 502 and the primary person with uid 501; stibnite has crs58 admin and primary with uid 501; blackphos has crs58 admin with uid 502 and raquel primary with uid 506

#### Scenario: The graph store client marks

- **WHEN** the attachments with `omnigraphClient = true` are listed
- **THEN** they are argentum `cameron`, magnetite `cameron`, pyrite `cameron`, rosegold `cameron` and stibnite `crs58`, and blackphos `crs58` is not marked

#### Scenario: The browser opt-ins

- **WHEN** the attachments with a non-null `zenBrowser` are listed with their `profilePath`
- **THEN** they are pyrite `cameron` with `"v390cpau.Default Profile"` and stibnite `crs58` with `"3vrjsd9j.Default (release)"`; no attachment lists `zen-browser` in `extraImports`; and a `zenBrowser` on a host whose tags are null or lack `workstation` fails evaluation naming the host, the account and the tags

### Requirement: Attachment constraints fail when read

Reading an attachment field, or a host's `primaryUser`, SHALL `throw`, naming `flake.fleet.hosts.<host>.users.<account>.<field>`, when: two attachments on a host have `primary`; a darwin host lacks exactly one `admin`; a NixOS attachment has `admin`; a darwin attachment lacks `uid` or a NixOS one has it; a darwin attachment has `sopsBridge`; `zenBrowser` is set on a host whose `tags` are null or lack `"workstation"`; or the account is not a `flake.users` key.

#### Scenario: Each constraint has a mutant

- **WHEN** a throwaway tree applies each violation in turn and evaluates the field it constrains
- **THEN** each evaluation fails naming the host and account, and `builtins.tryEval` of the same read returns `success = false`

### Requirement: One home-manager integration aspect per class

`flake.modules.{nixos,darwin}.home-manager-integration`, imported by every NixOS and darwin host, SHALL be the only writer of home-manager's integration settings, SHALL generate from the host's attachments the values the scenario "What the aspect generates" lists, and SHALL add no assertion of its own that an attached account exists, which could not fail (the last two scenarios). `custom.laptop.primaryUser` SHALL NOT exist; `laptop.nix` SHALL read the registry's `primaryUser`.

#### Scenario: What the aspect generates

- **WHEN** the aspect's definitions are read
- **THEN** it sets `home-manager.useGlobalPkgs`, `useUserPackages` and `backupFileExtension`, and `home-manager.sharedModules = [ flake.modules.homeManager.package-order ]` (every home's packages in one sorted order). It sets one `home-manager.users.<account>` per attachment:
  - on NixOS, `{ imports = flake.users.<account>.modules ++ fieldParts ++ extraImports ++ [ overrides ]; _module.args.flake = flake.lib.homeFlake; }`;
  - on darwin, `{ imports = flake.users.<account>.modules ++ map (n: flake.modules.homeManager.${n}) config.flake.darwinHomeParts ++ fieldParts ++ extraImports ++ [ overrides ]; _module.args.flake = flake.lib.homeFlake; }`, where `flake.darwinHomeParts` is a `listOf str` option this aspect's file declares;
  - in that order, where `fieldParts` is `lib.concatLists (lib.mapAttrsToList (field: parts: lib.optionals ((attachment.${field} or null) != null) (parts attachment.${field})) flake.attachmentFieldParts)`, and `or null` lets an attachment value that lacks a field, as a fixture's raw attachment does, select nothing.

  Because a list option's equal-priority definitions merge by import depth as well as sibling order (A344), an `overrides` list whose order reaches a derivation carries an order priority, as stibnite's crs58 `home.packages` does with `lib.mkAfter`, which keeps it in its parent-revision order. On NixOS it also sets `hm-sops-bridge.users` for the attachments with `sopsBridge`; on darwin, `system.primaryUser` from the `admin` attachment and `users.users.<account>.uid` from each `uid`

#### Scenario: The generated values equal the hand-written ones

- **WHEN** each host's `home-manager.users` names, `hm-sops-bridge.users` names, darwin `system.primaryUser` and darwin uids are read before and after
- **THEN** they are equal, and each attached home's `home.activationPackage.drvPath` equals its parent-revision value, except:
  - every darwin attached home also imports the parts of `config.flake.darwinHomeParts` (`map (n: flake.modules.homeManager.${n}) config.flake.darwinHomeParts`), as the `per-user-mac-preferences-interface` requirement `The darwin home parts are a declared list appended by the integration` states;
  - the homes of attachments with a non-null `zenBrowser` also import the parts `flake.attachmentFieldParts.zenBrowser` selects, and differ as the `declarative-browser-profiles-interface` requirements state

#### Scenario: No host writes them by hand

- **WHEN** `rg -n 'hm-sops-bridge\.users\.[a-z]+ =|home-manager\.users\.[a-z0-9]+ =|system\.primaryUser =|custom\.laptop\.primaryUser|useGlobalPkgs' modules/machines modules/darwin/laptop.nix modules/clan/inventory/services/users` runs
- **THEN** it finds nothing

#### Scenario: An attachment for an account nothing creates

- **WHEN** a throwaway tree attaches a `flake.users` key with no clan user instance to a NixOS host
- **THEN** evaluating that host's configuration fails on NixOS's own user assertions, naming the account (`Exactly one of users.users.<a>.isSystemUser and users.users.<a>.isNormalUser must be set.` and `users.users.<a>.group is unset.`), and, for a user with a commit-signing key, on the commit-signing vars assertion naming the host; the aspect adds no assertion of its own, because home-manager's NixOS module defines `users.users.<a>` for every home, so a test that the attribute exists cannot fail

#### Scenario: A darwin attachment declares its account

- **WHEN** an account is attached to a darwin host
- **THEN** the integration aspect itself declares `users.users.<a>` with the attachment's recorded uid, so there is no unmatched case to detect

## ADDED Requirements

### Requirement: Attachment fields select home parts through a declared table

`modules/system/home-manager-integration.nix` SHALL declare `flake.attachmentFieldParts : attrsOf (functionTo (listOf raw))`, default `{ }`, and the integration SHALL import a field's parts only through it, naming no feature itself. Each key SHALL be an attachment field name, contributed beside the feature that field selects. The table is a top-level `flake` option because `flake.lib` is `lazyAttrsOf raw` and cannot merge keys from several files.

#### Scenario: The table's entries

- **WHEN** `builtins.attrNames flake.attachmentFieldParts` is evaluated
- **THEN** it is `[ "zenBrowser" ]`, defined in `modules/home/zen-browser/default.nix`, and `flake.attachmentFieldParts.zenBrowser { profilePath = "p"; }` is `[ flake.modules.homeManager.zen-browser { programs.zen-browser.profiles.default.path = "p"; } ]`

#### Scenario: The integration names no feature

- **WHEN** `modules/system/home-manager-integration.nix` is searched for `zen`
- **THEN** it is not found; the Zen aspect reaches homes only through `flake.attachmentFieldParts`

#### Scenario: A new field-selected feature needs no integration edit

- **WHEN** a throwaway tree adds a nullable attachment field `x` and `flake.attachmentFieldParts.x = _: [ m ]` beside a module `m`, and sets `x` on one attachment
- **THEN** that attachment's home imports `m`, no other home does, and `modules/system/home-manager-integration.nix` is unchanged
