# Abstraction as adjunction

An abstraction replaces something by a simpler thing: a program by the ranges of its variables, a set of logs by the views they produce.
Between two ordered sets, the abstraction `α` and its reading back `γ` form a Galois connection when

```
α(x) ⊑ y   ⟺   x ⊑ γ(y)
```

and that is an adjunction, `α ⊣ γ`, between the orders taken as categories.
Then `α(x)` is the best answer available: the most precise abstract value that still covers `x`.

## Using it

**Name `α`, `γ` and both orders, and test the equivalence.**
On small finite examples it can be checked for all pairs.
What follows from it serves as a quicker test:

- `α` and `γ` are monotone, `α` preserves joins, and `γ` preserves meets.
- `x ⊑ γ(α(x))`: abstracting loses precision and never leaves out something real.
- `α ∘ γ ∘ α = α` and `γ ∘ α ∘ γ = γ`: abstracting again loses nothing more.

**When it fails, there may be no best abstraction**, and that is allowed.
Many useful analyses have only `γ`: they are sound, `x ⊑ γ(y)`, without a most precise `y`.
Then demand soundness, and give up looking for the canonical answer.
So "abstraction requires a Galois connection" is false; "a best abstraction is the left adjoint of one" is right.

## Logs and views

Take sets of logs and sets of views, both ordered by inclusion.
`α` maps a set of logs to the views they produce, and `γ` maps a set of views to all logs that produce one of them.
This is a Galois connection for every projection.
It says what a view still tells about the past: exactly the set `γ({view})`, and in general no single log.
Between single logs ordered by prefix and single views it fails in general, because two different continuations can give the same view and then no longest log exists.

The equation that a read model has to satisfy is another one; see `observability-as-theorem.md`.

## Free constructions

Between categories instead of orders, the corresponding pattern is free and forgetful, `F ⊣ U`: `F` builds the most general structure from a few generators, and `U` forgets the structure.
The list of events is the free monoid on the events, which is why a function on single events extends in exactly one way to a homomorphism on logs.
A small language without equations is likewise free on its operations, and an interpreter is fixed by saying what each operation does.
With equations, variable binding or effects, more is needed than a plain `F ⊣ U`.

"Factor every concern through an adjunction" is therefore a question to ask, and not a law: what are the generators, what is forgotten, and which law would fail if the split were wrong?
