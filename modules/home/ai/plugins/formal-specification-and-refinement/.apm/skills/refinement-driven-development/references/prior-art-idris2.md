# Porting an Idris2 specification to Lean 4

Read this when a project already has a dependently-typed Idris2 specification beside a Rust implementation, and the specification is to move to Lean 4.
Such a project practices the first half of this skill's loop by hand: the specification leads, and people and tests keep the code in line with it.
This reference says what usually corresponds cleanly between the two, what does not, and how each Idris2 construct is written in Lean.
It is drawn from a single port, so treat what it calls usual or likely as something to check in yours.

## Contents

- [What the specification carries and the code cannot](#what-the-specification-carries-and-the-code-cannot)
- [Correspondence patterns: clean versus awkward](#correspondence-patterns-clean-versus-awkward)
- [An Idris2 to Lean 4 pattern-mapping table](#an-idris2-to-lean-4-pattern-mapping-table)
- [Order of work](#order-of-work)

## What the specification carries and the code cannot

Idris2 can state properties such as deterministic replay, the monoid laws and incremental projection as compile-time proof terms.
Rust cannot type them, so the implementation has to assert each of them again as a test.
List the proof terms of the old specification before porting: that list is the checklist for the tests, and for any proof over a lifted model.

Read each proof term before trusting it.
A specification can hold postulates (`believe_me ()`), typed holes and obligations that exist only in comments, and all of them look like laws from outside.
Mark each law as proved, postulated or only sketched, and carry that status into the Lean version: a law that is not proved there stands as a statement, `def ReplayLaw : Prop := …`, or as a signature in a structure, never as a theorem closed with `sorry`.

Dependent types are often fewer than expected.
Most illegal states are excluded by plain sum types used as state machines, with the invalid transitions refused in `decide`, and these port without effort.

## Correspondence patterns: clean versus awkward

Records of functions port cleanly.
A Decider, written as a record of `decide`, `evolve` and an initial state, has the same shape in Idris2, Lean and Rust; the boxing, lifetimes and `Send + Sync` bounds on the Rust side are incidental.
Combining two such components, with a sum of their commands and events and a product of their states, ports cleanly too.

Some things have no Rust type to correspond to:

- **Ordering proofs**, such as evidence that event identifiers increase, survive in Rust only as a convention and a runtime check.
- **Erased proof terms** correspond to tests, not to types.

Three divergences between specification and code are worth looking for, because a port copies them silently:

- **A sum-type state flattened into a struct.** A state with an exact payload per case becomes one Rust struct with optional fields and a status enum. The struct admits states that the sum type excludes, and the sign of it is a fallback branch commented as never reached. Prefer a Rust enum with a payload per variant; if the struct stays, define the map between the two and test it.
- **Bounds that only the code knows.** Length or range limits enforced by a Rust constructor may be missing from the specification. Promote them into Lean subtypes, so that the code's validation has something to be checked against.
- **An identifier modelled differently on each side**, for example a composite key in the specification and a surrogate key in the code. Decide which is right before porting.

## An Idris2 to Lean 4 pattern-mapping table

| Idris2 construct | Lean 4 target | Notes |
|---|---|---|
| `record Decider (c s e err) where constructor MkDecider; decide; evolve; initialState` | `structure Decider (c s e err : Type) where decide; evolve; initialState` | Anonymous `⟨_, _, _⟩` or named `{ decide := … }` covers `MkDecider`; the `d.decide` projection matches 1:1 |
| `data Sum a b = First a \| Second b` | the built-in `a ⊕ b`, or an `inductive` of its own | A ladder of hand-written sums for 3, 5 or more cases can often become nested `⊕` or one `inductive` |
| `Functor`/`Bifunctor` instances | `instance : Functor (Sum a) where map := …` | Law classes (`LawfulFunctor`) are separate from the operation class |
| zero-quantity lemma `0 foldlAssociative : …` | `theorem foldlAssociative …` in `Prop` | Lean has no quantity annotation, but `Prop` is proof-irrelevant and erased; `Refl` becomes `rfl`, `cong (x ::)` becomes `congrArg (x :: ·)`, structural induction becomes `induction` |
| `believe_me ()` | a real proof, or the law as a statement, `def … : Prop := …`, until there is one | Never `sorry`; for a law about folding over an appended list, `List.foldl_append` is in core |
| equality witness `(0 prf : x < y = True)` | the proposition `x < y` itself | Drop the Bool-to-`True` coercion and use the `Prop`-valued `<` directly |
| a hand-written inductive for a sorted list | `List.Pairwise (· < ·)` from core | Reuse the library predicate |
| `{x, y : Integer}`, `{auto 0 prf : NonEmpty xs}` | `{x y : Int}` implicit; `[inst : …]` or `(prf : … := by …)` | Lean has no `auto` keyword; an instance-implicit or a default tactic argument serves |
| free lowercase type variables | explicit binders or `variable` declarations | Set `autoImplicit` to `false`, so that a misspelled name is an error |
| typed holes such as `?now` | parameters of the function | Values the boundary supplies, such as a time or a new identifier, arrive with the command |
| `%default total` | the default for `def` | Do not write `partial` in the specification |
| `interface EventRepository … : IO (…)` | a `structure` or `class` with one field per operation | Default methods become fields with `:= …` |
| `Either String` errors | `Except` with a closed error type | A bare `String` loses the cases that a check has to match on |
| a length bound known only to the code | `{ s : String // 1 ≤ s.length ∧ s.length ≤ 200 }` | `String.length` counts characters, as Rust's `chars().count()` does; where the code uses `len()`, which counts bytes, write `s.utf8ByteSize`. See `references/lean-spec-patterns.md` for smart constructors that return subtypes |
| `import public` re-export | `public import` in a file that begins with `module`; a plain `import` in any other file | Under the module system a plain `import` is private to the file; without the `module` header it re-exports. A Lean module path equals its file path, so the directory layout ports directly |

## Order of work

1. Port the abstractions first, then the domain state machines, then the laws, and build after each; `references/lean-spec-patterns.md` has the executable and decidable fragment to stay in.
2. Settle the divergences found on the way, deciding each time whether the specification or the code is wrong.
3. Compare the Rust code with the Lean specification on generated cases, with one property test for each law in the list.
4. Lift and prove only the promises that earn it; `references/check-translation-validation.md` has the tiers and how to choose. Closures and trait objects in the existing crates are likely obstacles to a lift; `references/refine-and-lower.md` has the subset of Rust that lifts.

A written cross-reference between specification and code, which marks each command, event and read model as aligned, intentionally different, missing or extra, is a useful start for step 2.
It goes stale as either side changes, so replace it with the tests of step 3 once they exist.
