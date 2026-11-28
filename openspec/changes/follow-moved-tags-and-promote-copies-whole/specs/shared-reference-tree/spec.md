## ADDED Requirements

### Requirement: A reference repository's tags name what upstream's tags name

When a participating account fetches a reference repository's tags, refreshes a full reference repository or promotes one, each tag upstream moved SHALL name upstream's commit afterwards and the answer SHALL say so; a tag upstream deleted SHALL stay.

#### Scenario: Upstream moves a tag

- **WHEN** upstream moves a tag a reference repository holds, and a participating account refreshes it with its tags
- **THEN** the refresh succeeds, the tag names upstream's commit, and the answer names the tag with the commit it named before and the one it names now

### Requirement: A promoted reference repository reads every revision its refs name

A reference repository a participating account promoted to a full copy SHALL read every revision any of its refs names without a further fetch.

#### Scenario: A tag no branch reaches

- **WHEN** a participating account promotes a reference repository holding a tag whose commit no branch reaches
- **THEN** every file of that tag's commit reads without a fetch
