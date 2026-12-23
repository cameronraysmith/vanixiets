# Maturity tiers and promotion triggers

Every component of a repository on this pattern carries one of four tags.
A reader must be able to tell from the tag alone whether a component can be relied on today.

## [realized]: works today or is available ready-made

Typical members: the check that generated files equal regenerated ones, the check of row types against the Arrow schema, a validator for contracts, the end-to-end test.

A component enters this tier when a check that can fail runs on every change and passes.
Together these checks compute the structural drift as far as it is measured today.

## [build]: specific to the project, needed and not yet there

Typical members: the step from the specification to the table schemas, the conformance test of a semantic overlay, a generator that does not exist ready-made.

Say who or what does the step meanwhile, a person or a language model, and which check catches a mistake.
Settle an open choice between two such components on the first real domain that needs one, not in the abstract.

## [deferred]: optional, parked with a trigger

Typical members: mechanical proof that the Rust code refines the specification, pinned query plans, a schema language shared by several languages.

Each entry names the event that would start it, for example "when a second query engine appears" or "when an invariant is costly enough to earn a proof".
An entry without such an event is a wish; remove it.

## [concept]: a way of reading the design

Typical members: reading data contracts as gluing conditions between sections of a sheaf, or type modalities as roles of the parts of the stack.

Nothing enforces this tier and nothing is promoted out of it.
Never cite a member of it as a reason that something is correct.
