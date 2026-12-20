## MODIFIED Requirements

### Requirement: A Mac's state version is declared once

Each darwin host's state version SHALL be declared once, in the fleet description, as the version the host was first set up with, or, for a reserved name with no machine, the version its configuration carries for the machine that takes the name, and every part of the host's configuration that depends on it SHALL take it from there.

#### Scenario: The state versions are read

- **WHEN** each darwin host's configured state version is read
- **THEN** it equals the version the fleet description records for that host, which for argentum, rosegold and stibnite is 4, and for blackphos, a reserved name with no machine, is also 4
