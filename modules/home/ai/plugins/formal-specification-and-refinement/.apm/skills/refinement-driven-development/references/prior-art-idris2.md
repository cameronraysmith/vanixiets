# Porting an Idris2 specification to Lean 4

Read this when a project has an Idris2 specification beside its code and the specification is to move to Lean 4.
It is drawn from a single port, so check in yours what is called usual here.

## Before porting

- **List the old proof terms.** Properties such as deterministic replay or the monoid laws are types there; Rust cannot state them, so the list becomes the checklist for tests, and for any proof over a lifted model.
- **Read each proof term before trusting it.** `believe_me ()`, typed holes and obligations that stand only in comments all look like laws from outside.
  Mark each law as proved, postulated or only sketched, and carry that status over: a law not proved in Lean stands as a statement, `def ReplayLaw : Prop := …`, or as a signature in a structure, never as a theorem closed with `sorry`.

## Differences a port copies silently

- **A sum type flattened into a struct** with optional fields and a status enum, which admits states the sum type excludes; a fallback branch commented as never reached is the sign.
  Prefer a Rust enum with a payload for each variant; if the struct stays, define the map between the two and test it.
- **Bounds that only the code knows,** such as a length limit in a Rust constructor.
  Move them into the Lean specification.
- **An identifier modelled differently on each side,** such as a composite key in the specification and a surrogate key in the code.
  Decide which is right before porting.

Records of functions, such as a Decider, and the combination of two of them port without change.
Ordering proofs and erased proof terms have no Rust type; they become run-time checks and tests.

## Constructs

| Idris2 | Lean 4 |
|---|---|
| `record … where constructor Mk…` | `structure`, built with `⟨_, _⟩` or `{ field := … }` |
| `data Sum a b = First a \| Second b` | `a ⊕ b`, or one `inductive` in place of a ladder of sums |
| Zero-quantity lemma `0 name : …` | `theorem` in `Prop`, which is erased anyway; `Refl` is `rfl`, `cong` is `congrArg` |
| `believe_me ()` | A real proof, or the law as a statement until there is one; `List.foldl_append` is in core |
| Equality witness `(0 prf : x < y = True)` | The proposition `x < y` |
| Hand-written inductive for a sorted list | `List.Pairwise (· < ·)` |
| `{auto 0 prf : …}` | An instance argument, or `(prf : … := by …)` |
| Free lowercase type variables | Explicit binders, with `autoImplicit` set to `false` |
| Typed hole such as `?now` | A parameter; times and new identifiers arrive with the command |
| `%default total` | The default for `def`; do not write `partial` |
| `interface … : IO (…)` | A `structure` or `class` with one field for each operation |
| `Either String` | `Except` with a closed type of reasons, because a comparison has to tell them apart |
| A length bound | `{ s : String // s.length ≤ 200 }` counts characters, as Rust's `chars().count()` does; for `len()`, which counts bytes, use `s.utf8ByteSize` |
| `import public` | `public import` in a file that begins with `module`; elsewhere a plain `import` already re-exports |

## Order of work

1. Port the abstractions, then the state machines, then the laws, and build after each.
2. Settle each difference found on the way, deciding which side is wrong.
3. Run the Rust code and the Lean specification on the same cases (`run-both-sides.md`), with one property test for each law on the list.
4. Lift and prove only what earns it (`check-translation-validation.md`); trait objects in the existing code will stand in the way.
