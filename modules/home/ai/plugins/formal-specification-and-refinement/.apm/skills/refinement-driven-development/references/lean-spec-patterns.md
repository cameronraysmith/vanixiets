# Lean 4 specification patterns

Read this when writing or revising a specification that is to be run against the code, or when marking a promise as proved or open.
`spec-anchored-architecture` says what the specification of a codebase contains; this page keeps it runnable and honest.

## Keep it runnable

A specification that cannot be evaluated cannot be compared with the code.

- Set `autoImplicit` to `false` in every file.
  By default Lean takes a misspelled type name in a signature for a new variable, and the file still type-checks.
- Write core Lean, and add mathlib only when a proof needs it.
- Domain types derive `Repr` and `DecidableEq`.
- Functions are total.
  `partial def` runs, but no proof can see into it, so neither `rfl` nor `decide` works on it.
  A function that recurses through `termination_by` runs too, and `decide` gets stuck on it; prove such facts with `simp [f]`, or recurse on the structure.
- No `noncomputable` and nothing from `Classical` where the specification has to run.
  A `Decidable` instance that comes from `Classical.choice` type-checks, and then neither runs nor lets `decide` finish.

## Make illegal states impossible

- An `inductive` with a payload for each case is the normal tool for states, commands, events and refusals.
- A subtype carries its rule with the value, and a constructor returns it only after checking:

  ```lean
  def mkPort (n : Nat) : Option { p : Nat // p ≤ 65535 } :=
    if h : n ≤ 65535 then some ⟨n, h⟩ else none
  ```

  Return `Except` with a closed type of reasons where a caller has to know why.
- Index a type by a value (a vector by its length, an expression by its type) only when the index decides which operations are allowed; otherwise a structure with a separate rule is easier to work with.
- `Nat` and `Int` have no largest value and `Nat` subtraction stops at 0, while the code's integers overflow or wrap.
  State the bound in the specification where it matters.

## The decidability layer

`decide` evaluates a decidable statement inside Lean's kernel and adds no axiom.
`native_decide` compiles and runs it: faster, but it trusts the whole compiler and adds an axiom.
Use it only where `decide` is too slow, and say so.

Gate each theorem that a claim or another result depends on with `#print axioms`, which lists every axiom the theorem rests on, those of its lemmas included.
Expect none, or only Lean's standard three: `propext`, `Classical.choice` and `Quot.sound`.
`sorryAx` means that a proof somewhere below is unfinished, and any other name, such as the one `native_decide` adds, is an assumption to justify or remove.
The command only prints, so state the expected answer and let the build fail when it changes:

```lean
theorem add_swap (a b : Nat) : a + b = b + a := Nat.add_comm a b

/-- info: 'add_swap' does not depend on any axioms -/
#guard_msgs in #print axioms add_swap
```

Write a promise that is not proved yet as a statement, and enter its name in the project's list of open statements, one file kept beside the specification:

```lean
def AddCommutes : Prop := ∀ a b : Nat, a + b = b + a
```

Do not write it as an `axiom`, nor as a theorem closed with `sorry`: later theorems could then rest on it as if it were proved, and a false one would prove anything.
When the proof exists, write `theorem addCommutes : AddCommutes := …` and take the name off the list.
Until then no claim may call it proved; `satisfaction-argument-audit` reads the list, and shows how to find statements that are missing from it.

## Testing properties inside Lean

Plausible (`leanprover-community/plausible`) is a package of its own; mathlib brings it along.
`#test ∀ xs : List Nat, xs.reverse.reverse = xs` tries 100 random values and prints a shrunk counterexample.
The `plausible` tactic does the same for a goal, and where it finds nothing it closes the goal the way `sorry` does: tested, not proved.
A type of your own needs `Repr`, `Shrinkable` and `Arbitrary` instances; `SampleableExt` then follows, and defining it by hand with `mkSelfContained` is deprecated.
