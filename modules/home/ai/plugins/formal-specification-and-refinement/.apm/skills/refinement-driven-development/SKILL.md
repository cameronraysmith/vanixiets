---
name: refinement-driven-development
description: Make code, stored data and their specification agree, and keep them so; this is the core of regulated contract refinement. Use when code and a settled specification or written rule say different things, whichever side is wrong; when writing code from a specification; when adding the check that would show the next difference; when a domain type is stored in a table, a file or a message; or to find the law a check serves. Compare names and structure, run both on the same cases, and prove properties of Rust through Charon and Aeneas where a promise earns it.
---

# Refinement-driven development

Code and its settled specification must agree, whether the specification is written in Lean or is a rule in prose.
Where they differ, decide case by case which side is wrong, put that side right, and leave a check behind that would have shown the difference.

This way of working is called regulated contract refinement, after its three terms:

- A **contract** is what is promised: the types of the vocabulary, what is assumed and what is guaranteed, written in the specification.
- A **realization** is what keeps the promise, code or a stored representation. It is not trusted, and it may be replaced or written again; what is kept are the contracts and the facts that cannot be computed again.
- A **regulator** is a check that is bound to one clause of a contract and can fail: a type, a proof, a test or a monitor at run time.

How strong the evidence is belongs to the regulator and not to the contract, so a proof in place of a test leaves the contract as it was.
The checks in this skill and its neighbours serve eleven laws around one relation, refinement; [`references/the-laws.md`](references/the-laws.md) lists them and the skill that states each.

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
| Stored data and the type it stands for | Write and read back, compare the rows that the store accepts with those that the reader accepts, compare what the store computes | [Stored data](#stored-data) |
| Code and a rule in prose | A table of cases with expected results, written from the document and not from the code | [`references/run-both-sides.md`](references/run-both-sides.md#a-specification-in-prose) |
| A promise about Rust code that tests cannot settle | Lift the Rust into Lean and prove it there | [`references/check-translation-validation.md`](references/check-translation-validation.md) |

### Compare from the first commit

A function that realizes a rule of the specification is compared with that rule on the same cases from the commit that first contains it, in every implementation language.
This is a requirement, not something added later when there is time for it: the function is not finished without it.
The law it tests is this: for every input that the specification's conditions allow, the code succeeds and its result is among those the specification permits.
So cases are generated inside those conditions, and where the specification permits several results, the comparison asks whether the code's result is one of them and not whether two outputs are equal.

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

## Stored data

A table, a file or a message that holds a value of the specification realizes its type, as code realizes its functions; this is data refinement (J. N. Oliveira, "Transforming Data by Calculation", 2008).
The type stands in the specification with its alternatives: where it stands there as a string, none of the checks below says anything about it.
In the code stand two functions beside it, one that writes a value and one that reads it and returns an error for what means nothing.
For what the program itself writes and reads, four things are checked:

1. **Every value that the program accepts reads back as the same value,** through the real store.
   Try random values of the whole type and its edges: the largest, the smallest, and one finer than the store keeps.
   A value that would come back changed is refused when it comes in.
2. **The store and the reader accept the same rows.**
   Where the store can refuse rows, give both every combination of alternatives and missing values.
   Where it accepts more than the reader, as a column does that takes any JSON, write down what keeps the other rows out, for example that a single function writes the table.
3. **What the store computes is what the specification computes.**
   A query or an update that contains a rule is compared with the function of the specification like any other code; one that only fetches rows, as from a log of events, needs no such check.
4. **Rows written under an older specification keep their meaning.**
   Where the specification changes a type, it also gives the function from old values to new ones, and states that the operations that are kept give the same before and after it.
   Each old row, once carried over, reads as what that function makes of the value it read as before.
   For events, the conversion on reading does this (`preferences-event-sourcing`, "Changing event types").

Check 1 is for everything the program stores.
Checks 2 and 4 are for types with alternatives and for facts that cannot be computed again; check 3 is for every query that holds a rule.

Two cases have a check of their own:

- **What comes from outside:** each record gives a value or a refusal with its reason, and none is dropped in silence.
  A load is counted, and its check fails unless rows read = rows stored + rows already there, whose key was accepted before + rows refused, each with its reason.
  Write down what the format cannot say, such as a unit, and where it comes from instead.
- **What is computed from stored data:** the simple computation is the definition, and a faster one, such as an update in place or work split over machines, gives the same.
  A stored result is used again only for the same contract, the same versions of the code, its toolchain and the inputs, the same parameters and the same seed.
  Where "the same" is too strict, as for floating point or a trained model, write down the relation that takes its place, with its bound.

Where one value lies in two stores, both read as the same value; `preferences-distributed-systems` says which of them has the authority.

## When a proof is worth it

Tests are the default evidence, and a missing proof is not a failure of the method.
Lift the Rust into Lean and prove a promise about it only when the promise passes the rule in `preferences-validation-assurance`, "How far to verify a promise".
It passes when running code depends on it, a failure is costly or cannot be undone, and generated cases cannot reach what would cause the failure.
The proof comes on top of the comparison and does not replace it.

The lift has two steps, each a tool of its own: Charon turns the Rust into LLBC, a form with explicit borrows, and Aeneas turns that into a pure Lean model.
A theorem then says that the model agrees with the specification.

    Lean specification  --written by hand-->  Rust  --Charon-->  LLBC  --Aeneas-->  Lean model

Four traps in this lift are easy to miss, and the pages below say how to close them:

- **A build that succeeds is not a proof.** It passes with an `axiom`, and with only a warning with `sorry`; `#print axioms` shows both.
- **Aeneas ends with status 0 and writes an `axiom` for each library item it has no model for,** such as `HashMap` or `Mutex`.
- **A run that fails still writes files,** with bodies missing or closed with `sorry`.
- **A proof covers the lifted functions, under its hypotheses, and nothing else:** not the loader, not the callers, not concurrent or unsafe code, and not whether the specification is right.

Three words report the evidence here; `satisfaction-argument-audit` uses *Proved* and *Tested* in the same sense and reports everything else as a finding.

- *Proved*, for lifted Rust: only a theorem about the lifted code that passed the checks of `references/check-translation-validation.md`. A theorem about the specification alone is a result about the design.
- *Tested*: a comparison with the code that was seen to fail on a planted fault, with its inputs stated.
- *Open*: a statement with neither.

Eurydice, which turns Rust into C, is a different tool for a different purpose.
Avoid the word "extraction", which is used both for writing code from a model and for the lift from code to a model.

## References

| Open | When |
|---|---|
| [`references/the-laws.md`](references/the-laws.md) | Finding which law a check serves and the skill that states it |
| [`references/run-both-sides.md`](references/run-both-sides.md) | Adding or repairing a comparison; it has a complete example in Lean and Rust, and the table of cases for a rule in prose |
| [`references/lean-spec-patterns.md`](references/lean-spec-patterns.md) | Writing a specification that has to run, or marking a promise as proved or open |
| [`references/check-translation-validation.md`](references/check-translation-validation.md) | Choosing between tests and a proof, proving agreement, and before calling anything proved |
| [`references/lift-charon-aeneas.md`](references/lift-charon-aeneas.md) | Lifting Rust: versions, which Rust lifts, the commands and the Lean project |
| [`references/prior-art-idris2.md`](references/prior-art-idris2.md) | Porting an existing Idris2 specification to Lean 4 |

## See also

- `preferences-requirements-engineering` owns the companion question, whether the specification, together with what is assumed about the world, gives what was required; this skill owns whether the program meets the specification.
- `satisfaction-argument-audit` reviews both before a release or an outside claim.
- `executable-specification-testing` covers generators and property tests, `preferences-domain-modeling` the types on both sides.
