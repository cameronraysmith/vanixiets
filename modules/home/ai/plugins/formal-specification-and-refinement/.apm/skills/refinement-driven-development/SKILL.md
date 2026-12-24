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
- Every later commit that changes the function or the rule runs the comparison before it is merged.
- Where the rule is prose, the table of cases takes the place of the running specification, from the same commit on.
- Where the specification gives only a signature because the behaviour is still open, there is nothing to run yet; settle the rule before writing the function.
- What the comparison leaves out is written down beside it.

The Lean specification is kept whether or not anything is ever lifted or proved; `spec-anchored-architecture` has that rule and shows how to write it.
What is chosen case by case is how far the steps below go.

## From Lean to Rust, and back where a proof is wanted

Every project that writes Rust from a Lean specification takes the first leg and the check.
The lift in the middle is only for a promise that earns a proof.

    Lean 4  --refine/lower-->  Rust  --Charon-->  LLBC  --Aeneas-->  Lean 4

The first leg, *refine/lower*, takes the Lean 4 specification forward into a Rust implementation.
This is human authoring assisted by an LLM, never an automatic generator: you write the spec, run `lake build`, then write the Rust by hand.
Code that is to be lifted has to stay in the subset that Charon and Aeneas can consume; other code follows `preferences-rust-development` without that limit.
Open `references/refine-and-lower.md` for the safe subset and the ownership-intent annotations.

The second leg, *lift*, is the composite Rust → Lean, equal to Aeneas ∘ Charon, and its two sub-steps stay visibly distinct.
Charon translates Rust into LLBC, the borrow-explicit Low-Level Borrow Calculus IR emitted as JSON (the `charon-ml` OCaml library reads that JSON).
Aeneas then translates LLBC into a pure functional Lean model by symbolic execution, with backward functions modeling `&mut`; Aeneas also targets Coq, F*, and HOL4, but this skill uses the Lean backend.
Open `references/lift-charon-aeneas.md` for the symbolic-execution account and the Nix-flake invocations.

The third leg, *check*, gathers evidence that the implementation agrees with the original spec.
By default that evidence is testing: the executable Lean spec gives the expected results, and the Rust code runs against it on the same cases, with no lift.
For a promise that earns a proof, the lifted model is shown to refine the spec (the ⊑ order) or to be functionally or observationally equivalent to it.
The discipline of producing an artifact and then proving it matches the spec a posteriori is translation validation, after Pnueli, Siegel, and Singerman.
Open `references/check-translation-validation.md` for the three check tiers and `references/methodology.md` for the full iteration cycle.

## Vocabulary in one breath

The fixed terms are *refine/lower* (Lean → Rust), *lift* (Rust → Lean, equal to Aeneas after Charon), and *check* (tests against the specification by default, translation validation where the code was lifted).
Never write the bare word "extraction": it points in both directions here — model to code and code to IR — and collides with itself.
Aeneas is a semantics-preserving functional translation, not a transpiler; Eurydice (Rust → C) is the genuine transpiler sibling in this ecosystem, and both consume Charon's LLBC.
See `references/vocabulary.md` for the full term mapping and the hazard in detail.

## When not to use it

Do not lift or prove where that buys nothing; the specification is still kept and type-checked, and the code is tested against it.
Do not reach for it when the goal is simply to transpile Rust to C: that is Eurydice's job, not this skill's, and the lift-and-check round trip would be wasted effort.
Do not reach for it for table, column and record schemas: the round trip covers the domain's algebra only, and no schema is generated from the Lean specification.
Domain types are written straight from the specification, while each table has one Arrow schema as its authority, written by hand in the language that owns the writes or generated from a schema language, LinkML being one option.
`preferences-data-modeling` has that division in full, and `spec-anchored-architecture` says which source is authoritative in a repository built around a Lean specification.

Before the first lift on a new machine, confirm each tool is present and version-matched and stand up the Lean backend that the proofs need; `references/toolchain-setup.md` covers that one-time setup and a tier-0 smoke test.

## Tests are the default evidence, proof is for what earns it

