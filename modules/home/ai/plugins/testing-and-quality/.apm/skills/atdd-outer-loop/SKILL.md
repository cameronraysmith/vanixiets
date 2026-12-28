---
name: atdd-outer-loop
description: Orchestrate the ATDD outer loop that wraps inner TDD. Load when starting acceptance-driven work, choosing ATDD versus plain TDD, routing a proposition to BDD versus a property/law test versus a regression/smoke test versus a formal proof, or enforcing RED-before-GREEN through a real runner. Defers formulation, step binding, discovery, inner TDD, and severity to their owners.
---

# ATDD outer loop

Acceptance tests fix what the system does, seen from outside; unit tests fix how its parts do it.
Neither replaces the other, and a unit of work is complete only when both suites pass together.
This skill holds two decisions, whether the outer loop runs at all (Gate 0) and which kind of evidence fits each claim (Gate 1), and the order of the phases.

Scenarios are `.feature` files that the language's own runner executes (pytest-bdd, cucumber-rs, cucumber-js, cucumber-jvm).
The files and their step definitions are committed source; nothing is generated from an intermediate format.

## Gate 0 — outer loop or plain inner TDD?

Run the outer loop when the change has an outside effect that a stakeholder who does not write the code would recognize: a behavior, a domain rule, a service contract.
For a refactoring, a private helper or a choice of data structure, use the unit-test loop alone (`test-driven-development`): a scenario there can only restate the implementation.
If the steps of a scenario have to name functions, tables or endpoints, the loop is being forced; go back to the unit-test loop.

## Gate 1 — is BDD the right tool for this proposition?

This table is the one place that says which kind of test fits which claim.
Decide it for each proposition, not for the change as a whole.

| Proposition | Modality | Owner |
|---|---|---|
| Domain lifecycle: a sequence a user drives to an observable state | BDD scenario | `bdd-gherkin-formulation` |
| Invariant rejection: the system refuses an illegal command, with an observable reason | BDD scenario | `bdd-gherkin-formulation` |
| Observable effect or coeffect of a concrete operation | BDD scenario | `bdd-gherkin-formulation` |
| Observable runtime computation | BDD scenario | `bdd-gherkin-formulation` |
| Universal or algebraic law (monoid, semiring, homomorphism, functor, monad) | Property or law test | `executable-specification-testing` |
| General, metamorphic or model-based property over all inputs | Property test | `executable-specification-testing` |
| Design-by-contract precondition, postcondition or invariant | Contract check at run time | `executable-specification-testing` |
| Symbolic edge exploration: a space of inputs beyond example rows | Symbolic check (CrossHair, SMT) or property test | `executable-specification-testing` |
| Order of events in a design: interleaving, a crash between two steps, several processes or machines | Checked model of the design before the code, then a test that forces the bad order in the code | `design-model-checking` |
| Proof obligation | First ask whether the promise itself is right and whether it earns a proof (`preferences-validation-assurance`, "How far to verify a promise"), then a formal proof | `refinement-driven-development` |
| Static exhaustiveness: a match or a type is total | Type checker or build | the project's existing gate |
| Dependency compatibility, import smoke | Regression or smoke test | "Repairing a defect" below |

The first four rows are the only ones that become scenarios.
A claim about every input, about every order of events, about a proof or about the environment stays out of Gherkin, and no wording of a `Then` rescues it.

- **The usual mistake** is a universal law asserted on one example.
  A scenario that compares an operation's recorded effect grade with the value a decorator stored there compares the value with itself.
  The law goes to a property test; what may stay a scenario is the observable consequence, such as that a deposit appends exactly one event.
- **An import check written as a scenario** has an empty `Given` and tends to swallow the error it should show.
- **A scenario is readable but weak evidence:** it is one example.
  It stands beside a property test or a proof and never replaces one, and a proof about a model says nothing about code that was not lifted from it.
- **A pass says nothing about the specification itself.**
  A claim can be routed correctly and still be stated too weakly; `satisfaction-argument-audit` compares the specification with its intent.

Property, contract and symbolic tests join the unit-test loop: write them first, see them fail, make them pass.
They add nothing to a change that has no such proposition, and a longer symbolic search runs after GREEN and does not block it.

## The outer loop — eight gated phases

A phase is finished when its gate holds on evidence, not when someone says so.

