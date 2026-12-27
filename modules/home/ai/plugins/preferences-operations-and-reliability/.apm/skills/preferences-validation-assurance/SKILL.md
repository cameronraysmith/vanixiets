---
name: preferences-validation-assurance
description: >
  Validation assurance foundations for evidence-based confidence in software
  systems, including Mayo's severity criterion for engineering, refinement as
  spec-implementation freedom preservation, mutation analysis, observability,
  regression harness design, reflexive severity, and double-loop learning
  triggers. Load when reasoning about test adequacy, confidence levels,
  evidence quality, regression protection, or whether the process itself
  should change, or when deciding whether tests are enough or a model
  checker, a solver or a proof is worth it.
---

# Validation assurance and evidence-based confidence

"The tests pass" is evidence only as far as they would have failed had the code been wrong.
Three things go wrong between a green suite and justified confidence: tests that pass with a wrong implementation, tests tied so closely to one implementation that nobody can change it, and an issue marked done that nothing demonstrates.

## Mayo's severity criterion for engineering

Ask of every test, before writing it and before trusting it: would it have failed if the implementation were wrong in a plausible way?

- A test that would pass with most wrong implementations is not worth writing; it costs maintenance and gives no confidence.
- A successful build says little about correct behavior.
- A few severe tests are worth more than many weak ones, whatever the coverage figure says.

## Refinement and freedom preservation

A test fixes what the specification requires and nothing more; whatever the specification leaves open stays open for the implementor.

Which kind of test fits a claim is decided by the table at Gate 1 of `atdd-outer-loop`.
Where several kinds would be severe enough, take the one that leaves the implementation the most freedom, in this order:

1. a type that makes the wrong state impossible,
2. a law or property,
3. a contract test between components,
4. an integration test,
5. an example with fixed values.

Severity comes first and freedom second.
This is a guide for one claim and not a scale of maturity: that a user can finish a workflow needs an integration test, however many laws are tested.

That the program meets its specification is one obligation.
That the specification, together with how the world behaves, fulfills the requirement is another, and belongs to `preferences-requirements-engineering`.

## How far to verify a promise

A codebase keeps a type-checked Lean specification of its types and architecture by default, wherever feasible, and nothing here decides whether it does (`spec-anchored-architecture`).
Tests are the usual evidence that the code realizes it.

The work has four moments, in this order in time; most code needs only the first and the third:

1. **First of all: draw the map,** the Lean specification, which needs no proof (`spec-anchored-architecture`).
2. **Before the code, only where order, crashes or several processes matter: check the design,** by trying the orders of events in a model (`design-model-checking`).
3. **From the first commit of code: compare code and map,** by names and structure and by running both on the same cases (`refinement-driven-development`).
4. **Much later, often never: prove** a promise about the code itself (`refinement-driven-development`), or about a protocol without bounds (`design-model-checking`, "Tools").

Whether to go further, to a solver, a model checker or a proof, is decided for each promise the code makes, and not for a component or a project as a whole:

1. **Does running code depend on this promise?** If not, stop. A proof about a function that only tests call protects nothing.
2. **Is the promise itself right?** Settle that first, by reading it back and by examples, because matching code to a wrong promise proves the wrong thing. Write down what it assumes about the world, such as "the server boots"; only tests on real machines touch that.
3. **Take the cheapest evidence that would show it broken,** and see it catch a planted fault. If the cases are few, try them all. Judge promises that share state together.
4. **Go further only if both hold:** a failure is costly or cannot be undone, and tests cannot reach what causes it. The cause then picks the next step.

| What tests cannot reach | Go to |
|---|---|
| An attacker, or a mistake nobody foresaw | Make it impossible by construction, or add a second, independent control. One planted fault caught proves little: an attacker picks another |
| An order of events, a crash between steps, two machines | A model of the design in Veil, checked within bounds, and proved there where the promise must hold without bounds (`design-model-checking`), and tests that force the bad order in the code |
| Too many inputs to one pure function | A proof about the code itself, for Rust through Charon and Aeneas (`refinement-driven-development`), which cannot take concurrent or unsafe code |
| Arithmetic limits, or unsafe Rust | A checker that reads the Rust directly, such as Kani, whose searches are usually bounded, or Verus |

Two questions are easily run together.
A model of the design shows whether the design is right, under the assumptions the model makes, and never reads the code.
Comparing the code with the specification, by tests or by a proof about the code, shows whether the code matches it.
A component can stand high on one and low on the other, so say which one a result answers.

Report each promise by its evidence:

- **Proved:** a kernel or a checker covered every case of the code itself, or of a mechanical translation of it, with the translator named as trusted.
- **Tested:** a comparison with the code, seen to fail on a planted fault, with its inputs stated.
- **Checked in the design only:** a model or a specification was proved or searched, within its bounds and assumptions. This never marks the promise as kept by the code; only a test or a proof of the code does, and until then an audit reports a finding for the code (`satisfaction-argument-audit`, gate one).
- **Judged:** everything else.

## Evidence for two parts together

A claim about a whole often rests on two parts whose evidence is not a proof: each part is shown to hold with probability at least `p₁` or `p₂`, and that statement is itself trusted at a confidence `c₁` or `c₂`.
The law of evidence (L11 in `refinement-driven-development`, `references/the-laws.md`) says how much is left for the whole: both parts hold with probability at least `p₁ + p₂ − 1`, with confidence at least `c₁ + c₂ − 1`, whatever data the two pieces of evidence share.
If the pieces of evidence are independent, the confidence is at least `c₁ · c₂`, which is never lower; the bound on the probability stays the same.
Two parts that each hold with probability 0.95 give at least 0.90 for both.
If each of those statements is trusted at confidence 0.99, the one about both is trusted at 0.98 on shared data and at 0.9801 on independent data.
A proof counts as 1 for exactly the statement proved, under its assumptions; what ties that statement to the running code is evidence of its own.
The share of lines that tests cover, or the share of tests that pass, is no such probability.

