---
name: preferences-theoretical-foundations
description: >-
  Category-theory and type-theory foundations of software architecture: functors, optics, adjunctions, effect systems and capability interfaces, deciders and projections, assume-guarantee contracts and institutions. Use to understand, choose or justify an abstraction or an effect system, or to compose verified and unverified components. The Lean map of a codebase is spec-anchored-architecture.
---

# Theoretical foundations

This skill turns a few pieces of category theory and type theory into decisions about code, and says how far each of them reaches.
The rules below are enough for most work; read a page only in the case named beside it.

## The thesis

The direction of travel for every project; "the operating principles above" are those of `preferences-essential-complexity`:

> Always remember to fallback to using practical features and architectural patterns that emphasize algebraic data types, type-safety, and functional programming as is feasible within a given programming language or framework's ecosystem (possibly with the addition of relevant libraries, e.g. basedpyright, beartype, dbrattli/Expression in python) without losing sight of the fact that the ideal toward which such integration converges is not any single monad-transformer stack but a conjectural internal language of compositional software architecture — a graded, multimodal, adjoint, dependent type theory of higher-order algebraic effects and coeffects — which we approach asymptotically, factoring each concern through an adjunction and discharging effects through capability interfaces implemented by handlers (a transformer stack being only one leaky interpreter of such an interface).
> Succinctly, side effects should be explicit in type signatures and isolated at boundaries to preserve compositionality.
> That ideal is approached asymptotically and partially realized today, even when the runtime is untyped, by keeping a type-checkable Lean specification beside the implementation and closing the spec-to-code gap through refinement and translation validation.
>
> That ideal governs direction of travel; the operating principles above govern what ships today — nothing lands that does not pay rent in enforced invariants or delivered value.

Good architecture factors every concern through an adjunction `F ⊣ U`.
That is a routing heuristic and not a theorem: it earns its keep only when you name the law that the concern must satisfy and check it.
The ideal is one typed calculus that does not exist yet; its parts do.
It is not a stack of monad transformers, which is one leaky interpreter of a capability interface.

## The rules

**Rule 1: model every stateful component as a Decider, in the specification first.**
`decide : Command → State → Except Refusal (List Event)`, `evolve : State → Event → State`, and an initial state.
Check: the state is rebuilt by folding `evolve` over the events in their order and by nothing else.
Test `decide` and `evolve` without mocks: a command and a state give the events or the refusal; events and the initial state give the final state.
`preferences-domain-modeling`, Pattern 5, has the rules for the parts.

**Rule 2: name what a program needs as a capability interface, and let handlers supply it.**
Check: the test handler and the production handler can be exchanged without touching the program, and both satisfy the laws the interface states.
Use a stack of transformers only where nothing better is available; keep it shallow and hidden, and write down the order of its layers, because the order decides whether state survives an error.

**Rule 3: the committed event log is the source of truth, and a read model whose parts are merged satisfies a law.**

```
project []         == mempty
project (xs ++ ys) == project xs <> project ys
```

This is the law of parts (L8 in `refinement-driven-development`, `references/the-laws.md`).
It is a property of the definition of `project` itself, which many functions lack and no way of splitting supplies, so test it before the work is split.

Check: compare the real incremental or sharded path with a full recomputation.
A read model that is always folded from start to end in order needs no `<>` and no such law.

**Rule 4: merge only over an exact monoid, or declare the result approximate, with its bound.**
Floating-point addition is not associative, so sums of floats differ between shardings of the same events.
Count in integers, fixed-point decimals that are not rounded while adding, or rationals; or add in one fixed order and grouping; or write down that the result is approximate.
Averages, percentiles and distinct counts do not merge either: keep the sum and the count, a histogram, or the set, and derive the figure at the end.
Merging in an order that is not fixed needs a commutative operation as well, and merging the same part twice an idempotent one.

**Rule 5: what a computation does and what it demands are two grades.**
The effect grade belongs to the result and the coeffect grade to each input, and they compose by different rules.
Check: there are two annotations, not one that serves for both.

**Rule 6: put the grade in the type where the control flow is bounded, and only there.**
Where the amount of work depends on the data, the grade is known only of a run: count it there, or cap the work and state the cap.
Check: for each stated bound, name what enforces it. For each grade left to the run, name the loop or branch that depends on the data.

**Rule 7: keep, wherever feasible, one type-checked Lean specification as the map of every codebase.**
It need not prove anything; `spec-anchored-architecture` states this rule in full.
Illegal states are excluded there (Rule 1), the law of a read model can be proved there (Rule 3), and grades are pinned there where they can be (Rule 6).

## What not to claim

- That a Decider is an adjoint pair, a lens, an optic or a Para morphism, or that `decide` alone is an algebra or a coalgebra; the whole has the shape of a Moore machine.
- That effects and coeffects are adjoint or two faces of one modality; a distributive law coordinates them.
- That every useful abstraction is a Galois connection.
- That finally-tagless and mtl are proved to be the same; they are the same pattern.
- That the unified calculus exists, or that a paper on one of its parts supports the whole.
- That components verified with different tools make a system verified end to end.
  In fact, the composition holds only under the assumptions between the tools, which nobody has discharged, and the evidence for the whole can be weaker than the evidence for any single part (`preferences-validation-assurance`, "Evidence for two parts together").

Before citing a paper for one of these subjects, look into [references/reading-map.md](references/reading-map.md), which says what each one does and does not support.

## Pages

| Read | When |
|---|---|
| [references/effects-handlers.md](references/effects-handlers.md) | Choosing how effects are supplied: a parameter, a capability with handlers, an effect library or a transformer stack |
| [references/decide-evolve-lens.md](references/decide-evolve-lens.md) | Making the decide and evolve of an existing component explicit, combining two Deciders, or treating state as a monoid |
| [references/observability-as-theorem.md](references/observability-as-theorem.md) | Verifying a read model, a rollup, a cache or a compacted log against the events |
| [references/assume-guarantee-contracts.md](references/assume-guarantee-contracts.md) | Stating what a system of verified and unverified components guarantees as a whole, or replacing one component |
| [references/institution-theory.md](references/institution-theory.md) | Carrying an obligation from one verification tool or logic to another |
| [references/abstraction-as-adjunction.md](references/abstraction-as-adjunction.md) | Asking whether a summary or an analysis is the best possible one, and which law would show it |
| [references/graded-effects-coeffects.md](references/graded-effects-coeffects.md) | Tracking resources, permissions or usage in types |
| [references/internal-language.md](references/internal-language.md) | The conjectural calculus itself, and where static grading stops |
| [references/worked-example/correspondence.md](references/worked-example/correspondence.md) | A small Lean program with grades in its types and a proved read model, beside the Python program it specifies |

## Neighbours

- `spec-anchored-architecture`: how to write and keep the Lean map.
- `refinement-driven-development`: making code and map agree.
- `executable-specification-testing`: property tests for the laws named here.
- `preferences-event-sourcing`: storing events, snapshots, projections and the laws of replay.
- `preferences-compositional-continuous-verification`: contracts realized as checks over a whole system.
- `preferences-validation-assurance`: how much evidence a claim needs.
- Style, tooling and the idioms of one language: the skill for that language.
