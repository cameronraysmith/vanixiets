---
name: preferences-railway-oriented-programming
description: Railway-oriented programming with Result types, covering when to accumulate errors and when to stop at the first, how each class of error is returned and retried, combining Result with other effects, and recording failures. Load when designing error handling or composing operations that can fail.
---

# Railway-oriented programming

Operations that can fail return a `Result` and are composed on two tracks: after the first failure the remaining steps are skipped and the error reaches the end.

## Stop at the first error or collect them all

Take the weakest of these that does the job:

| The next step | Use | On failure |
|---|---|---|
| Changes a success value and cannot fail | `map` | Passes the error on |
| Needs no other step's result, and has no side effect | Applicative: `apply`, `mapN` | Runs every check and collects all errors |
| Needs the previous result, is expensive, or writes, charges or sends | `bind`, `and_then`, `?` | Stops at the first error |

- Check all fields of a form or a configuration applicatively, so that the user sees every problem at once.
- Collected errors have a type that cannot be empty, such as a non-empty list, so that a failure always has a reason.
- Rust's `?` and `Result::and` keep only the first error; collecting needs a combinator of its own or a validation crate.
- Finish every check before the first step with a side effect.
- Skipping the later steps does not undo the earlier ones.
  When the card is declined after the stock was reserved, the reservation stands until something releases it; `preferences-event-sourcing` and `preferences-distributed-systems` have compensation and sagas.

## Three classes of errors

`preferences-domain-modeling`, Pattern 7, has the question that tells them apart.

| Class | How it is returned | What the caller does |
|---|---|---|
| Domain error: invalid input, broken business rule, not found, did not converge | `Result`, with one case for each reason | Handles it as part of the workflow |
| Infrastructure error: timeout, lost connection, full disk | `Result`, with a type apart from the domain errors | Retries, takes another way, or gives up |
| Defect: broken invariant, index out of bounds, out of memory | Panic or exception | Nothing; it is caught and logged at the outermost level only |

- **Retry only what is safe to repeat.**
  After a timeout the operation may have been carried out, so a write or a charge is repeated only if it is idempotent or carries an idempotency key.
- Turn a library's exception into a `Result` where the library is called, and catch only the exceptions it is known to raise.
  A blanket `except Exception` there turns defects into infrastructure errors and hides them.
- "Not found" is a domain error even though the database reports it.
- A workflow's error type is a union of its steps' errors; `map_error`, or `From` in Rust, widens each step's error to it.
- Prevent a defect with a type rather than an assertion where that is possible.
  A Python `NewType` over `list` checks nothing at run time, so it does not make a list non-empty.

The libraries are named in `preferences-python-development`, `preferences-typescript-nodejs-development` and `preferences-rust-development` ("Errors and panics").

## Result with other effects

- Asynchronous and fallible is the common pair: a future of a `Result`, written with the language's own `async` and not with a transformer.
- Further needs, such as configuration, a clock or storage, are capabilities that the function names and a handler supplies.
- A stack of monad transformers is one interpreter of such an interface, never the interface itself.
  Where a codebase has one, keep it to two or three effects behind a type alias.
  `preferences-theoretical-foundations`, `references/effects-handlers.md`, says why.
- Functions that sqlc generates throw or return errors in the language's usual way; wrap them where they are called.

## The failure track of a data pipeline

Rows that fail validation go to a table of their own with the reason, instead of being filtered out.
Every input row must appear in exactly one of the two tables, so check that the counts add up.
A condition such as `event_type NOT IN (...)` is neither true nor false for NULL, so a row with a NULL falls out of both tables unless the split is written with `IS TRUE` and `IS NOT TRUE` over the same condition.

## Recording failures

The domain and the steps of the pipeline record nothing themselves.
The application layer has one span for the workflow and records the outcome when the pipeline returns; `preferences-architectural-patterns` has the layers.

- When a step fails, record one event within that span, not a span of its own, with the step's name, the class of the error and the context from the error value.
  In OpenTelemetry, emit it as a log-based event through the Logs API: the project is [deprecating the span event API](https://opentelemetry.io/blog/2026/deprecating-span-events/) (`AddEvent`, `RecordException`) for new code.
- Count failures in one metric with the step and the class as labels, and never a value from the error, such as a user or an input.
- Domain errors are expected and informational; infrastructure errors are the operational signal.
- For collected errors, record their number and classes, not each one.
- Leave secrets and personal data out of the error value, because it is recorded and may reach the user.

`preferences-observability-engineering` has the model behind this, and why an error may stand both in a trace and in an error tracker.