Both probabilities must be about the same distribution of inputs to the whole; a part tested on other inputs than the whole gives it has no `p` to add here.
The law joins two parts that must both hold, and not two checks of the same part: more evidence for one part never lowers what is known about it.
Record with each piece of evidence which data it used, because only evidence known to be independent may use the product.
Independent here means that the data were drawn separately, not that somebody else wrote the test.
The law does not say how the size of a numerical error grows over several steps; for that see `preferences-data-modeling`, "What no law settles".

The bound on the probability and the product for independent evidence are those of Vin and others, "ScenicProver", 2025; the bound for shared data follows from the same union bound, applied to the confidences.

## Evidence quality dimensions

Judge a piece of evidence on five separate questions, and say which of them is weak:

- **Directness:** does it test the claim itself or something that goes with it? A coverage figure is indirect.
- **Severity:** would it have come out differently if the claim were false? Without this the other four are worth nothing.
- **Coverage:** which part of the requirements does it address, and which not?
- **Freshness:** was it produced on this code, these dependencies and this environment?
- **Independence:** does it come from somebody other than the author of the code? A test written by the agent that wrote the implementation shares its misunderstandings.

## Confidence as a promotion chain

| Level | Evidence required |
|---|---|
| `undemonstrated` | None; where every claim starts |
| `finding-recorded` | Written findings of an investigation; for work whose result is knowledge, not a step on the way to code |
| `prototype` | The code ran in at least one scenario |
| `locally-verified` | Severe unit or property tests pass locally |
| `integration-verified` | Tests across the boundaries of the components pass |
| `validated` | End-to-end or acceptance tests against the specification pass |
| `regression-protected` | The claim was already shown at `locally-verified`, `integration-verified` or `validated`, and CI runs, on every change, tests that would notice if it stopped holding; it protects the claim only at that level |
| `regressed` | A claim that held is shown to fail; reached only by demotion |

- Promotion needs new, severe evidence at the target level; neither time nor a closed issue promotes anything.
- A level may be skipped where evidence supports the higher claim directly, as an end-to-end test does for `validated`.
  `regression-protected` skips nothing: name the level it protects, so unit tests in CI give "`locally-verified`, `regression-protected`" and never stand for an acceptance run.
- A claim about assembled parts is no stronger than the weakest claim it rests on.
- `integration-verified` is worth more the more of the real environment the test includes.
  `preferences-nix-checks-architecture` §"Choosing among integration regulators" chooses between processes, containers and virtual machines.

Demote a claim when:

- a test that passed now fails,
- an interface it relies on or the specification changed,
- the environment or a dependency changed in a way the evidence did not cover,
- the evidence is too old for today's code, or
- the tests turn out to pass with a wrong implementation.

In code that changes, demotion and renewed promotion are normal; a claim that is never demoted is probably not being reassessed.

## Regression harness design

- `automated`: tests in CI on every change. The default.
- `manual`: a written procedure. Only where automation is impossible or costs far too much, because it depends on discipline.
- `runtime`: monitors, health checks and canary deployments, for what depends on the deployed environment.
  It sees real load and data, but only after users may be affected, so it is added to the automated tests and does not replace them.
  `preferences-production-readiness` limits the damage by progressive delivery.

Ask the severity question of a monitor too: would this indicator show the degradation?
A success rate over all requests hides one that affects a single group of users.

**Every check has been seen to fail once, on a fault planted on purpose, and again when the check changes.**
This is required; `preferences-compositional-continuous-verification` asks for it of every check.
A mutation campaign over a whole suite is a different thing and optional: `cargo-mutants` for Rust, `mutmut` for Python, Stryker for TypeScript.
A mutant that survives names a gap; judge whether it lies on a domain rule or on a branch that does not matter.

## Anti-patterns

- **A green suite that proves little:** it checks mocks, syntax or only the normal course. Ask which plausible faults it would miss.
- **Closed taken for shown:** a closed issue says that the planned work was done. If its claim stands at `undemonstrated` or `prototype`, say so.
- **Tests tied to the implementation:** call sequences, exact formatting, internal data structures. Ask whether the test would still pass if the same specification were implemented with another algorithm.

## Reflexive severity and double-loop learning

Severity applies to the way of working as well: a method that yields the same plan whether or not its assumptions hold tells you nothing.
Correcting a plan, a design or a model within the method is single-loop work, also when a model class is replaced.
Double-loop learning changes the method by which plans, tests or models are judged.

These are the signs that the method is at fault and not one piece of work:

1. Large surprises keep coming, across several issues.
2. Acceptance criteria are again and again ambiguous or cannot be shown false.
3. The judged difficulty or uncertainty of work keeps shifting in one direction once it starts.
4. Confidence always stops at the same level, because the infrastructure does not allow the prescribed evidence.
5. Requirements split cleanly into issues, but the finished issues do not make a working system.
6. The tests would not notice failures that are already known.

When you see one, stop and say so instead of pressing on with the plan.
The obligation is to the outcome and not to the plan.

## See also

- `atdd-outer-loop`: which kind of test fits which claim, and tests before the code.
- `executable-specification-testing`: how to write property, contract and symbolic tests.
- `design-model-checking`: how to check a design, and what a pass does not say.
- `preferences-compositional-continuous-verification`: the same questions asked of all checks of a system together.
- `preferences-scientific-inquiry-methodology`: severity for scientific models.
