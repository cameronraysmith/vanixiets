---
name: preferences-python-development
description: Python development conventions including type safety with basedpyright, beartype, and Expression library patterns, and Python as the interface to Rust (PyO3) and Julia (juliacall) with Arrow between them. Load when working with .py files or Python projects.
---

# Python Development

## What Python is for in new work

In new work, domain rules live in Rust, and Python has two jobs:

- **A thin layer over a Rust core**, which offers it to people who work in Python and to PyPI.
- **The common interface for modelling**, with JAX and BayesFlow in Python and simulations that Julia does well called from it.
  Python arranges the steps, and each language does its own part.

A project that is Python by design stays Python, and the rest of this page applies to it.
The codebase keeps a type-checked Lean specification of its types and architecture in either case (`spec-anchored-architecture`); where rules live in Python, the Python code is what mirrors it.

Read [02-interface-to-rust-and-julia.md](02-interface-to-rust-and-julia.md) when calling Rust or Julia, releasing a Rust library to PyPI, or deciding where numerical code goes.
Read [03-arrow-zero-copy-boundary.md](03-arrow-zero-copy-boundary.md) when large arrays or tables pass through Python: it lists where data is copied or turned into Python objects without a warning.

## Tools

- `uv run` starts every script, not `python` or `python3`.
- `basedpyright` checks types statically, and `beartype` checks them at run time where untyped data arrives.
- `ruff` lints and formats.
- `pytest` tests live inside the package, in `src/<package>/tests/`.
- Public functions and classes have annotations and Google-style docstrings.

`@beartype` is the outermost decorator, and every decorator under it uses `functools.wraps`; without that, beartype sees only `*args, **kwargs` and silently checks nothing:

```python
@beartype
@traced("order.validate")
async def validate_order(order: Order) -> ValidatedOrder: ...
```

## Functional domain modeling in Python

`preferences-domain-modeling` has the patterns; this is how they look here.

- **Failures are values.**
  A function that can fail returns `Result[T, E]` from Expression (dbrattli/Expression), and one that may have nothing to return gives `Option[T]`; exceptions are for defects.
- **Errors in a `Result` are frozen dataclasses joined in a union**, with domain errors apart from infrastructure errors; `map_error` widens a step's error to the workflow's.
- **Values are immutable**: Pydantic with `frozen=True` where input is validated, `attrs` or dataclasses with `frozen=True` elsewhere.
- **A smart constructor is a classmethod `create(raw) -> Result[Self, E]`.**
  Pydantic validators alone raise, so catch the error there and nowhere further in.
- **Each state of a lifecycle is its own type** with a `Literal` tag, joined in a union and handled with `match`; a transition is a function from one state to a `Result` of the next.
- **Dependencies are parameters**, placed before the input so that `functools.partial` binds them.
- **A refused or failed command returns `Error` and emits no event.**
- **Only small domain objects are models.**
  Bulk observations stay Arrow columns and are validated by column, never as a list of Pydantic objects.

Two traps in Expression:

- The pattern that matches a `Result` depends on the major version, and the wrong one raises `TypeError` at run time.
  `case Ok(value)` and `case Error(err)` work in 4.3, 6.0 and 7.0, where `case Result(tag="ok", ok=value)` fails; in 5.6 it is the other way round.
- There is no `AsyncResult` to import.
  Asynchronous steps use the `effect.async_result` builder.

## Telemetry

Domain code imports no telemetry; `preferences-architectural-patterns` says which layer does what, and `preferences-observability-engineering` what to record.

- Initialize OpenTelemetry before importing application modules, and before beartype's import hooks.
- A pipeline of `Result`s gets one span at its entry, with the outcome recorded on it; the stages inside stay pure and open no spans.
- Log with `structlog`, as JSON in production, with a processor that adds `trace_id` and `span_id` from the active span.
  No `print` and no unstructured `logging` calls in production code.
- Name events `component.operation.outcome`, such as `calibration.process.failed`, so that `calibration.*` and `*.failed` both filter.
