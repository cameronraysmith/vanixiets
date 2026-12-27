# The internal language of compositional software architecture

## The ideal this skill converges on

Good architecture factors every concern through an adjunction.
The companion file on abstraction-as-adjunction (see abstraction-as-adjunction.md) carries that routing heuristic and its defining laws; this file names the ideal the whole apparatus converges toward.

That ideal is a single typed calculus.
It is not a monad-transformer stack: a transformer stack is merely one leaky interpreter of a capability interface (see effects-handlers.md for why the capability interface, not any carrier, is the stable primitive).
The convergent ideal is instead the conjectural internal language of compositional software architecture.
That language is a calculus in which the capabilities a program demands, the resources it consumes, the modalities it crosses, and the dependencies its types track all live in one judgement.
In such a calculus, a well-typed term would be correct-by-construction along every one of those axes at once.

The word *conjectural* is essential to that claim and is not softened anywhere below.
This calculus does not exist as a single built or proven object.
What exists is a set of research fragments, each of which captures one axis precisely, and a well-motivated conjecture that they can be amalgamated.
We approach the ideal asymptotically; we do not claim to have reached it.

## Naming the conjectural calculus

State the full descriptive name once and then unpack it.

The ideal is *a quantitative (graded) multimodal adjoint dependent type theory of higher-order algebraic effects and coeffects, the conjectural internal language of compositional software architecture*.

Each adjective is a recognizable fragment of the contemporary type-theory literature, and each maps to exactly one citable axis.

The *graded / quantitative* adjective is resource grading carried in the type, so that a grade is a static index rather than a runtime fact.
For usage the grading is over a semiring (Atkey 2018, on the syntax and semantics of quantitative type theory; Moon, Eades, and Orchard 2021, on graded modal types).
For effects it is over an ordered monoid (Katsumata 2014, on parametric effect monads).
The *multimodal* adjective is a host mode theory that lets several modalities coexist in one calculus, parameterized by a 2-category of modes (Gratzer, Kavvos, Nuyts, and Birkedal 2021, multimodal dependent type theory, MTT).
The *adjoint* adjective is the value/computation split as an `F ⊣ U` adjunction between a category of values and a category of computations (Levy 2004, call-by-push-value, together with the broader tradition of adjoint logic).
The *higher-order algebraic effects* adjective is scoped and higher-order operations with their handlers.
Such an operation may take a computation as an argument rather than only first-order parameters (Wu, Schrijvers, and Hinze 2014, on scoped effect handlers; Bach Poulsen and van der Rest 2023, on hefty algebras for higher-order effects).
The *dependent* adjective is dependency itself, modeled as a fibration of typed contexts so that types may mention terms.

Each fragment is real and citably mapped to its one axis.
No fragment paper, however, supports the *union*.
Atkey grounds the grading axis; he does not ground the unified calculus.
Gratzer and coauthors supply the multimodal host framework; presenting effects-and-coeffects as one adjunction inside MTT is part of the synthesis, not a theorem MTT proves.
The discipline is therefore strict: cite a fragment paper only for its own axis, and never cite any single fragment paper as evidence that the amalgamated calculus exists or is consistent.

## Initiality, not a limit point

The property the calculus would have is *initiality*.
That is, its syntax would be the initial object among the models of its doctrine, so that a model is the same thing as a structure-preserving map out of the syntax, unique up to isomorphism (Lawvere's functorial semantics, 1963).

It is not a limit of the fragments.
A limit of the fragment theories would be what they have in common, which is less than each of them; the calculus would contain each of them, so it is an amalgamation from above, a colimit.

This is a property the calculus would have once somebody writes down its syntax, not one that has been shown.

## Initial and final encodings

The same duality is in daily use.
A data type such as a list or an expression tree is an initial algebra: there is exactly one fold out of it for each way of interpreting its constructors.
A program held as such a tree can be inspected before it runs; a program written against an abstract interface is the final counterpart, which can only be run.
`effects-handlers.md` says when to choose which.

## Where static grading stops

Where the control flow is fixed, the grade stands in the type.
In the worked example, one step has type `Prog draws ⟨2,0⟩ Command`: two random draws, whichever handler runs it.

Where the number of operations depends on the answers, no single grade is right.
`worked-example/Limit.lean`, section 6, proves this for a program that tosses a coin once and once more only after heads.
Nor does the type `Σ g, Prog draws g α` describe such a program, because it fixes one `g` before the first answer; the grade exists for each run, and differs between runs.

What can be done:

- **Grade the step, and count the run.** The type of one step says its cost, and the handler adds it up.
- **Cap the run.** With a limit of `n` steps, `n` times the cost of a step is an upper bound that can be stated and checked.
- **Say which of the two it is**, and do not write a static bound that nothing enforces.

A type that follows a run whose length depends on its data, together with usage, modalities and higher-order effects in one judgement, is the hardest instance of the unbuilt calculus.

## What we can do today

A type-checked Lean specification beside the implementation carries as many of these axes as the present parts allow: data types that depend on values, total functions over all events, and grades where control flow is bounded.
`spec-anchored-architecture` says how to keep it, and `refinement-driven-development` how to compare the implementation with it.
