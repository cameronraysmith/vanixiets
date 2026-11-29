## MODIFIED Requirements

### Requirement: An instance's clients are hosts of its person

An `omnigraph-access` instance's `client` role SHALL be computed as the hosts holding an attachment with `omnigraphClient = true` whose account is the instance's person or an alias of it, naming no host. `flake.lib.omnigraphAccess.problems`, asserted by every machine check, SHALL be non-empty when an instance's roles do not name one person, its `server` role has other than one machine, or a marked attachment belongs to no person of an `omnigraph-access` instance.

#### Scenario: the declared instance is consistent

- **WHEN** `flake.lib.omnigraphAccess.problems` is evaluated
- **THEN** it is `[]`

#### Scenario: the clients are the marked hosts

- **WHEN** `flake.lib.inventoryMembers` is read for the instance's `client` role at the parent revision and after the change
- **THEN** both are `[ "argentum" "magnetite" "pyrite" "rosegold" "stibnite" ]`, and the toplevel drvPaths of those five hosts, blackphos and cinnabar are unchanged

#### Scenario: a mark no instance consumes fails

- **WHEN** `checks.x86_64-linux.omnigraph-access-obligations` judges a fixture in which an attachment of a person who has no `omnigraph-access` instance is marked, and fixtures whose instance has two servers or names two persons
- **THEN** each fixture yields exactly one problem, and the consistent fixture yields none
