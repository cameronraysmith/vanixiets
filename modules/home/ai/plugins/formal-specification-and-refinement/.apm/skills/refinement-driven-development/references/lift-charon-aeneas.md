# Lift Rust into Lean with Charon and Aeneas

Read this when a promise about Rust code has earned a proof (`check-translation-validation.md`, "Choosing a tier") and the code is to be lifted.
Commands and behaviour were checked with the Aeneas release `nightly-2026.12.22-6aaefc2`, whose Charon is 0.1.343 and whose Lean backend needs `leanprover/lean4:v4.36.0`.
Both tools change often, so check these three against the release you use, and prefer its own `documentation/` directory where it disagrees with this page.

## Versions belong together

- Take Charon and Aeneas from one Aeneas release or flake revision, never separately.
  Aeneas accepts only the exact Charon version it was built for and otherwise stops with `Incompatible version of charon`.
- The Lean project requires the Aeneas library at the same revision as the `aeneas` program, and its `lean-toolchain` holds exactly the string of that revision's `backends/lean/lean-toolchain`.
- In a flake, add only `aeneas` as an input; its package carries the matching `charon`.
  Do not redirect its nixpkgs with `follows`, which changes the store paths and loses its binary cache.
- `charon version`, `charon toolchain-version` and `aeneas -version` print what you have; `charon --version` is an error.
- `elan` has to provide `lean` and `lake`, because it installs the toolchain the project's `lean-toolchain` names.
  The lift itself needs no Lean, so a failing lift is never the Lean setup.

**Smoke test.** In a checkout of the Aeneas revision, lift `tests/src/switch_test.rs` as a single file and compare the result with `tests/lean/SwitchTest.lean`.
Run Charon from the root of the checkout with the relative path, because the path is written into the output's `Source:` comments.

## Rust that lifts

This limits only the code to be lifted; everything else follows `preferences-rust-development`.
Keep that code a small core of plain functions over owned data, `&T` and `&mut T`, and call it from the code that does I/O.

| Construct | What happened when it was lifted |
|---|---|
| Structs, enums, `match`, recursion through `Box`, generics with trait bounds, `Vec`, slices, arrays, integers with checked and `wrapping_` arithmetic, a loop with an early `return`, simple closures | Lifts |
| `return` inside a nested loop, `break` or `continue` to an outer loop | Error; use a flag in the loop conditions |
| Calls through `dyn Trait`, reading through a raw pointer | Error; the body becomes `sorry`. Use an enum or a generic |
| `#[tracing::instrument]` on the function | Error, "Dynamic trait types are not supported"; write the log where the function is called. A log macro inside it has not been tried alone |
| `async` | Error, and Charon already drops items with only a warning |
| `RefCell`, `Rc`, `Arc`, `Mutex`, atomics, `HashMap`, foreign functions, string comparison, `?` on an `Option` | **No error:** each becomes an `axiom` without any meaning |
| Iterator chains and searches (`map`, `filter`, `collect`, `find`) | An `axiom` or an error; write a loop |
| Reading a `static mut` | **No error, and wrong:** the model has the initial value for ever. Never lift code that depends on one |

`unsafe` does not stop the lift, and it can leave a call without a definition: `get_unchecked` lifts without a warning to a function whose body is hidden, and all that is known about it is an axiom of the Aeneas library.
Whether the rest of an unsafe block keeps Rust's rules is not checked, so keep unsafe code out of the lifted core.
Aeneas documents a generic type instantiated with a mutable reference, such as `id(&mut x)`, as unsupported; simple cases lift without an error, but do not rely on it.

The way a parameter is passed decides the shape of the model: `T` and `&T` become plain values, and `&mut T` becomes a value that is also returned.
A function that returns a `&mut` gives back a pair, the value and a function that puts a new value in its place.

## Lift

```sh
set -eu
charon cargo --preset=aeneas --error-on-warnings --dest-file my_crate.llbc
aeneas -backend lean -loops-to-rec -split-files \
  -dest proofs -subdir /MyCrate/Code my_crate.llbc
```

