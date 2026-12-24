---
name: preferences-architectural-patterns
description: Which layer of a program does what, including telemetry, how dependencies are passed, how many effects a signature combines, and how errors and types cross between languages. Load when structuring an application, placing I/O or telemetry in it, or reviewing its design.
---

# Architectural patterns

## Onion/hexagonal architecture

Dependencies point inward: infrastructure knows the application, the application knows the domain, and the domain knows neither.

| Layer | Holds | Telemetry |
|---|---|---|
| Domain | Types, rules and state machines as pure functions | None, and no import of a tracing, logging or metrics library |
| Application | Workflows, which receive their infrastructure as parameters | One span for each workflow, with the domain's return value and the kind of error recorded on it; log entries carry `trace_id` and `span_id` |
| Infrastructure | Database, network, files, serialization; it implements what the inner layers ask for | Spans from automatic instrumentation, as children of the workflow's span; export configuration |
| Presentation | Requests and responses, health endpoints | The root span of the request, from middleware |

A domain error is a normal outcome and is recorded as an attribute; an infrastructure error marks the span as failed (`preferences-railway-oriented-programming`).
What to record is in `preferences-observability-engineering`.

Spend this effort where it pays: core domains get the full separation, supporting ones less of it, and a generic one is bought or taken from a library behind a thin adapter (`preferences-discovery-process`, step 4).

## Workflow pipeline architecture

A workflow is a function from a command to events or a typed error; `preferences-domain-modeling`, Pattern 4, has the type.

- **Dependencies are parameters**, not globals and not the work of an injection framework.
- **Dependencies come first, then configuration, and the input last**, so that binding the first ones gives a function of the input alone.
- **A dependency is as narrow as its use**: a function type such as `GetProductPrice = Callable[[ProductCode], Price]` rather than a catalog interface with ten methods.
  A test then passes a plain function.
- Where many workflows share the same dependencies, pass one immutable record of them.
- A command carries who gave it, when, and a request id, by which a repetition is recognized.
- **Do not save the state and then publish the events as a second step**: a crash between the two loses them.
  `preferences-distributed-systems` has the outbox.

## Effect composition and signatures

- A signature shows whether a function can fail and whether it is asynchronous.
- Combine two effects, three at most, under one name such as `AsyncResult`.
  Configuration and state are passed as parameters and returned, not added as further layers.
- **What a program needs from outside is a capability interface**, an effect signature whose meaning an interpreter or handler supplies.
  A stack of monad transformers is one possible interpreter, never the interface; use a shallow one, behind a type alias, only where the language has no effect library.
- Indexed monads are for a protocol whose order the compiler must enforce, and only where that is worth their cost.

`preferences-theoretical-foundations`, `references/effects-handlers.md`, gives the reasons.

## Between languages

- An effect stays visible at the boundary: a Rust `Result` arrives as a `Result` in Python, not as an exception that nobody declared.
- **A failure of the boundary itself**, in the foreign call or in serialization, is an infrastructure error.
  Do not turn it into a case of the domain's error type.
- Values that cross are validated on arrival.
- Tables have one Arrow schema as their authority, and domain types with alternatives are written by hand in each language; `preferences-data-modeling` has both.
  A generated type with alternatives only carries a value across, and is translated to and from the domain type there.
- `spec-anchored-architecture` keeps a Lean specification as the map across all languages of a codebase.
