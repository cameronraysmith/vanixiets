## MODIFIED Requirements

### Requirement: One placement rule per kind of addition

The documentation SHALL state, in one entry-point document, one placement rule for each kind of addition: a host, a person, a fleet-wide setting, a feature for some hosts, a Mac application, a home tool, a hand-entered secret, a check and a command. No other documentation SHALL state a different rule for the same kind.

#### Scenario: Three contributors add the same kind of thing

- **WHEN** three contributors, each reading only the repository, place the same new addition of one kind
- **THEN** each cites the rule in the entry-point document and all three place it in the same file or directory with the same mechanism

#### Scenario: Two documents disagree

- **WHEN** a document other than the entry point states a placement rule for a kind the entry point covers, and the two differ
- **THEN** the review of the change that introduced the difference rejects it, and the entry point's rule stands

#### Scenario: Two contributors add a command

- **WHEN** two contributors, each reading only the repository, add a command that the documentation will name, one with a single step and one with a decision between steps
- **THEN** each cites the entry-point document's rule for a command, and both place the command's steps in the same kind of place by the same mechanism, leaving only its name and arguments where people and agents look it up
