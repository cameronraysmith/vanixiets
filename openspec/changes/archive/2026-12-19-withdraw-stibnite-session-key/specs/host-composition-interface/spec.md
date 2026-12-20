## MODIFIED Requirements

### Requirement: Importing a module is the decision

The modules memory-pressure-guards, colima, shared-reference-tree, greptimedb, homebrew, moshi and dnscrypt-proxy SHALL take effect wherever imported, with no `enable` option. `custom.profile` SHALL NOT exist. A reader of a deleted flag SHALL test the option's existence. A home-manager `programs.<name>` module SHALL keep its flag, as SHALL a flag that some importers leave unset, that VM tests switch, or whose module nothing imports.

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
