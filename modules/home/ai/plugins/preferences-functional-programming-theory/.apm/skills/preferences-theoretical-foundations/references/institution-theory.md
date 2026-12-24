# Institutions: what is independent of the verification tool

An institution (Goguen and Burstall) describes a logic by four things: vocabularies (signatures), the sentences that can be written over each, the models of each, and when a model satisfies a sentence.
One law connects them: for every translation `f` of a vocabulary `Σ` into `Σ′`, every sentence `φ` over `Σ` and every model `M′` of `Σ′`,

```
M′ satisfies the translated φ   ⟺   M′, read back as a model of Σ, satisfies φ
```

Truth does not change with notation.
A specification is then a vocabulary with a set of sentences, its axioms, and one specification refines another when each of its models, read back, satisfies the other's axioms.

## What this separates

| Stays when the tool changes | Belongs to the tool |
|---|---|
| The vocabulary: types, operations, events | Its syntax for them |
| The obligation: which sentence must hold of which component | How it is discharged: type checking, a solver, a proof, tests |
| Which component is meant by which name | What counts as a model: a function, a trace, a heap |

So write each obligation in words and in the vocabulary of the specification first, and give it a name; the Lean theorem, the Verus postcondition and the Python property test then each say which obligation they discharge.
When a tool is replaced, the list of obligations stays, and it shows what the new tool does not cover yet.
This is why the map of a codebase can be written in Lean whatever language implements it (`spec-anchored-architecture`).

## Carrying a result from one tool to another

A result proved in one logic may be used in another only through a translation that satisfies the law above.
Between real tools this is seldom proved.
Dafny, Verus, Lean and a type checker differ in what they mean by an integer, by termination, by equality and by an unverified function, and two statements that look alike can say different things.

Before relying on such a step:

1. Write the statement in both notations side by side, with the meaning of each type in it.
2. Ask where the two differ: overflow, division by zero, partial functions, floating point, what is assumed without proof.
3. Test the correspondence on generated cases where both sides can run (`refinement-driven-development`).
4. List the translation itself among the things that are trusted (`satisfaction-argument-audit`).

That Lean, Dafny, Verus or a type system can each be presented as an institution is a way of organizing the work; it does not say that anyone has shown a correct translation between two of them.

`executable-specification-testing`, `references/cross-language-verification.md`, says which technique is available in which language.
