---
name: bdd-gherkin-formulation
description: >
  Use when writing, refining or reviewing Gherkin scenarios and feature files, and whenever you decide what a Then asserts and against which expected value.
  Holds the rules for grouping scenarios under a Rule, for wording that survives a change of implementation, and for a Then that can fail: an observable outcome compared with a literal written by hand, never with a value the production path computed.
  Not for finding the examples (preferences-collaborative-modeling), binding steps to a runner (bdd-step-definitions), or deciding whether a change wants BDD at all (atdd-outer-loop).
---

# BDD Gherkin formulation

A feature file is a document that a domain expert reads: the scenario says what the system does, and the binding says how that is checked.

```gherkin
Rule: A withdrawal that exceeds the balance is rejected as an overdraft

  Example: Withdrawing 150 against a balance of 100 overdraws
    Given an open account with balance 100
    When 150 is withdrawn
    Then the command is rejected as an overdraft
    And no events are emitted
```

## What a Then may assert

A Then compares an observable outcome with an expectation that the production code did not compute.
Two questions decide it:

- **Independent oracle:** would this Then still fail if the production path were subtly wrong?
  The expected value is a literal the author wrote down, such as `Ok([Deposited(50)])`, `Error(Overdraft())` or the balance `60`, not the result of calling the function under test or of repeating its formula.
- **Public surface:** does this Then read only what the system exposes?
  A balance read through the store's public projection passes; an index into the store's internal dictionary or a private timestamp field does not.

[`references/observable-outcome-discipline.md`](references/observable-outcome-discipline.md) shows assertions that pass, those that are green and prove nothing, and where each of the latter belongs.
Open it when you are unsure whether a Then can fail.

## Rules and examples

- State the business rule in `Rule:`, not the mechanism: "Rejecting the withdraw command in the decider" is a mechanism.
- Name the specific instance in the `Example:`; a name that restates its Rule adds nothing.
- Each scenario proves one rule. Split one that proves two, merge examples that show the same thing, and split a broad rule into several.
- An assertion about a persisted event, a log line or another side effect is a further `Then` on the scenario that triggers it, not a `Rule:` of its own.
- A feature with many scenarios and no `Rule:` hides its acceptance criteria: extract the rules first.
- When an example shows a rule that has no `Rule:` yet, add one and put the example under it.

## Steps

- Ask of each step: would this wording have to change if the implementation changed? If yes, a mechanism has leaked into it.
- A `Given` holds one precondition. "An open account with balance 100 and a clock fixed at a known instant" is two steps joined by `And`; where several actions belong together, compose them in a helper of the binding.
- Say the same precondition in the same words everywhere, and name a step after the domain concept, never after the feature file it stands in.
- Carry one story with concrete values through the whole feature, and bring in a new entity only when a rule needs it.
- About five lines are enough for a scenario. Move a `Given` into `Background` only when it is incidental to every scenario there, and drop setup that the rule does not need.
- Compare exact multi-line output with a doc string that holds the precise text, not with "should include".

When you review a feature, ask of each scenario which rule it proves.
If that has no clear answer, reformulate the scenario or take it back to discovery.

## Neighbours

- `atdd-outer-loop`: its Gate 1 decides between a scenario, a property test and a plain test, before any scenario is written.
- `preferences-collaborative-modeling`: finds the examples.
- `bdd-step-definitions`: binds the steps.
- `preferences-domain-modeling`: the domain's vocabulary and the literal values a Then compares with.
- `executable-specification-testing`: takes universal laws.
- `refinement-driven-development`: when the expected outcome comes from an executable Lean specification instead of a literal.

The grouping under rules and the review questions are adapted from yaks by Matt Wynne (MIT licence), which credits Seb Rose ("Keep Your Scenarios BRIEF") and Liz Keogh ("Acceptance Criteria vs. Scenarios"); the question about the implementation and the rules on steps paraphrase the Cucumber documentation.
