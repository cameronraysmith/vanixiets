# Rules for the four marks

Every component of a repository on this pattern carries one of four marks.
A reader must be able to tell from the mark alone whether a component can be relied on today.

## [realized]: works today

Typical members: the check that generated files equal regenerated ones, the check of row types against the Arrow schema, a validator for contracts, the end-to-end test.

A component gets this mark when a check that can fail runs on every change and passes.
A tool that is available ready-made and not yet covered by such a check is still [build].

## [build]: needed and not yet there

Typical members: the comparison of table schemas with the map, the conformance test of a layer for outside vocabularies, a generator that does not exist ready-made.

Say who or what does the step meanwhile, a person or a language model, and which check catches a mistake.
Settle an open choice between two such components on the first real domain that needs one, not in the abstract.

## [deferred]: optional, parked with a trigger

Typical members: a proof that the Rust code matches the map, pinned query plans, a schema language shared by several languages.

Each entry names the event that would start it, for example "when a second query engine appears" or "when an invariant is costly enough to earn a proof".
An entry without such an event is a wish; remove it.

## [concept]: only an idea

Typical members: an analogy from mathematics, or a picture of the whole system as one function.

Nothing enforces a component with this mark, and it never moves to another one.
Never cite it as a reason that something is correct.
