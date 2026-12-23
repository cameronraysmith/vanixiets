---
name: nucleus-platform
description: >-
  The Nucleus pattern for a spec-anchored repository: a Lean 4 specification is
  the structural source of truth, realizations in other languages descend from
  it, each table has one Arrow schema authority, and checks reconstruct
  the specification from the realizations to measure drift. Use when starting
  or operating a repository on this pattern, deciding what is authoritative for
  a type or a table schema, placing its conformance checks, or giving a
  component a maturity tier. The stack, the directory tree and the tools are
  the project's own to choose and document. Do not use for generic
  data-platform or agent-orchestration work.
---

# Nucleus platform

Nucleus is a pattern for a repository that keeps one specification and several realizations of it in step.
A Lean 4 specification holds the structure, the realizations are written or generated from it, and checks read the structure back out of the realizations and compare.

The specification comes before the code and is worth keeping by itself.
It is a type-checked map of how the parts of the codebase should fit together: people and agents work on it first, settle a change to the architecture there, and then write the code that realizes it.
It need not prove anything; proofs are optional and are added where a promise earns one.
`preferences-theoretical-foundations` has the rule for keeping such a map and what keeps it true (Rule 7 in `references/practitioner-rules.md`).

This skill holds the pattern and nothing else.
A project that uses it documents its own stack, directory tree and exclusions in its own repository, where they can be checked against the code.
For default technology choices see `preferences-rust-development`, its application stack page.

## The operator

The pattern is one operation, ◯ = R ∘ L.

- **L**, the forward leg, named Descent, takes the specification S to its realizations.
- **R**, the reconstruction, recovers the structure from the realizations and compares it with S.

A realization is in step when it is a fixed point of ◯: reconstructing from it gives back S, within a stated tolerance.
What does not come back is the drift, called the holonomy.
Work on the repository should lower the drift step by step, and each step should leave a check that would show it returning.
Drift found in use can also show that the specification is wrong; then change the specification first and let the realizations follow.

The name is mathematical: ◯ is a Lawvere-Tierney nucleus, an idempotent, inflationary, meet-preserving modality.
That reading guides the design and no compiler enforces it; `preferences-compositional-continuous-verification` owns the closure-operator framing.

## What is authoritative for what

Every fact has one authority, and everything else that states it is derived from that authority or checked against it.

| Fact | Authority | Derived or checked |
|---|---|---|
| Structure of the domain: types, invariants, transitions | The Lean specification | Rust types, and Python types where the project has them |
| Physical schema of a table | One Arrow schema per table | Row types in every language, table definitions, contracts |
| Meaning of a field in an outside vocabulary | The curated overlay, where the project has one | Ontology and exchange formats |

### The domain goes straight from Lean

Domain types are rich in alternatives, and the code matches on them exhaustively.
Write them from the specification directly, as Rust enums and structs, with no schema language between that would lose the alternatives.

### Tables have one Arrow schema

A table is a product of columns, so little is lost by describing it in a schema language, and several authorities are workable: an Arrow schema written in Rust, one generated from the Lean specification, or one generated from a schema language such as LinkML.
The pattern does not choose between them.
It requires that the project names one, that nothing else defines the same table, and that a check fails when a row type or a stored table disagrees with it.
Whichever authority it names, a check also compares that schema with the types in the specification, or the tables can drift from the very thing the pattern is named for.
Where a domain value with alternatives is stored in a table, say how, for example a column for the alternative and nullable columns for its fields, and test that writing and reading a value returns it.

This split between the domain and its tables is the lowering-path bifurcation, which `preferences-data-modeling` defines in full.

### Meaning in outside vocabularies is separate

Which ontology term a column stands for is curated knowledge, not a consequence of the specification.
A project that needs it keeps it in an overlay joined to the table schema, and LinkML is a good tool for that; a project that does not need it leaves the layer out.
[references/linkml-data-model.md](references/linkml-data-model.md) describes the overlay and the generation path.

The overlay stays outside ◯.
The round trip measures structural drift and says nothing on whether a term was bound correctly.
A test can check the form of the overlay; whether a term is the right one is for a curator to judge.

## The legs in practice

Down L, in build order:

1. Write the specification: the domain types, the abstract signature of the effects such as read, scan and commit, and the pipeline steps as typed functions. Type-check it on every change from the first day.
2. Settle the authority for table schemas and derive the row types from it.
3. Write the realizations: compute, storage and serving. Effects get their handlers here, never in the specification.

Back up R, as checks the build runs:

- Generated files equal what regenerating them gives.
- Row types and stored tables match the Arrow schema, and the Arrow schema matches the specification.
- Stored values satisfy the constraints a schema cannot express, such as ranges and relations between columns.
- The domain implementation agrees with the specification on generated cases; `refinement-driven-development` owns this comparison and its stronger, mechanical form.
- Contracts at the boundaries are valid and agree with the tables behind them (`preferences-bounded-context-design`). Write one for the output of a bounded context once it has two kinds of consumer, or one consumer in another context.
- One path runs from specification to served result.

Gate the specification itself on the axioms it uses, with `#print axioms`, so that no claimed result rests on an unintended one or on an unfinished proof; `preferences-essential-complexity` says how to handle unfinished proofs as debt.

`preferences-nix-checks-architecture` owns how such checks are built, and `preferences-validation-assurance` how much each is worth.

## Maturity tiers

A design of this kind describes more than exists, so each component carries a tag that says which part it is:

- **[realized]**: works today or is available ready-made.
- **[build]**: specific to the project, needed and not yet there.
- **[deferred]**: optional, with the event that would start it written down.
- **[concept]**: a way of reading the design that nothing enforces.

[references/maturity-tiers.md](references/maturity-tiers.md) has the rules for placing and promoting a component.

## Invariants

- Lean is the structural source of truth, written before the code and type-checked throughout, with or without proofs; no schema language is described as one.
- Each table has one Arrow schema authority, named by the project; checks compare it with the specification above and the row types below.
- Domain types come directly from Lean; every table row type is generated from the table's authority or checked against its Arrow schema.
- The round trip is structural; meaning in outside vocabularies is outside it and needs a curator.
- Generated files are never edited by hand, and a check regenerates them.
- A step maintained by a person or a language model is called that, never a deterministic translation.
- A component claimed to be verified names the check that shows it.

## Who owns the techniques

| Question | Skill |
|---|---|
| Requirements above the specification | `preferences-requirements-engineering` |
| Domain types, and sums and products in each language | `preferences-domain-modeling`, `preferences-algebraic-data-types` |
| Lean to Rust and back | `refinement-driven-development` |
| A Lean specification beside code that is not Rust | `preferences-theoretical-foundations` |
| Arrow, Lance and table contracts | `preferences-data-modeling` |
| Pipelines and assets | `preferences-workflow-orchestration-algebra` |
| Repository modules, builds and packages | `preferences-nix-development` |
| Continuous integration | `preferences-nix-ci-cd-integration` |
