---
name: spec-anchored-architecture
description: >-
  Keep a type-checked Lean specification as the map of a codebase, with no proofs required. Use when starting a service or repository, or when changing or reviewing how its types, modules and effects fit together, in any language; also to say which source is authoritative for a type or a table. This is the pattern earlier called Nucleus. Not for a change that leaves types and module boundaries as they are.
---

# Spec-anchored architecture

This is the pattern earlier called Nucleus: a repository keeps one type-checked Lean specification as the map of its code, and keeps every program that realizes the map in step with it.
`refinement-driven-development` defines the term realization, which covers stored data as well as code.

A project that uses it documents its own stack, directory tree and exclusions in its own repository, where they can be checked against the code.

## Keep the map

Keep, wherever feasible, one Lean specification for every codebase, regardless of the implementation language.
It is the map of the whole: the types and which states they allow, the transformations between them, the interfaces to storage and other effects, and which part may depend on which.
It has to type-check, and it need not prove anything.
That is what earns its place, even where it repeats the implementation's types: it holds the parts together without the details of the code, so no further case has to be made for it.
People and agents work on that map alone, before and beside the code, and then write the code that realizes it.
It stays in the repository beside the code, and it is the record of the design: whoever asks how the system is meant to fit together reads the map.

Record in one line of the repository's development documentation that it has a map, or, where none is feasible, that it has none and why.
Designs cite that line and do not argue the question anew.
A codebase that could have a map and has none breaks this rule.

[references/worked-map.md](references/worked-map.md) shows a map of a small system; read it before writing your first one.

**Set `autoImplicit` to `false`, in the lakefile or in every file.**
By default Lean takes an unknown name in a signature for a new variable, so a map whose names point to nothing still type-checks.

A map that type-checks can still describe a fault, so let the types prevent it: a save that demands the version its decision was made on cannot be called without saying which one that was.
Where the danger lies in the order of events, in a crash or in several processes, the map does not show it; use `design-model-checking`.

How to work with it:

- **Change the map first.** A change of design starts there, is settled there, and then goes into the code.
- **Leave open what is open.** A function whose behaviour is not settled stands as a signature in a structure, and not as a definition with `sorry`, Lean's mark for a missing part.
- **Write a rule out where it can be computed.** A `decide` written as a Lean function runs, and the implementation can be compared with it.
- **Keep effects abstract.** The map gives the signatures of reading, saving and sending; what carries them out belongs to the code.
- **Start with core Lean.** Add mathlib only when a proof needs it.
- **Prove only what earns it.** Whether a promise needs a proof is a separate and later question, which `preferences-validation-assurance` answers; the map is kept either way. Gate each theorem that a claim or another result depends on with `#print axioms`, as `refinement-driven-development` shows in `references/lean-spec-patterns.md`.

## One authority for every fact

Every fact has one authority, and everything else that states it is derived from that authority or checked against it.
To change a fact, change its authority, never a derived copy.
Generated files are never edited by hand, and where they are committed, a check regenerates them and compares.

| Fact | Authority | Derived or checked |
|---|---|---|
| Structure of the domain: types, invariants, transitions | The map | The domain types of every program |
| Which part may depend on which | The map | The dependencies in the build files |
| Columns of a table | One schema per table, written in the types of Apache Arrow | Row types in every language, table definitions, stored tables, contracts |
| Meaning of a field in an outside vocabulary | A curated layer, where the project has one | Ontology and exchange formats |

Domain types are written straight from the map, for example as Rust enums and structs, with no schema language between that would lose the alternatives.

Table schemas have one Arrow authority each.
The project names it, nothing else defines the same table, and `preferences-data-modeling` says how that schema may come about.
That schema is also checked against the types in the map, or the tables drift from it unseen.

Structure and meaning are kept apart.
No check described here says whether a column was given the right term of an outside vocabulary; a curator judges that, and `preferences-data-modeling` describes the layer that holds it.

## Order of work

1. Write the map, and type-check it on every change from the first day.
2. Name the authority for each table's schema, and derive or check the row types.
3. Write the programs that realize the map. From the first commit of each function that the map writes out, compare its results with the code's.
4. Add the comparisons of names and of dependencies as the codebase can afford them.

## Read the structure back and compare

Writing code from the map does not keep the two together.
A check reads the structure back out of the code and compares it with the map.
When several programs realize one map, compare each of them with the map and not with each other: two programs can agree and both have left the map.

Four guards keep the two together:

1. The map type-checks before every merge, with `autoImplicit` off.
2. Every part of the map names what realizes it, or is marked as planned, or says why nothing ever will; and every public item of the code is in the map or on a list of exceptions with reasons.
3. The dependencies between the parts of the code are ones the map allows.
4. The functions of the map are run, and their results are compared with those of the code on the same generated cases.

Guards 1 and 4 are the rule, guard 4 from the first commit of the function concerned; `refinement-driven-development` says how.
Guards 2 and 3 are added, in this order, as a codebase can afford them; [references/names-and-dependencies.md](references/names-and-dependencies.md) is a working recipe for both.
Everything further for Rust, up to proof, is in `refinement-driven-development` too.
In a language without that route, such as Python, guard 4 and human review are the evidence, and `preferences-validation-assurance` says how much it is worth.

Beside these guards, at least one test follows one request through the whole path, from a type in the map to the result that is served.
Contracts at the boundary between two parts of a system that each have their own vocabulary belong to `preferences-bounded-context-design`.

When the map and the code disagree, someone decides which of them is wrong; `refinement-driven-development` says how.
If it is the map, change the map first and let the programs follow.
Never regenerate the map from the code: it would then always agree and say nothing.
Each difference removed leaves a check behind that would show it returning.

## Say what a check shows

- Whoever calls a component verified names the check that shows it, and what that check does not compare.
- A step done by a person or a language model is called that, never an automatic translation.

## Mark what is built, planned or only an idea

A design describes more than exists, so each component carries a mark that says how far it can be relied on:

- **[realized]**: works today, and a check that can fail runs on every change and passes.
- **[build]**: planned; needed and not yet there.
- **[deferred]**: optional, with the event that would start it written down.
- **[concept]**: only an idea that helps to read the design; nothing enforces it.

[references/maturity-tiers.md](references/maturity-tiers.md) has the rules for giving and changing a mark.

## Where the neighbouring questions belong

| Question | Skill |
|---|---|
| What is wanted, and what is assumed about the world | `preferences-requirements-engineering` |
| How to shape domain types, and how to write alternatives in each language | `preferences-domain-modeling`, `preferences-algebraic-data-types` |
| Whether a design survives every order of events | `design-model-checking` |
| Whether the code does what the map says | `refinement-driven-development` |
| How a table's schema may come about, and the layer for outside vocabularies | `preferences-data-modeling` |
| How much evidence a promise needs | `preferences-validation-assurance` |
| How to treat unfinished proofs | `preferences-essential-complexity` |
| How to build a check with Nix | `preferences-nix-checks-architecture` |
| Which technology to choose by default | `preferred-stack` |