| Phase | What happens | Gate |
|---|---|---|
| P1 discover | Decide in domain language what must work, before any Gherkin: the normal course, edges and concurrency, errors and security, audit and idempotency and data lifecycle (`preferences-collaborative-modeling`) | Every criterion maps to a scenario or to the modality Gate 1 gives it |
| P2 formulate | Write each criterion that Gate 1 sends to BDD as one scenario for one behavior (`bdd-gherkin-formulation`) | The observable-outcome gate below holds for every `Then` |
| P3 audit | An agent other than the author runs the spec-leakage audit below | Clean, or rewritten and audited again |
| P4 bind | Bind the steps to the system (`bdd-step-definitions`) and run the suite | RED: it fails because the behavior does not exist yet |
| P5 implement | The unit-test loop (`test-driven-development`); a selection of affected scenarios is enough here for speed | None of its own; P5 runs until P6 can pass |
| P6 accept | Run the whole acceptance suite and the unit suite | GREEN: both pass in full, because a selection can hide a scenario broken elsewhere |
| P7 refine | Improve the structure | The suite stays green; a changed outcome is a new behavior and returns to P1 |
| P8 verify | An agent that neither implemented nor refined the work checks it against its criteria, and optionally runs mutation tests | Criteria shown with evidence, and surviving mutants triaged |

A scenario that already passes at P4 is redundant or not connected to the system.
Both are faults to repair before going on.

Tag each scenario with its capability and with the requirement it witnesses (`@<capability>`, `@req-<slug>`), and keep a table from requirement to scenario, so that P1's gate can be checked by a program and a failure names its requirement.
`openspec-bdd-bridge` has the convention for OpenSpec changes.

### Observable-outcome gate

- Would the wording of the `Then` change if the implementation changed and the behavior did not? Then it is tied to structure.
- Is the expected value a literal written by hand? A value computed by the production path proves nothing, also in an `Examples` column.

`bdd-gherkin-formulation` has the examples, in `references/observable-outcome-discipline.md`.

### The spec-leakage audit

A scenario may mention only what the world and the system share (`preferences-requirements-engineering`).
Flag any step that names one of these:

- **Code:** a class, function, variable, module or file.
- **Infrastructure:** a table, column, query, endpoint, HTTP verb or status code, queue or cache key.
- **Framework vocabulary:** controller, service, repository, middleware, reducer, resolver, hook, store, model, migration.
- **Technique:** a data structure, algorithm, wire protocol, internal event or internal error flag.

```gherkin
# leakage
Given the LedgerService has an empty EventStore
When handle() is called with a Deposit command
Then store.streams[account] contains a Deposited row

# the same behavior in the domain's language
Given a new account with no history
When 50 is deposited
Then the balance is 50
```

A word that a stakeholder of that domain would use is not leakage, even if the code uses it too: "balance" in a ledger, "table" in a database tool.
The auditor proposes rewrites and changes nothing, because the scenarios are the person's contract; an unclear case goes to the person with the reasoning.
A step can be free of leakage and still fail the observable-outcome gate, so both must hold.

### Handoffs and independence

- Each phase ends with a written handoff: what was produced, each exit criterion with its evidence, and what was left undone.
  The next phase reads it and does not start while a criterion is unmet; a statement in a chat is lost when the context is compacted.
- Whoever checks is not whoever made: the auditor is not the author, and the verifier is neither the implementer nor the refiner.
  The orchestrator compares the `agent_id`s and does not assume it.
- Start a fresh agent for each phase, because an agent kept through a long feature forgets the constraints of its role.
  `subagent-driven-development` covers the dispatch.

### Two uses of mutation

- **Is the scenario connected?** Change an expected value, such as a cell of an `Examples` column, and see the acceptance suite fail.
  If it stays green, the scenario does not reach the system.
- **Would the unit suite notice a regression?** Mutate the production code one operator at a time, after GREEN, and see the covering tests fail.
  This campaign is optional; re-mutate only the functions whose code or covering tests changed.
  Whether a surviving mutant matters is a judgment for `preferences-validation-assurance`, which also requires the single planted fault that every check must be seen to catch.

## Repairing a defect

1. Route the reproduction through Gate 1: a scenario for observable behavior, a property test for a violated law, a smoke test for a dependency that no longer fits.
2. Write it and see it fail on the unchanged code.
   A reproduction that passes before the repair does not reach the defect.
3. Make the smallest change that turns it green without breaking the other suites.
4. Keep the reproduction permanently, and ask whether it covers the whole class of the defect or only the input that was reported.

---

The outer loop, the two test streams, the leakage audit, the independent fresh agents and the use of mutation follow ideas of Disciplined Agentic Engineering (MIT, (c) 2026 Miklos) and Robert C. Martin's acceptance tests.
The gates follow ideas of the BDD skills in han by the bushido-collective.
