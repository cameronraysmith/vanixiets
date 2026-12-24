# Which tool in which language

| Language | Property tests | Contract or refinement type | Solver |
|---|---|---|---|
| Python | Hypothesis; icontract-hypothesis infers the strategy from the contract | icontract, checked at run time | CrossHair (Z3) |
| Rust | proptest; proptest-state-machine for sequences | `contracts` (runtime assertions); nutype (newtypes with a fallible `try_new`) | Kani (bounded model checking); Creusot (through Why3); Prusti (through Viper); Verus |
| Haskell | QuickCheck (shrinker separate from the generator); Hedgehog (integrated) | LiquidHaskell (refinement types, checked before running) | SBV |
| Lean 4 | Plausible, also as the tactic `plausible` | Subtypes `{x // p x}`, checked before running | `omega` for linear integer arithmetic, `lean-smt` |
| TypeScript | fast-check | Runtime validators used as smart constructors | None that is maintained and in common use; do not plan on one |

## Rust: similar attributes, different evidence

`contracts`, Kani, Creusot and Prusti all write `requires` and `ensures`, so say which one a contract is for:

- `contracts` asserts on the calls that happen.
- Kani checks the inputs of its harness; unwinding and input bounds limit what a pass says.
  A contract is checked by a `#[kani::proof_for_contract(f)]` harness and `cargo kani -Z function-contracts`.
  A harness that restricts its inputs proves the contract for those inputs only.
- Creusot, Prusti and Verus prove the annotated code for all inputs, with a solver.
- Aeneas is in no column: it translates Rust into Lean, where a proof about the code is then written.
  `refinement-driven-development` covers it.

`preferences-validation-assurance`, "How far to verify a promise", says when any of these is worth its cost.
