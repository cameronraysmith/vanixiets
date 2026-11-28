## RENAMED Requirements

- FROM: `### Requirement: The registry holds exactly the fleet's twelve judges`
- TO: `### Requirement: The registry holds exactly the fleet's sixteen judges`

## MODIFIED Requirements

### Requirement: The registry holds exactly the fleet's sixteen judges

The keys of `fleetObligations` SHALL be exactly `cacheNixosOrgObligations`, `commitSigningObligations`, `compositionRoutes`, `deployRecordObligations`, `fleetDeployer`, `harmoniaGcObligations`, `hetznerBootLoader`, `meshHostsObligations`, `networkTargetObligations`, `nixEvalJobsObligations`, `omnigentFleetObligations`, `omnigraphAccess`, `postgresqlBackupObligations`, `r2UsageObligations`, `resolverReloadObligations` and `sopsBootInstallObligations`.

**Discharged by**: an evaluation-time assertion in `modules/checks/machines.nix` that `attrNames config.fleetObligations` equals that literal list.

#### Scenario: A registration is removed

- **WHEN** one entry, for example `harmoniaGcObligations`, is deleted from the module that defines it
- **THEN** evaluating `checks.x86_64-linux.nixos-cinnabar.drvPath` fails, naming the key that the literal list holds and the registry lacks

#### Scenario: A judge is added

- **WHEN** a new judge's module adds an entry and the literal key list in `modules/checks/machines.nix` gains its key
- **THEN** every machine check of the entry's classes asserts it, and no other file is edited

## ADDED Requirements

### Requirement: Three judges are bound to one class

`resolverReloadObligations` and `sopsBootInstallObligations` SHALL have `classes = [ "darwin" ]` and `hetznerBootLoader` `classes = [ "nixos" ]`; every other entry of `fleetObligations` has both classes.

#### Scenario: A darwin judge is not asserted on NixOS

- **WHEN** `config.fleetObligations.<key>.classes` is evaluated for every key
- **THEN** it is `[ "darwin" ]` for `resolverReloadObligations` and `sopsBootInstallObligations`, `[ "nixos" ]` for `hetznerBootLoader`, and `[ "nixos" "darwin" ]` for the other thirteen
