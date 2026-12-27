# Specification and evidence

Read this when choosing the language of a specification, a test tool, a model checker or a prover.
How far to verify a promise is decided for each promise, in `preferences-validation-assurance`, "How far to verify a promise"; this page only names the tool once that is decided.

| Role | Tool | State | Why | What would change it | Checked |
|---|---|---|---|---|---|
| Specification of types, contracts and architecture | Lean 4, with its core library; mathlib only when a proof needs it | Ready | One language states the types, runs the functions that code is compared with, and holds a proof when one is earned | A language that does all three with a lighter toolchain | 2026-12-26 |
| Comparing code with the specification | proptest, on the cases the Lean functions run on | Ready | Generated cases reach inputs nobody listed, and a failing case is shrunk | | 2026-12-26 |
| Test runner for Rust | `cargo test`; cargo-nextest while editing and in a development shell | Ready | nextest gives a process per test, time limits and retries | crate2nix running it by itself, so that the checks in Nix use the same runner | 2026-12-26 |
| A campaign of planted faults over a whole suite | cargo-mutants | On trigger: a suite whose gaps are to be found | It names places where a fault would pass every test. The one fault planted by hand for each check is required and needs no tool (`preferences-validation-assurance`) | | 2026-12-26 |
| A design whose correctness depends on the order of events, a crash or several processes | Veil, a framework in Lean 4 that checks a model and can then prove it | Usable; tried | Model, check and proof stand in the language of the specification | | 2026-12-26 |
| A model of a design that already exists in it | TLA+ | Documented alternative | It stays until its version in Veil finds the same planted faults (`design-model-checking`) | | |
| A promise about such a design that must hold without bounds | A proof in Veil, about the model that was checked | On trigger: the promise is worth a proof | | | 2026-12-26 |
| Proofs about Rust code | Charon and Aeneas, which lift Rust into Lean | On trigger: the promise passes the rule in `preferences-validation-assurance` | The proof is about the code that runs, not about a model of it | | 2026-12-26 |

## Traps

- **cargo-nextest is not built into crate2nix's checks** (seen in its documentation of December 2026, which shows a check of one's own that runs it).
  Without such a check the tests in Nix run under the plain harness, so a test that passes only under nextest's settings fails there.
- **Aeneas takes a subset of safe Rust:** no unsafe code and no concurrency.
  Inside safe Rust it takes neither `break` or `continue` to an outer loop, `return` in a nested loop, nor a generic type instantiated with a mutable reference (all of this seen in the README of its main branch on the day above).
  Charon, its front end, calls itself beta software.
  `refinement-driven-development`, `references/lift-charon-aeneas.md`, has the versions and the commands.
- **Veil makes no promise of stability** that its README states; each release is for one release of Lean and carries its number.
- **Veil's runs are slower and its models longer than those of TLA+** (tried on one design, Veil at commit `3f76d54` on Lean 4.36.0).
  In Veil, 757,207 states took about 1 minute, 45 seconds of it loading, against half a second in TLA+.
  The Veil model had 660 lines against 209, though it also held an earlier variant of the design.
  Both gave the same verdicts in all runs and the same number of states wherever a promise holds, and Veil found the three planted faults.
- **Veil is a Lean library with others below it, not one program**, so a check needs it built or packaged first.
  That cost 2 minutes from nothing and 1.9 GB in the project (one Mac, Veil `v4.36.0` on Lean 4.36.0).
  `design-model-checking`, "What a project needs", has the rest.

## Owned by other skills

| Role | Choice | Skill |
|---|---|---|
| Checkers that read Rust directly, for arithmetic limits and unsafe code | Kani, Verus | `preferences-validation-assurance` |
| Contracts in code, property tests in other languages | `contracts` in Rust, icontract with CrossHair in Python | `executable-specification-testing` |
| Acceptance tests | one runner for each language | `bdd-step-definitions` |
| Writing and checking the model of a design | The method, and its commands in Veil | `design-model-checking` |
