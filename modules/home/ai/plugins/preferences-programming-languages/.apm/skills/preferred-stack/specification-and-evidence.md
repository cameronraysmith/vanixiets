# Specification and evidence

Read this when choosing the language of a specification, a test tool, a model checker or a prover.
How far to verify a promise is decided for each promise, in `preferences-validation-assurance`, "How far to verify a promise"; this page only names the tool once that is decided.

| Role | Tool | State | Why | What would change it | Checked |
|---|---|---|---|---|---|
| Specification of types, contracts and architecture | Lean 4, with its core library; mathlib only when a proof needs it | Ready | One language states the types, runs the functions that code is compared with, and holds a proof when one is earned | A language that does all three with a lighter toolchain | 2026-12-26 |
| Comparing code with the specification | proptest, on the cases the Lean functions run on | Ready | Generated cases reach inputs nobody listed, and a failing case is shrunk | | 2026-12-26 |
| Test runner for Rust | `cargo test`; cargo-nextest while editing and in a development shell | Ready | nextest gives a process per test, time limits and retries | crate2nix running it by itself, so that the checks in Nix use the same runner | 2026-12-26 |
| A campaign of planted faults over a whole suite | cargo-mutants | On trigger: a suite whose gaps are to be found | It names places where a fault would pass every test. The one fault planted by hand for each check is required and needs no tool (`preferences-validation-assurance`) | | 2026-12-26 |
| A design whose correctness depends on the order of events, a crash or several processes | Veil, a framework in Lean 4 that checks a model and can then prove it | Usable; tried | Model, check and proof stand in the language of the specification | TLA+ with its checkers is the documented alternative, and the tool that `design-model-checking` describes until it describes Veil | 2026-12-26 |
| A promise about such a design that must hold without bounds | A proof in Veil, about the model that was checked | On trigger: the promise is worth a proof | | | 2026-12-26 |
| Proofs about Rust code | Charon and Aeneas, which lift Rust into Lean | On trigger: the promise passes the rule in `preferences-validation-assurance` | The proof is about the code that runs, not about a model of it | | 2026-12-26 |

## Traps

- **cargo-nextest is not built into crate2nix's checks** (seen in its documentation of December 2026, which shows a check of one's own that runs it).
  Without such a check the tests in Nix run under the plain harness, so a test that passes only under nextest's settings fails there.
- **Aeneas takes a subset of safe Rust:** no unsafe code, no concurrency, and inside safe Rust neither `break` or `continue` to an outer loop, `return` in a nested loop, nor a generic type instantiated with a mutable reference (seen in the README of its main branch on the day above).
  Charon, its front end, calls itself beta software.
  `refinement-driven-development`, `references/lift-charon-aeneas.md`, has the versions and the commands.
- **Veil makes no promise of stability** that its README states; it follows one release of Lean at a time.
- **Veil's models are longer and its runs slower than those of TLA+** (tried on one design, on Lean 4.36.0): it found the same planted faults.
  It is a Lean library with others below it, not one program, so a check needs it built or packaged first.

## Owned by other skills

| Role | Choice | Skill |
|---|---|---|
| Checkers that read Rust directly, for arithmetic limits and unsafe code | Kani, Verus | `preferences-validation-assurance` |
| Contracts in code, property tests in other languages | `contracts` in Rust, icontract with CrossHair in Python | `executable-specification-testing` |
| Acceptance tests | one runner for each language | `bdd-step-definitions` |
| Writing and checking the model of a design | The method; its commands are those of TLA+ | `design-model-checking` |
