## MODIFIED Requirements

### Requirement: Importing a module is the decision

The modules memory-pressure-guards, colima, shared-reference-tree, greptimedb, `stibnite-session`, `stibnite-session-host`, homebrew, moshi and dnscrypt-proxy SHALL take effect wherever imported, with no `enable` option. `custom.profile` SHALL NOT exist. A reader of a deleted flag SHALL test the option's existence. A home-manager `programs.<name>` module SHALL keep its flag, as SHALL a flag that some importers leave unset, that VM tests switch, or whose module nothing imports.

#### Scenario: A deleted flag is searched for

- **WHEN** the repository's modules are searched for a set or a read of a deleted flag, including `services.localDnscryptProxy.enable`
- **THEN** none is found

#### Scenario: A runtime test diverges from magnetite

- **WHEN** magnetite stops importing memory-pressure-guards while `greptimedb-oom-order` imports it
- **THEN** the runtime test fails evaluation

#### Scenario: A flag that only some importers set is kept

- **WHEN** `services.fleet-services-trust.enable` is read on the four darwin hosts, all of which import the module
- **THEN** it is true on stibnite and blackphos and false on argentum and rosegold, and the option is still declared

#### Scenario: A module nothing imports keeps its flag

- **WHEN** the repository's configurations are searched for an import of `flake.modules.nixos.k3s-server`
- **THEN** none is found, and `k3s-server.enable` is still declared

#### Scenario: A home-manager program module keeps its flag

- **WHEN** `programs.mergify.enable` is read on a home that imports `development`
- **THEN** the option is still declared and is true, and setting it false is that home's off switch

#### Scenario: A service module its VM tests switch keeps its flag

- **WHEN** `services.omnigraph.enable` is read on magnetite, the only host importing the module, and in its VM tests
- **THEN** it is true everywhere, and the option is still declared because the VM tests switch the service through its options

### Requirement: exportAs and the key spelling

`flake.lib.exportAs` SHALL assign one home module under several names with `key = "vanixiets/<name>"`, or `"vanixiets/<name>?<param>=<value>"` for a parameterised module, and every module that is exported under more than one name SHALL use it. Every first-party `key` SHALL use the `vanixiets/` spelling, and only the declaration of `flake.modules` SHALL set a key beginning `vanixiets/<class>/` for a `flake.modules` class.

#### Scenario: A home imports an aggregate and one of its parts

- **WHEN** claude-sandbox's home imports `terminal` and `fd`
- **THEN** the module system applies `fd`'s module once, and the home's derivation is unchanged

#### Scenario: The two git instances

- **WHEN** a home imports both `development` and `git`
- **THEN** their keys differ and both apply

#### Scenario: No other key takes the declaration's prefix

- **WHEN** `rg -n 'vanixiets/(nixos|darwin|homeManager)/' modules` runs
- **THEN** it finds no key outside the declaration of `flake.modules`, which builds its keys from the class name

## ADDED Requirements

### Requirement: Every named module carries a key from its declaration

The repository's own declaration of `flake.modules` SHALL give every `flake.modules.<class>.<name>` value outside the `generic` class the key `vanixiets/<class>/<name>`, keeping the wrapper's file label `<flake>#modules.<class>.<name>`, so that a configuration reaching the value on several import paths applies it once.

#### Scenario: A named module reached on two paths is applied once

- **WHEN** magnetite's configuration, which reaches `flake.modules.nixos.ntfy-alerter` both through its clan service and through its host module, is evaluated
- **THEN** `vanixiets.secrets.ntfy-alerter.runtimeInputs` holds `ntfy-sh` once, and the graph node of each path carries the key `vanixiets/nixos/ntfy-alerter`

#### Scenario: The composition routes are unchanged

- **WHEN** the `compositionRoutes` fleet obligation judges every checked host after the declaration sets the keys
- **THEN** it reports no `unknown` route, because each wrapper's file label is the one `flake.lib.compositionRoutes` matches

#### Scenario: The keyed hosts are unchanged

- **WHEN** the toplevel drvPaths of the six NixOS and four darwin hosts are read before and after the declaration sets the keys
- **THEN** each pair is equal
