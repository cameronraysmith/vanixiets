---
name: executable-specification-testing
description: Author one executable predicate and consume it three ways without redeclaration — runtime contract enforcement, property-test strategy inference, and SMT/concolic checking — and own the property-based-testing craft (generator and strategy design, shrinking mechanics, stateful and metamorphic testing) alongside design-by-contract as a named modality and the SMT/concolic rung. Load when wiring icontract, icontract-hypothesis, and CrossHair against a single contract; designing a generator, strategy, or shrinker; writing an algebraic-law, stateful/model-based or metamorphic property test; placing a technique on the example-to-proof rigor ladder; or choosing between samplers and solvers. Routes the laws of event replay to preferences-event-sourcing, the Lean-to-Rust round trip and Charon/Aeneas to refinement-driven-development, and severity, confidence, and the validation ladder to preferences-validation-assurance. Points up to atdd-outer-loop, whose Gate 1 loads this skill.
---

# Executable specification testing

This skill covers property-based tests, contracts checked at run time, and symbolic checks with a solver.
Which claim needs which of them is decided at Gate 1 of `atdd-outer-loop`; how far to go for one promise, up to a proof, in `preferences-validation-assurance`, "How far to verify a promise".

## One contract, three engines

Write the predicate once, as an icontract decorator, and let three tools read it.
Do not repeat it in a generator or in a second specification.

```python
@icontract.require(lambda width: 1e-3 <= width <= 1e6)
@icontract.require(lambda length: 1e-3 <= length <= 1e6)
@icontract.require(lambda factor: 1e-3 <= factor <= 1e3)
@icontract.ensure(lambda result: result > 0.0)
@beartype
def scaled_rectangle_area(width: float, length: float, factor: float) -> float:
    return (width * factor) * (length * factor)
```

| Engine | Call | What it does with the contract |
|---|---|---|
| icontract | none | Checks every real call and raises `ViolationError`; under `python -O` it checks nothing |
| icontract-hypothesis | `icontract_hypothesis.test_with_inferred_strategy(scaled_rectangle_area)` | Infers a Hypothesis strategy from the `@require` conditions only, with no `@given`; `infer_strategy(f)` shows it |
| CrossHair | `crosshair check geometry.py --analysis_kind=icontract` | Searches symbolically for an input that meets the preconditions and breaks a postcondition |

The tools read the contract independently of one another; nothing flows from one into the next.
beartype checks the shape of a value and icontract the predicate, so keep both.

A `@given` test can also draw its inputs from CrossHair, with `@settings(backend="crosshair", deadline=None, max_examples=20)` and `hypothesis-crosshair` installed.
That test does not read the contract: loading CrossHair switches off the runtime checks of icontract and deal for the whole process.
Assert the postcondition in the test itself, and run such tests in a process of their own, or every later test that relies on a contract passes whatever the code does.

Read [references/tool-integration-sharp-edges.md](references/tool-integration-sharp-edges.md) before installing this stack, or when `import hypothesis` or `crosshair check` crashes: icontract-hypothesis does not work with current Hypothesis versions without a small shim.

What to know when using them:

- **Silence from CrossHair is not a pass.**
  It prints nothing and exits with 0 also when it ran out of time or confirmed nothing.
  Run it with `--report_all`, which says `Not confirmed` for such a condition, and with `--per_condition_timeout=<seconds>`.
- **Write bounds as plain comparisons of one argument.**
  From `x > 0` and `x < 10` the bridge infers `integers(min_value=1, max_value=9)`.
  A condition it cannot turn into bounds becomes a `.filter(...)`, and a rare one then fails with `FailedHealthCheck`.
- **Prefer icontract to deal where CrossHair is used.**
  CrossHair reads both, but it drops `@deal.inv` without a word, and it skips a function marked `@deal.has` with `write`, `network`, `stdin` or `syscall`.