The comparison with the executable specification is required for every function that realizes a rule of it, as "Compare from the first commit" says; a proof comes on top of it and does not replace it.
It covers the fixed cases, generated cases and, for code that keeps state, generated sequences of commands.
Lift the code into Lean and prove the correspondence only for a promise that passes the rule in `preferences-validation-assurance`, "How far to verify a promise": running code depends on it, a failure is costly or cannot be undone, and generated cases cannot reach what would cause it.
The lift limits which Rust can be used, so it is spent where it changes what can be claimed.

A mechanical proof is the strongest result, and its absence is not a failure of the method.
`references/check-translation-validation.md` has the three tiers and how to choose, and `references/mathematics.md` the adjunction framing with its three honesty notes.

This skill's obligation is *P* ⇒ *S*, the refinement leg; its companion, *W* ∧ *S* ⇒ *R* — the satisfaction argument that the specification discharges the requirement in the presence of the world — is owned by `preferences-requirements-engineering`.

## References

| Reference | Open it for |
|---|---|
| [`references/run-both-sides.md`](references/run-both-sides.md) | The recipe for running specification and code on the same cases, a complete example in Lean and Rust, and the table of cases for a specification in prose |
| [`references/methodology.md`](references/methodology.md) | The working cycle with tests as the default, and the commands of the lift for a promise that earns a proof |
| [`references/mathematics.md`](references/mathematics.md) | The Galois/adjunction framing (α ⊣ γ; Φ = α∘γ ≈ id) and the three honesty notes |
| [`references/vocabulary.md`](references/vocabulary.md) | The term mapping, the "extraction" hazard, and transpiler vs functional translation |
| [`references/lean-spec-patterns.md`](references/lean-spec-patterns.md) | Dependently-typed domain modeling in Lean 4, the executable/decidable fragment, and Plausible |
| [`references/refine-and-lower.md`](references/refine-and-lower.md) | Forward Lean → Rust, the Aeneas/Charon-safe Rust subset, and ownership-intent annotations |
| [`references/lift-charon-aeneas.md`](references/lift-charon-aeneas.md) | Charon then Aeneas, symbolic execution, backward functions, and Nix-flake invocation |
| [`references/toolchain-setup.md`](references/toolchain-setup.md) | Confirming the toolchain works before starting, the tier-0 translation-validation smoke test, and the Lean backend (lake/elan/cache) setup |
| [`references/check-translation-validation.md`](references/check-translation-validation.md) | The three check tiers, tests as the default evidence, refinement vs equivalence, and when a proof is worth its cost |
| [`references/diagramming.md`](references/diagramming.md) | Optional tooling: the type-graph.json schema spec, the three emitters as specification, Mermaid v1, SVG fallback, and future work |
| [`references/prior-art-idris2.md`](references/prior-art-idris2.md) | Porting an existing Idris2 specification to Lean 4: what corresponds cleanly to Rust, common divergences, and a construct-by-construct table |

## See also

- `spec-anchored-architecture` — the Lean map of a codebase in any language, which source is authoritative for each fact, and the comparison of names and dependencies.
- `design-model-checking` — trying the orders of events of a design before its code; it says nothing about the code.
- `preferences-domain-modeling` — DDD aggregate design, smart constructors, and making illegal states unrepresentable, the source discipline for the Lean spec leg.
- `preferences-theoretical-foundations` — category and type theory and the home of the adjunction framing this skill leans on.
- `preferences-requirements-engineering` — owns the WRSPM pentad and its companion obligation `W ∧ S ⇒ R`, the satisfaction argument the specification discharges against the requirement in the presence of the world, while this skill owns `P ⇒ S`, the refinement leg the two share.
- `preferences-algebraic-laws` — functor/monad laws and property-based testing, for laws tested alongside the comparison.
- `preferences-validation-assurance` — severity, evidence quality, and the confidence promotion chain that calibrates which check tier suffices.
- `preferences-architecture-diagramming` — format selection and diagram compendium conventions that the type-system diagramming leg specializes.
- `preferences-rust-development` — the Rust conventions the code follows, within the Aeneas/Charon-safe subset where it is to be lifted.
- `preferences-data-modeling` — table schemas and their authority, which this skill's comparison of domain code does not cover.
