# A check on names and dependencies

This recipe compares the map in [worked-map.md](worked-map.md) with the public items of a small Rust workspace and with its crates and their dependencies.
[names-and-dependencies-files.md](names-and-dependencies-files.md) holds every file it needs except the map.
For another language, keep the method and replace the program that lists the code's public items.

## Method

1. **Let each side describe itself.** Lean prints the map from its compiled form, and the compiler's documentation tool prints the public items of the code. Do not search source text with patterns: they miss what they were not written for.
2. **State the pairs in one place.** Every declaration of the map is in one of three lists: realized by an item of the code, planned, or never an item of the code, with the reason.
3. **Compare in both directions.** A realized part of the map without its item fails, and so does a public item of the code without a place in the map.
4. **Print what is planned on every run.** A planned part does not fail, because the map comes before the code, but it must not be forgotten. It fails once its item exists and it is still listed as planned.
5. **Fail on what the check cannot see.** An unknown kind of declaration, a file nobody reads, an item from elsewhere or a new version of the input format is a failure, never a silent gap.
6. **Give every exception a reason, and fail on a stale one.** An exception whose item is gone, or has entered the map, must be deleted.
7. **Treat a dependency in the map as a permission.** A crate that uses another without permission fails; a permission nobody uses does not.
8. **When it fails, decide which side is wrong.** The check knows only that they differ.

If a structure of the map is never an item of the code itself, such as `Architecture`, each of its fields needs an entry of its own.
Otherwise an operation the map promises could be missing from the code unseen.

## Run it

1. Make an empty directory, and write each block of the page with the files into the file named above it.
2. Write `spec/Map.lean`: the Lean blocks of [worked-map.md](worked-map.md), one after the other.
3. Run `bash check.sh`.

It was run with Lean 4.36.0, Rust `nightly-2026-06-01` and Python 3.14; Python 3.11 is the oldest that has the TOML reader it uses.
With `elan` and `rustup`, the files `lean-toolchain` and `rust-toolchain.toml` select the first two.
It prints this and ends with status 0; the first line is the planned part:

```text
not yet: Map.Architecture.handle will be shop_storage::handle
agree: 8 items, 2 crates, 1 dependencies
```

`cargo doc` runs the build scripts and macros of the workspace, so run the check only on code you would also build.

**Pin the nightly.**
The JSON output of rustdoc exists only in nightly compilers, and its format changes; each file carries the number of its format.
`nightly-2026-06-01` writes format 57, the only one `compare_map.py` accepts, and later nightlies may write a higher number, on which it stops.
To move to another nightly, change the date in `rust-toolchain.toml`, read what changed in the format between the two numbers (the crate `rustdoc-types` records it), adapt `public_items` if needed, raise `RUSTDOC_FORMAT`, and plant the faults below again.

## See it fail

Each of these was run, and each ended with status 1.

**In the code:** add the variant `Late` to `Refusal` in `crates/shop-domain/src/lib.rs`.

```text
not yet: Map.Architecture.handle will be shop_storage::handle
differs: Map.Refusal has ['alreadyClosed', 'endsBeforeStart', 'conflict'], shop_domain::Refusal has ['AlreadyClosed', 'EndsBeforeStart', 'Conflict', 'Late']
problems: 1
```

**In the map:** add the constructor `tooLate` to `Refusal` in `spec/Map.lean`.

```text
not yet: Map.Architecture.handle will be shop_storage::handle
differs: Map.Refusal has ['alreadyClosed', 'endsBeforeStart', 'conflict', 'tooLate'], shop_domain::Refusal has ['AlreadyClosed', 'EndsBeforeStart', 'Conflict']
problems: 1
```

**In the parts:** add a part `service` to `spec/Map.lean`, with its name and what it may use, and forget it in `allParts`.
The theorem `allParts_complete` then no longer compiles:

```text
spec/Realization.lean:33:55: error: unsolved goals
case service
⊢ False
```

**In the dependencies:** let the map no longer allow `storage` to use `domain`.

```text
not yet: Map.Architecture.handle will be shop_storage::handle
dependency: shop-storage uses shop-domain, which the map does not allow
problems: 1
```

These were run too, and all of them fail:

- in the code:
  - a new private field in `Version`;
  - a new public function, constant, macro or re-export;
  - a function of the map that is gone;
  - code that does not compile;
  - a crate that is no part of the map;
  - the planned `handle` written but still listed as planned;
- in the map: a renamed type; a new definition; a new field in `Architecture`; an axiom; a file in `spec/` that nobody reads;
- in the lists: an exception for an item that does not exist, and a reason that is empty;
- in the tools: another format number.

Plant them again in your own copy before you rely on it.

## Take it into a repository

- Replace the map, the crates, the lists in `Realization.lean` and the exceptions; the two programs and `check.sh` stay as they are while the map is one file. Each package needs a library, or a binary, with the package's own name.
- When the map grows into several files below `Map`, build it with `lake` and let `check.sh` fail on a file that is not imported.
- Run it on every change; `preferences-nix-checks-architecture` says how to build such a check with Nix.
- Keep the next two lists beside the check, and correct them when it changes.

## What it compares

- The names and kinds of the types, traits and functions the map declares, with those of the code.
- The names of variants, fields and trait methods, without regard to case and underscores. For a tuple struct, whose fields have no names, only their number.
- Every public item of the crates, methods outside traits and re-exports from elsewhere included: it must be in the map or an exception.
- The crates of the workspace with the parts of the map, and the dependencies between them, those of build scripts included, with what the map allows.

## What it does not compare

- The types of fields, of a variant's contents, and of a function's parameters and result.
- What any function does. `decide` is written out in the map, so its results must also be compared with the code's, from its first commit on; `refinement-driven-development` shows how in `references/run-both-sides.md`.
- Implementations of traits, instances and theorems in the map, and code that the chosen features or platform leave out.
- Private items, except the fields of a public struct, and binaries beside a library.
- Whether a reason or a planned entry is a good one; read them when they change.
- Dependencies used only by tests, and dependencies on outside crates.

The same printer can serve a table: print the fields of its type in the map, and compare them with the columns of its Arrow schema.