- **A solver is not simply stronger than a sampler; run both.**
  With `0 < width` as the lower bound above, a tiny width underflows the product to `0.0`.
  icontract-hypothesis finds this at once, because it runs the real floating-point code; `crosshair check` reports `Not confirmed` and no counterexample.
  In turn a sampler finds only what it happens to draw.

## Design by contract

- In Python, keep the runtime check switched on, because no type checker discharges the predicate.
- In Rust, `#[requires]`, `#[ensures]` and `#[invariant]` from the `contracts` crate become assertions.
  Switch one off only when a verifier has proved the same contract for every input that callers can pass, and not after a bounded search.
- A refinement or dependent type (LiquidHaskell, Lean) needs no runtime check.

"Contract" has other meanings in neighbouring skills, so say which one is meant:

| Meaning | Where |
|---|---|
| A condition on one routine or class, checked on real calls | here |
| A law that every instance of an abstraction satisfies, for all inputs | a property test, below |
| Conformance between a consumer and a provider ("contract test") | `preferences-validation-assurance` |
| Schema and meaning of data that crosses a boundary ("data contract") | `preferences-bounded-context-design` |
| The interface through which an effect is discharged | `preferences-theoretical-foundations` |
| Assumptions and guarantees that compose across components | `preferences-theoretical-foundations`, `references/assume-guarantee-contracts.md` |
| The operating envelope of an artifact | `preferences-compositional-continuous-verification` |

## Property tests

- **Design the distribution.**
  Bias the generator toward empty, single, maximal and off-by-one cases, and for floats toward zero, subnormal, infinite and NaN values.
- **Construct valid inputs instead of filtering for them**, for example `integers(min, max)` and not an unbounded draw with a filter.
- **Beware of a shrinker written by hand.**
  QuickCheck's `shrink` is separate from the generator, empty by default, and can produce values that break the generator's invariant; test its results against the precondition.
  Hedgehog, proptest and Hypothesis shrink through the generator and keep the invariant.
- **For a system with state, generate sequences of operations** and compare it with a simple reference model after each step.
  In Python this is `RuleBasedStateMachine` with `@rule`, `Bundle` and `@invariant`; in Rust `ReferenceStateMachine` and `StateMachineTest` from `proptest-state-machine`, started by `prop_state_machine!`.
  pytest runs a Python machine only through a line at module level, `TestLedger = LedgerMachine.TestCase`; without it the machine is never collected, and nothing says so when the file holds other tests that pass.
  The model must be simple enough to be obviously right and rich enough to tell the behaviors apart.
- **Where no expected value is known, assert a relation between two runs** (a metamorphic relation): `f(f(x)) == f(x)`, `f(shuffle(xs)) == f(xs)`, `area(scale(k, s)) == k*k * area(s)`, `decode(encode(x)) == x`.
  Where an independent expected value exists, assert that instead.
  For a stored domain type the round trip is only one of four checks (`refinement-driven-development`, "Stored data"), and `f(f(x)) == f(x)` does not show that a repeated message is safe, because another write can come between (`preferences-distributed-systems`, "Repeated messages").
- **Do not present a free theorem as a metamorphic relation.**
  `map(f).filter(p) == filter(p ∘ f).map(f)` follows from the polymorphic type; a test of it guards only against code that breaks parametricity.
- The laws of event replay are in `preferences-event-sourcing`, "Laws for replay".

## Which tool in which language

Read [references/cross-language-verification.md](references/cross-language-verification.md) when choosing a tool for Rust, Haskell, Lean or TypeScript.
Aeneas is not a solver: it translates Rust into Lean for a proof, and `refinement-driven-development` owns it.

Example, property, runtime contract, symbolic search, proof is a rule of thumb for increasing strength and not a law, as the underflow above shows.
Choose by what would show the claim to be false.

A Lean proof beside Python code is about the model: gate each proved law on `#print axioms` showing no `sorryAx`, and connect it to the code by a property test that mirrors the law, because no lift covers Python.

These tests join a change only where Gate 1 sends a proposition here; they never become a condition of the unit-test loop itself.
