# Assume-guarantee contracts

A contract `C = (A, G)` says what a component assumes of its environment and what it guarantees when the assumption holds.
It also fixes the types of the vocabulary in which `A` and `G` are written; `refinement-driven-development` defines the three terms contract, realization and regulator.
Contracts compose without asking how each guarantee was established, by a proof, a test or a review, so they say what a system guarantees whose parts are verified in different ways or not at all.
The word has other meanings in neighbouring skills; `executable-specification-testing` lists them.

## Write the guarantee so that it includes its condition

`G` alone means nothing where `A` fails, so the operations below use the saturated form, in which the guarantee reads "if `A`, then `G`": replace `G` by `G ∨ ¬A`.

**Leaving this out makes circular reasoning look like a proof.**
Suppose one component guarantees `y` assuming `x`, and the other `x` assuming `y`.
Combined without saturation they seem to guarantee `x` and `y` under no assumption at all, although both components may do nothing.
Saturated, the pair guarantees only that `x` and `y` hold together or fail together.
To break such a circle, one of the two needs a guarantee that does not wait for the other, for example for the first step in time.

## The operations

All three are for saturated contracts.

**Refinement: may this component replace that one?**
`C′` refines `C` when it assumes no more and guarantees no less: `A ⇒ A′` and `G′ ⇒ G`.
Then every component that satisfies `C′` can stand wherever `C` was asked for.
Check both halves; a new version that guarantees more but also assumes more is not a replacement.
The law of contracts (L2 in `refinement-driven-development`, `references/the-laws.md`) writes the second half as `A ∧ G′ ⇒ G`, so that it also fits contracts that are not saturated; for saturated ones, under `A ⇒ A′`, the two forms are the same statement.
The symbol for refinement points in different directions in different texts, so write the word.

**Parallel composition: what do the two guarantee together?**

```
G = G1 ∧ G2
A = the weakest condition with  A ∧ G2 ⇒ A1  and  A ∧ G1 ⇒ A2
  = (A1 ∧ A2) ∨ ¬(G1 ∧ G2)
```

What each assumes and the other guarantees drops out of `A`; what is left is what the environment still has to supply.
If no environment can satisfy `A`, the two are incompatible.
That finding is the point of the exercise, so look for it before building.

**Conjunction: several demands on one component**, such as safety and timing.
`(A1 ∨ A2, G1 ∧ G2)` is the weakest contract that refines both.
It is not composition: composition is for two components, conjunction for two views of one.

## Using it on a system

1. For each component, write what it assumes and guarantees at its interface, in the same vocabulary on both sides.
   `A` includes what is usually left unsaid: the format and order of input, who else writes to the store, the clock, the version of a library.
2. Compose, and list which assumption is supplied by which guarantee.
3. Write down what is left over.
   Each remaining assumption is checked at run time, tested, or accepted by name as an assumption about the world (`preferences-requirements-engineering`).
4. Beside each guarantee, write what supports it: proof, test, check at run time, or nothing.

The result reads: "if the remaining assumptions hold and each component keeps its guarantee, the system guarantees `G`".
**It never shows that a component keeps its guarantee.**
A verified kernel beside an unverified interface gives a system whose guarantee depends on the interface wherever the kernel's assumptions do, so say this and do not call the system verified.

`preferences-compositional-continuous-verification` realizes the same idea as checks over a whole repository, and `institution-theory.md` has the case that the parts are stated in different logics.

## Source

Benveniste and others, *Contracts for System Design*, 2018, where the operations on pairs of sets are defined for contracts in saturated form.
