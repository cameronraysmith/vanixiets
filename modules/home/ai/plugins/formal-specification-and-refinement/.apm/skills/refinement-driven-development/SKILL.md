---
name: refinement-driven-development
description: Make code and its specification agree, and keep them so. Use when code and a settled specification or written rule say different things, whichever side is wrong; when writing code from a specification; or when adding the check that would show the next difference. Compare names and structure, run both on the same cases, and prove properties of Rust through Charon and Aeneas where a promise earns it.
---

# Refinement-driven development

Code and its settled specification must agree, whether the specification is written in Lean or is a rule in prose.
Where they differ, decide case by case which side is wrong, put that side right, and leave a check behind that would have shown the difference.

## When code and specification differ

1. **Write the difference down as one case:** the input, what the specification says, with its line or sentence, and what the code does when you run it.
2. **Decide which side is wrong for that case.** Neither side wins by default. Go back to what was wanted: the requirement, an agreed example, or the person who owns the rule. If none of them settles it, ask, and do not pick the side that is easier to change.
3. **Change the side that is wrong.** When that is the specification, change it first and then see what else in the code depends on it. Never regenerate or copy one side from the other to make them agree, because they would then always agree and say nothing.
4. **Leave a check that shows this difference,** and see it fail once, on the old state or on a planted fault. Choose it from the table below.
5. **Look for the same mistake nearby:** the other rules in the same document, and the other places that apply this rule.

If the specification is not settled yet, settle it first: `spec-anchored-architecture` for types, modules and effects, `design-model-checking` where the order of events or a crash between two steps matters.

| What must agree | The check | Where it is described |
|---|---|---|
| Names, structure and dependencies | Compare the parts of the Lean map with the items of the code, in both directions | `spec-anchored-architecture` |
| Decisions and results | Run both on the same cases and compare the outputs; this is the default | [`references/run-both-sides.md`](references/run-both-sides.md) |
| Code and a rule in prose | A table of cases with expected results, written from the document and not from the code | [`references/run-both-sides.md`](references/run-both-sides.md#a-specification-in-prose) |
| A promise about Rust code that tests cannot settle | Lift the Rust into Lean and prove it there | [`references/check-translation-validation.md`](references/check-translation-validation.md) |

### Compare from the first commit

A function that realizes a rule of the specification is compared with that rule on the same cases from the commit that first contains it, in every implementation language.
This is a requirement, not something added later when there is time for it: the function is not finished without it.

- That commit brings the function's fixed cases, its random cases where the inputs are too many to try all, and a deliberate change that the comparison notices.
- For code that keeps state, a case is a sequence of commands.
- Every later commit that changes the function or the rule runs the comparison before it is merged.
- Where the rule is prose, the table of cases takes the place of the running specification, from the same commit on.
- Where the specification gives only a signature because the behaviour is still open, there is nothing to run yet; settle the rule before writing the function.
- What the comparison leaves out is written down beside it.

The Lean specification is kept whether or not anything is ever lifted or proved; `spec-anchored-architecture` has that rule and shows how to write it.

## Writing Rust from a Lean specification

Nothing generates the Rust: a person or a model writes it by hand from the specification, in the project's own style (`preferences-rust-development`), and the comparison ties it to the specification.
Neither code nor a table schema is generated from the specification; `preferences-data-modeling` says who owns the schemas.
Only code that is to be lifted has to stay in the part of Rust that Charon and Aeneas can take.

## When a proof is worth it

Tests are the default evidence, and a missing proof is not a failure of the method.
Lift the Rust into Lean and prove a promise about it only when the promise passes the rule in `preferences-validation-assurance`, "How far to verify a promise": running code depends on it, a failure is costly or cannot be undone, and generated cases cannot reach what would cause it.
The proof comes on top of the comparison and does not replace it.

The lift has two steps, each a tool of its own: Charon turns the Rust into LLBC, a form with explicit borrows, and Aeneas turns that into a pure Lean model.
A theorem then says that the model agrees with the specification.

    Lean specification  --written by hand-->  Rust  --Charon-->  LLBC  --Aeneas-->  Lean model

Four traps in this lift are easy to miss, and the pages below say how to close them:

- **A build that succeeds is not a proof.** It passes with an `axiom`, and with only a warning with `sorry`; `#print axioms` shows both.
- **Aeneas ends with status 0 and writes an `axiom` for each library item it has no model for,** such as `HashMap` or `Mutex`.
- **A run that fails still writes files,** with bodies missing or closed with `sorry`.
- **A proof covers the lifted functions, under its hypotheses, and nothing else:** not the loader, not the callers, not concurrent or unsafe code, and not whether the specification is right.

Three words report the evidence, and `satisfaction-argument-audit` uses them in the same sense:

- *Proved*: only a theorem about the lifted code that passed the checks of `references/check-translation-validation.md`. A theorem about the specification alone is a result about the design.
- *Tested*: a comparison with the code that was seen to fail on a planted fault, with its inputs stated.
- *Open*: a statement with neither.

Eurydice, which turns Rust into C, is a different tool for a different purpose.
Avoid the word "extraction", which is used both for writing code from a model and for the lift from code to a model.

## References

| Open | When |
|---|---|
| [`references/run-both-sides.md`](references/run-both-sides.md) | Adding or repairing a comparison; it has a complete example in Lean and Rust, and the table of cases for a rule in prose |
| [`references/lean-spec-patterns.md`](references/lean-spec-patterns.md) | Writing a specification that has to run, or marking a promise as proved or open |
| [`references/check-translation-validation.md`](references/check-translation-validation.md) | Choosing between tests and a proof, proving agreement, and before calling anything proved |
| [`references/lift-charon-aeneas.md`](references/lift-charon-aeneas.md) | Lifting Rust: versions, which Rust lifts, the commands and the Lean project |
| [`references/prior-art-idris2.md`](references/prior-art-idris2.md) | Porting an existing Idris2 specification to Lean 4 |

## See also

- `preferences-requirements-engineering` owns the companion question, whether the specification, together with what is assumed about the world, gives what was required; this skill owns whether the program meets the specification.
- `satisfaction-argument-audit` reviews both before a release or an outside claim.
- `executable-specification-testing` covers generators and property tests, `preferences-domain-modeling` the types on both sides.
