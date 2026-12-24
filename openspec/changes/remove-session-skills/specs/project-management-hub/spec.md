## MODIFIED Requirements

### Requirement: Four flat one-level reference areas

The PM hub SHALL organize its references as a single flat one-level references directory whose four sub-areas (linear, github, beads, method) are expressed as filename prefixes and presented via a Contents table grouped by prefix, with no two-level nesting.
The method sub-area SHALL be a committed area (not optional) covering the topics its scenario below lists.
The beads sub-area SHALL be documented and routed as its scenario below states.

#### Scenario: references stay one level deep
- **WHEN** the hub's references are laid out
- **THEN** all four sub-areas live as filename prefixes in one flat references directory, presented via a prefix-grouped Contents table, with no nested subdirectories

#### Scenario: method area is committed
- **WHEN** a human consults the method sub-area
- **THEN** it covers the ontology, Cycles-as-overlay, sizing and estimation, triage and backlog and deferral, and the SYNC and NOSYNC markers

#### Scenario: beads area documents the optional sublayer
- **WHEN** a human consults the beads sub-area
- **THEN** it presents beads as the optional local drill-down sublayer and the Manual-mode task ledger, routing to `bd --help` for the commands and conventions without duplicating them

#### Scenario: github area frames the terminal artifact
- **WHEN** a human consults the github sub-area
- **THEN** it documents the PR, buildbot, and Mergify surface as one realization of the terminal artifact (the archived OpenSpec change)