- `--preset=aeneas` is required.
  `--error-on-warnings` matters because Charon otherwise ends with status 0 after it has left out an item; the file then says `"has_errors": true`.
- A single file is lifted with `charon rustc --preset=aeneas --error-on-warnings --dest-file f.llbc -- f.rs --crate-name=f --crate-type=rlib --edition=2021`.
  Without `--crate-type=rlib` it is taken for a program and fails because it has no `main`.
- `--start-from <crate>::<module>::<Type>::<function>` lifts one function and what it uses.
  So derived Serde code, which stops the lift of a whole crate, can stay in it.
  For a method, name the module of the type, not that of the `impl`.
- `-loops-to-rec` turns loops into recursive functions, which upstream recommends for proofs until its default form has better support.
- `-checks` makes Aeneas about a hundred times slower.
- **A status other than 0 still writes files**, in which bodies are missing or are `sorry`.
  Discard them; do not prove anything about them.
- **Status 0 does not mean that everything was translated:** an external item without a model is a warning.
  With `-split-files` these items are collected in `TypesExternal_Template.lean` and `FunsExternal_Template.lean`.
  Copy each to the name without `_Template` and replace every `axiom` there with a definition, or remove the need for it in the Rust; Aeneas does not overwrite the copies.
- Generated files are never edited and are generated anew before every proof run, because a proof about an older version of the code says nothing about today's.
  Keep them out of version control, or have a check regenerate them and compare.
- **The hand-written Lean stays in version control:** the specification, the theorems, the functions that read model values as specification values, and the `*External.lean` files, which are assumptions a reviewer must see.
  Those last ones lie among the generated files, so an ignore rule has to spare them; in `proofs/.gitignore`:

  ```gitignore
  .lake/
  MyCrate/Code/*
  !MyCrate/Code/*External.lean
  ```

## The Lean project

The project lives in `proofs/`, beside the generated `proofs/MyCrate/Code/`.
`proofs/MyCrate.lean`, the root of the library, imports `MyCrate.Code.Funs` and each file of proofs, because Lake builds only what the root reaches.
`proofs/lakefile.toml`:

```toml
name = "proofs"
defaultTargets = ["MyCrate"]

[[require]]
name = "aeneas"
git = "https://github.com/AeneasVerif/aeneas"
subDir = "backends/lean"
rev = "<the commit of the aeneas program you run>"

[[lean_lib]]
name = "MyCrate"
```

1. Write `lean-toolchain`, then run `lake update`.
   It also fetches mathlib's prebuilt files, about 7 GB unpacked.
   In a fresh checkout with a manifest, run `lake exe cache get` before the first build; without it mathlib is compiled from source, which takes hours.
2. Build with `lake build <target>`.
   The first build compiles the Aeneas library as well, which takes minutes.

## The model

Generated functions return `Result`, which is `ok v`, `fail e` or `div` for a computation that does not end.
Panics, failed assertions, overflow, division by zero and an index out of bounds are all `fail`.
`Result` is no longer an inductive type, so do not match on its constructors in definitions; state theorems with the notation below, and use the library's lemmas.
There is no fuel in the model by default.

`f x ⦃ r => P r ⦄` says that `f x` succeeds and that its result satisfies `P`.

## Proof tactics

- `unfold f`, then `split` for each `if` and `match`, and `step` for each call.
  `step*` repeats it, and `step*?` prints the script.
  Mark finished theorems `@[step]`, so that proofs about callers use them.
- `scalar_tac` for arithmetic over machine integers.
  `omega` does not know their bounds and fails; use it only in the specification, over `Nat` and `Int`.
- `progress`, `@[progress]` and `@[pspec]` are old names of `step` and `@[step]`.
- When a proof looks finished and Lean complains about termination, `step` has used the theorem being proved; `split` first.
- The release's `documentation/tactics-reference.md`, `proof-strategies.md` and `tips-and-tricks.md` have the rest.
