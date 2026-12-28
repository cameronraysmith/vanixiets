---
name: bdd-step-definitions
description: >
  Bind formulated Gherkin to native step definitions across pytest-bdd, cucumber-rs, and cucumber-js. Load when writing or reviewing step glue, choosing a matcher (Cucumber Expression vs regex vs typed parser), structuring a per-scenario World or context, wiring feature discovery and the run command, or diagnosing a tautologically-green or private-state-piercing Then. Runner layer of the BDD/ATDD group; points up to the concept layer, never down.
---

# BDD step definitions

This is the runner layer of the BDD/ATDD group.
It assumes a scenario has already been discovered, judged worth automating, and formulated as declarative Gherkin by the concept layer above it (`atdd-outer-loop` for the routing gate, `bdd-gherkin-formulation` for the observable-outcome craft).
Its one job is to bind that `.feature` to executable step definitions in a specific runner without letting the automation drift away from the observable outcome the scenario names.
Everything here is one-directional: this skill points up to the concept layer and the wider fleet, and nothing in the concept layer depends on it.

## When this applies, and when not

Use a step-definition runner only once the when-BDD gate has passed.
The gate's litmus in short: automate as a scenario when it names an observable business outcome a non-author stakeholder would recognize and that outcome survives an implementation change.
If the behavior is an internal invariant, an algebraic law, or a single-function contract, it belongs in a unit, property, or law test instead.
The full is-BDD-the-right-tool boundary, the routing table with the mistakes it sorts away, is Gate 1 of `atdd-outer-loop`; do not restate that boundary here, and do not write step definitions for a behavior the gate would have routed elsewhere.

## The universal shape

Every runner in scope decomposes into the same four parts, and porting between them is mostly re-spelling these.
A `.feature` file holds the formulated Gherkin (authored under `bdd-gherkin-formulation`).
Glue holds the step definitions that match each step line to code.
A per-scenario World or context carries state between the Given, When, and Then of one scenario.
A run entry point binds features to glue, filters by tag, and executes.

## The divergence that matters: per-scenario World or context

The runners agree on the shape and disagree on exactly one thing worth internalizing: how a scenario's state is isolated and threaded.
pytest-bdd has no World object at all; state flows through pytest fixtures, and a step publishes its result by returning it under `target_fixture="name"`, which downstream steps then request by parameter name, one fresh function-scoped graph per scenario with no globals.
cucumber-rs makes the World a `#[derive(cucumber::World)]` struct, default-constructed fresh for each scenario and threaded into every step as `&mut World`.
cucumber-js makes the World the `this` of each step, a fresh instance of the class registered through `setWorldConstructor`, discarded when the scenario concludes even on a retry run.
The shared invariant beneath all three is that no scenario may observe state left by another, so a global mutable shared across scenarios is the classic flake and must not appear.

## Matching a step line

Prefer a Cucumber Expression (`{int}`, `{string}`, `{word}`) for readable matches and drop to a regular expression only when the expression cannot capture the shape.
pytest-bdd spells the expression form as `parsers.parse("{amount:d}")` with typed converters and offers `parsers.re(...)` as the regex escape hatch, while a bare string is an exact match.
cucumber-rs spells it as `#[given(expr = "...")]` versus `#[when(regex = r"^...$")]`, and additionally supports typed capture through any `FromStr` argument or a custom `#[derive(Parameter)]` type.
cucumber-js spells it as a Cucumber Expression string versus a `RegExp`, with the same `{int}`/`{string}` typing role.
Across all three, the typed capture (`:d`, `{int}`, a `FromStr` target) is what lets a step body receive a domain value rather than a raw string.

## Organize by domain concept, not by feature file

Bind steps by the domain concept they exercise, not one step-definition module per feature file.
A ledger suite, for example, can be split by capability (decider steps, service steps, grade steps) so each module is reusable across whatever features touch that concept, mirroring the ubiquitous language (see `preferences-domain-modeling`).
One step-definition file per feature file is the documented feature-coupled-step-definitions anti-pattern: it duplicates glue and couples reuse to file layout.
Its line-level cousin is the conjunction step, a single step that folds two facts into one line and forces its body to do two things.
That smell is owned upstream by `bdd-gherkin-formulation`, but it appears here as a step body that cannot stay single-purpose.

