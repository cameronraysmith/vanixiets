---
name: preferences-rust-development
description: Rust development conventions covering domain types, dependencies, errors and panics, concurrency, tests, logging, unsafe code and tooling, with pages on event-sourced command handling (fmodel-rust, version checks, sagas, outbox) and on what belongs in Rust in a new application. Load when working with .rs files or Rust projects, or when choosing the language of a new application or service.
---

# Rust development

**Default for new work:** Rust holds the core of an application, in one binary where relevant, with Python, Julia, Lean and Nix each in the part they do best; an existing project's language wins.
Every codebase keeps, wherever feasible, a type-checked Lean specification of its types and architecture; the Rust types mirror it, and proofs are optional.

| Read | When |
|---|---|
| [14-application-stack.md](14-application-stack.md) | Starting an application or service, or deciding what belongs in Rust; also cargo and Nix in the working loop. Its libraries are in `preferred-stack` |
| [12-distributed-systems.md](12-distributed-systems.md) | Handling commands against stored events, using fmodel-rust, or writing a saga or an outbox |
| `preferences-python-development` | Writing a Python extension module, or passing data to Python |

Where these pages are silent, follow the [Microsoft Pragmatic Rust Guidelines](https://microsoft.github.io/rust-guidelines/agents/all.txt) and the [Rust API Guidelines](https://rust-lang.github.io/api-guidelines/).
The patterns behind the rules on types and errors are in `preferences-domain-modeling` and `preferences-railway-oriented-programming`.

## Domain types

- **Lifecycle states:** an enum when the state is known only at run time, for example because it is loaded from storage; a type parameter for the state (typestate) when every transition is fixed in the code.
- **Newtypes:** `nutype` for a range or a string rule, a constructor by hand for a rule across several fields.
- **Reject NaN explicitly in every validated float.**
  `NaN` passes checks written as `value < 0.0` or `value > 1.0`, and `nutype` accepts it for `greater_or_equal` and `less_or_equal`; its `finite` validator rejects it and also allows `Eq` and `Ord`.
- **Domain types derive no Serde traits.**
  A plain struct in a `dto/` module carries the format, with `From<Domain>` for the way out and `TryFrom<Dto>` through the validating constructor for the way in.
  A newtype outside the domain layer, such as a page size in a request, may derive `Deserialize` through `nutype`, which validates while it parses.
- **Names:** no `Service`, `Manager` or `Factory`.
  A command is an imperative without a suffix (`ProcessObservations`, not `ProcessObservationsCommand`), an event is in the past tense (`ObservationsProcessed`).
- **Type-level code:** const generics and typestate first.
  Use `typenum` only for arithmetic between type parameters on stable Rust, and `frunk`'s `transmogrify` only for many conversions between structs of the same shape, not for two or three.
  A run-time check with a clear message is better than a tower of trait bounds.

## Dependencies and interfaces

Take the first of these that is enough:

1. A concrete type.
2. An enum with a native and a mock variant, where the second implementation exists only for tests.
3. A generic parameter over a narrow trait, where callers bring their own implementation or algorithm.
4. `dyn Trait`, where the implementation is chosen at run time from an open set, or generics would nest too deeply.

- Essential operations are inherent methods; a trait forwards to them, so that nobody has to import it to find them.
- Files, network, clock and randomness can all be mocked.
  The constructor for tests returns the mock's controller, `new_mocked() -> (Self, MockCtrl)`, instead of taking one, so that two instances never share a controller.
- Mocks, fake data, access to sensitive values and switched-off safety checks sit behind one Cargo feature, `test-util`.
  Enable it only from `[dev-dependencies]` with Cargo's resolver 2 or later, or in a test command, never in `default` or in a normal dependency: Cargo unifies features, so one such dependency switches it on in the release build.
- Smart pointers and locks stay out of public signatures.

## Errors and panics

- A library exposes one error struct for each kind of situation, with a private kind, `is_…()` methods and the cause as `source()`, so that a new kind does not break callers.
- **A field of type `Backtrace` in a `thiserror` type compiles only on nightly,** which new projects use (`preferred-stack`, `application.md`).
  A project that stays on stable implements `Display` and `Error` by hand for errors that carry one.
  The backtrace is for the operators' log and never part of the message.
- An application uses `anyhow`, or `miette` when its users benefit from seeing the place in their source, as in a linter or a compiler.
- Domain errors and infrastructure errors are separate types.
  Cancellation, a panicked task and a closed channel are infrastructure errors.
- Collect all errors where the checks are independent and cheap, such as the fields of a form; stop at the first where a step depends on an earlier one or is expensive.
- Panic only for a bug: a broken invariant or a violated precondition.
  Input, parsing and I/O return `Result`.
  `unwrap()` on a poisoned lock is right, because another thread died while it held the data.

## Concurrency

- Prefer, in this order: state owned by one task, ownership passed through a channel, immutable data behind `Arc`, and only then a lock.
  Before adding `Arc<Mutex<_>>`, ask whether a task that owns the state and answers messages is missing.
- Such a task has a bounded inbox.
  Its handle returns an error when the task is gone or does not answer, never a default value.
- Stop tasks in two steps: cancel the token and wait for them to finish, for a limited time; call `abort_all` only on those that remain.
  Aborting at once skips their cleanup.
- Work that keeps the CPU busy yields or moves off the async runtime; Microsoft's starting point is 10 to 100 µs of work between yields.

## Tests and documentation

- Before committing, run the tests the change can reach, `cargo test -p <crate>` for the crate and for those that depend on it; run the whole workspace when you cannot tell.
- `cargo nextest run` skips documentation tests, so run `cargo test --doc` beside it.
- Keep protocol logic free of I/O and of async code, and drive it in tests with events in a chosen order.
- `executable-specification-testing` covers property-based tests.
- The first sentence of a doc comment has at most about 15 words.
  Sections follow in this order, where they apply: Examples, Errors, Panics, Safety, Abort.
  Parameters are explained in prose, not in a table.
- Every public module has a `//!` comment.
- Re-exports of our own items carry `#[doc(inline)]`, those of `std` or other crates do not.

## Logging

Name events `component.operation.outcome` and pass values as fields, not as formatted text:

```rust
event!(
    name: "calibration.process.completed",
    Level::INFO,
    observation.count = measurements.len(),
    quality.threshold = threshold,
    "calibrated {{observation.count}} observations at threshold {{quality.threshold}}"
);
```

The doubled braces are deliberate: the message keeps `{observation.count}` as a template, and the value travels in the field.

- **`#[instrument]` records every argument of the function.**
  Write `#[instrument(skip_all, fields(…))]` and name what may be recorded.
- Never log credentials, tokens, session ids, connection strings, keys, card or identity numbers, or the contents of users' files.
  Redact personal data such as email addresses, and paths that reveal a user.
  A plain hash of an email address does not hide it, because addresses can be guessed and hashed; use a keyed hash where entries must be matched.
  The text of a database query may contain such values, so log it only with placeholders.
- Domain functions log nothing; `preferences-architectural-patterns` says which layer does.

## Unsafe code

- There are three reasons for `unsafe`: a new low-level abstraction that no established crate offers, a measured gain in a hot path after the safe alternatives, and calls to foreign code that no maintained binding covers.
  Convenience is none, and neither is getting around `Send`, a lifetime or an enum conversion.
- Mark a function `unsafe` when misuse can cause undefined behaviour, not because it is dangerous in another way.
- Keep the unsafe part in the smallest possible module with a safe interface, and write at each block which conditions make it sound and why they hold there.
- It must stay sound when a caller's closure panics and when a caller's `Clone`, `Deref` or `Drop` misbehaves; test it with such implementations.
- Its tests, those included, pass under Miri (`cargo miri test`, on nightly).
  Miri cannot run most foreign calls, so test the logic around them separately and document which call patterns are allowed.
- **Safe code that can cause undefined behaviour is never acceptable**, however unlikely the call.
  Redesign or remove it now; marking it `unsafe` is a stopgap while that happens.

## Tooling

- `cargo clippy --all-targets --all-features` is clean before a commit, with `clippy::pedantic` on; in critical code also `clippy::unwrap_used` and `clippy::expect_used`.
- `cargo audit` checks the dependencies regularly.
- Prefer a crate written in Rust over a binding to a C or C++ library wherever a mature one exists.
  Look for `-sys` crates in `cargo tree`, and record each native library in the binary as a decision, with the reason that no Rust crate served.
  This is a preference and not a ban.
