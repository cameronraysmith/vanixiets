## MODIFIED Requirements

### Requirement: Mirror the Linear issue description from proposal.md business content

The overlay SHALL seed the bound Linear issue's description at the Backlog to Todo bind from the business-facing content of the change's proposal.md, and SHALL refresh it from there on later sync and edit operations, re-pushing only when the distilled body differs.
These writes SHALL be best-effort and non-blocking, with a dropped or skipped write recorded in the attempt_log.
Detailed technical design SHALL stay out of the description; it remains in design.md.

**Scope**: the issue description, not the project documents that the archive-time UPSERT mirrors from openspec/specs/.

#### Scenario: bind seeds the issue description from proposal.md
- **WHEN** the Backlog to Todo bind occurs and the issue's description is empty
- **THEN** the overlay distills a stakeholder-facing TL;DR, deliverables, scope, and acceptance from proposal.md's Why, What Changes, and Capabilities and writes it to the Linear issue description via linear issue update --description-file, the file-based content flag preferred for markdown, best-effort and non-blocking, recording a dropped write in the attempt_log if Linear is unavailable

#### Scenario: sync and edit refresh the description idempotently
- **WHEN** the sync or edit operation runs after proposal.md's business-facing content has changed, and the present description equals the text the last sync left
- **THEN** the overlay re-distills the description from proposal.md and re-pushes it only when the distilled body differs from what Linear holds

#### Scenario: technical design stays out of the issue description
- **WHEN** the issue description is composed
- **THEN** it carries the business "what" only and never the detailed technical design, which remains in design.md

## ADDED Requirements

### Requirement: No description write replaces a person's words

Before each write of the issue description, the first included, the overlay SHALL read the present description and compare it with the text the last sync left.
It SHALL write only when the two are equal, or when no sync has written yet and the description is empty.
Otherwise, and when the description cannot be read, it SHALL leave the description as it is and record the skip in the attempt_log.

**Trust boundary**: the description as Linear returns it on reading; an edit made between that reading and the write is not seen, because linear-cli offers no conditional update.

#### Scenario: bind finds a description a person wrote
- **WHEN** the Backlog to Todo bind occurs, the issue already has a description, and the change has no linear-description.md
- **THEN** the overlay leaves the description as it is and records the skip in the attempt_log

#### Scenario: a person has changed the description since the last sync
- **WHEN** the sync or edit operation runs and the present description differs from linear-description.md, an emptied description included
- **THEN** the overlay leaves the description as it is and records the skip in the attempt_log

#### Scenario: the present description cannot be read
- **WHEN** a description write is due and reading the present description fails
- **THEN** the overlay does not write the description, records the skip in the attempt_log, and local work continues

### Requirement: A person decides about their edit of the description

When the overlay leaves a description because a person wrote or changed it, it SHALL show the person steering the session what differs and let them decide whether the edit goes into proposal.md or may be replaced.
proposal.md remains the source of the description, and the overlay SHALL NOT take an edit of the issue description into proposal.md without that decision.

#### Scenario: the edit is taken into proposal.md
- **WHEN** the person decides that the edit belongs in the change
- **THEN** it is written into proposal.md, and the next description is distilled from there

#### Scenario: the edit may be replaced
- **WHEN** the person decides that the text they were shown may be replaced
- **THEN** the overlay writes the description only if it still equals that text

### Requirement: The change keeps the description the last sync left

After a description write the overlay SHALL read the description back and keep it, as Linear returns it, in linear-description.md in the change directory, committed with the change.
When its words differ from those sent, the overlay SHALL NOT keep it and SHALL show the person steering the session the difference.

**Reason**: Linear may store Markdown in another form than it received, so a comparison with the text that was sent could report an edit nobody made.

#### Scenario: the description is read back after a write
- **WHEN** a description write succeeds and the text read back differs from the text sent in formatting at most
- **THEN** linear-description.md holds the text read back

#### Scenario: somebody edits right after the write
- **WHEN** the text read back differs in its words from the text sent
- **THEN** linear-description.md is left as it was, and the person steering the session is shown the difference
