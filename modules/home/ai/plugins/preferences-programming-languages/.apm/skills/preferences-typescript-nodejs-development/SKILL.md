---
name: preferences-typescript-nodejs-development
description: TypeScript and Node.js development conventions including strict typing, Effect-TS patterns, and build configuration. Load when working with .ts files or Node.js projects.
---

# TypeScript / Node.js Development

For interfaces in React, see `preferences-react-tanstack-ui-development`.

## Conventions

- TypeScript with `strict: true`, ES modules, and `unknown` rather than `any`.
- `tsc --noEmit` and Biome, which formats and lints in place of ESLint with Prettier, pass before a commit.

## Effect

Effect (`effect`) carries effects, failures and dependencies in the types.
Code that uses it does not mix in `try`/`catch`, bare `async`/`await`, `null` for absence, or global variables for dependencies.

- A workflow returns `Effect<Success, Error, Requirements>`; a pure step that can fail returns `Either` (`Result` in Effect 4), and an absent value is an `Option`.
- A dependency is a capability: a service tag that the program names, and a `Layer` that supplies it.
  `preferences-theoretical-foundations` says why this and not a stack of monad transformers.
- Data from outside is decoded with the `Schema` module of the `effect` package, not with `@effect/schema` or a second validation library.

Effect 3 and Effect 4 use different names, so look at the installed major version before writing:

| Effect 3 | Effect 4 |
|---|---|
| `Either`, `isLeft` | `Result`, `isFailure` |
| `Context.Tag`, `Context.GenericTag` | `Context.Service` |
| `Schema.decodeUnknownEither` | `Schema.decodeUnknownResult` |
| `Schema.filter` | `Schema.check` |
| `Effect.catchAll` | `Effect.catch`, which in Effect 3 is another function |
| `Brand.refined` | `Brand.make` |

In both, calling a brand's constructor throws on a bad value.
Use its `.either(value)` (Effect 3) or `.result(value)` (Effect 4) to get the failure as a value.

## Functional domain modeling in TypeScript

`preferences-domain-modeling` has the patterns; this is how they look here.

- **Validated values are branded types**, or schemas where they arrive from outside.
- **Each state of a lifecycle is its own `readonly` interface** with a literal tag, joined in a union; a transition is a function from one state to an `Effect` or `Either` of the next.
- **Errors are classes with a `_tag`**, joined in a union, with domain errors apart from infrastructure errors, so that `Effect.catchTag` can handle one of them.
- **A refused or failed command is an `Effect` error and emits no event.**

## Telemetry

Domain code imports no telemetry; `preferences-architectural-patterns` says which layer does what, and `preferences-observability-engineering` what to record.

- Register the OpenTelemetry Node SDK before any application import, or its instrumentation does not apply.
- In Effect code, use Effect's own spans and bridge them with `@effect/opentelemetry` (0.x for Effect 3, 4.x for Effect 4); do not manage OpenTelemetry spans by hand.
  Wrap effects that do I/O, at the service layer, and not pure computation.
- Log with `pino`, as JSON with the `trace_id` and `span_id` of the active span, which `@opentelemetry/instrumentation-pino` adds; no `console.log` in production code.
- Name events `component.operation.outcome`, such as `calibration.process.failed`, so that `calibration.*` and `*.failed` both filter.