## Observable-outcome at the step body

Every Then binding reduces to a two-line rule.
First, bind the observed value from the public surface a real caller would use (the returned `Result`, the reconstructed state, `balance_of(store, _STREAM)`), never a private field.
Second, assert that value against an independent oracle, a literal you wrote by hand such as `== Active(60)` or `== Error(Overdraft())`, not a value the production path recomputes for you.

The one-line negative to recognize: a clock scenario that reaches `store.streams[_STREAM]` behind the `EventStore` protocol is a private-state-piercing Then that stays green even if the public read-through breaks; assert through the public surface instead.
This is the same trap that a Scenario Outline hits at scale when an Examples column holds a value the production path computes rather than an independent literal.
The full corpus lives canonically in `bdd-gherkin-formulation/references/observable-outcome-discipline.md`.
It holds the decider's independent literal oracles, the grade tautology, the shim smoke test written as a scenario, the weak `is_error()` that hides the domain reason, and the Scenario-Outline extension of the independent-oracle rule.
Do not duplicate that corpus here; cite the litmus and point.

## Binding, discovery, and run per runner

The three reference files each carry a minimal `.feature`, a step-definition file, a run command, and the runner-unique idioms.

| Runner | Bind features to glue | Run | Reference |
|---|---|---|---|
| pytest-bdd | `scenarios(files(...))` in the step module | `pytest` | [`references/pytest-bdd.md`](references/pytest-bdd.md) |
| cucumber-rs | `World::cucumber().fail_on_skipped().run_and_exit("tests/features/...")` in a `harness = false` `[[test]]` | `cargo test --test <name>` | [`references/cucumber-rs.md`](references/cucumber-rs.md) |
| cucumber-js | `paths` + `import` globs in the config | `npx cucumber-js` | [`references/cucumber-js.md`](references/cucumber-js.md) |

The pytest-bdd reference is the fullest and serves as the positive model; the other two re-anchor the same ledger narrative in their language's idiom.

## Traceability and CI wiring

Tag every scenario with one `@<spec>` capability tag and at least one `@req-<slug>` requirement tag, and let the runner surface them.
pytest-bdd applies each Gherkin tag as a pytest mark, so register the tags where the runner expects them and select with `pytest -m <tag>`.
For example, register them in the packaged `conftest.py`, via `pytest_configure` calling `config.addinivalue_line("markers", ...)`, so that `filterwarnings = ["error"]` does not turn an unregistered mark into a failure.
cucumber-rs and cucumber-js expose the same tags as run-time filters (`--tags`).
A guard test then resolves the shipped `.feature` files (in Python, for example, through `importlib.resources`) and asserts the trace is intact: every scenario carries its tags and every in-scope requirement is witnessed by at least one scenario.
The unbound-step half of that guard is the runner's own scaffolding path (`pytest --generate-missing` for pytest-bdd) or its strict undefined-step exit code.
cucumber-rs has no such exit code by default: a step without a definition is skipped and the run succeeds, unless the runner is built with `fail_on_skipped()`.

## Cross-references

These pointers all run upward, out of the runner layer.

- `bdd-gherkin-formulation` authors the `.feature` files this skill binds and is the canonical home of the observable-outcome discipline and its ledger corpus.
- `atdd-outer-loop` owns the when-BDD gate (Gate 1) and the ATDD orchestration this runner sits inside.
- `test-driven-development` and `subagent-driven-development` are the inner red-green-refactor loop each step body drives and the fresh-agent dispatch that runs it.
- `preferences-validation-assurance` calibrates severity and test adequacy: whether a scenario's oracle is severe enough to fail under a plausible wrong implementation.
- `preferences-domain-modeling` supplies the ubiquitous language and the algebraic-data-type literals the step bodies assert against.
- `refinement-driven-development` and `executable-specification-testing` are where an internal invariant or a universal law belongs when the when-BDD gate routes it away from Gherkin.
- `preferences-collaborative-modeling` runs the Discovery and Example Mapping that produce the examples before any formulation.
