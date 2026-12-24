---
name: preferences-hypermedia-development
description: Hypermedia-driven UI development patterns including architecture, SSE streaming, Datastar framework, CSS architecture, web components, templating, and event architecture. Load when building server-driven UIs or hypermedia applications.
---

# Hypermedia development

This guide covers server-first hypermedia architecture for building web applications where the backend is the source of truth for both application state and UI rendering.

**Primary paradigm:** Server-driven UI - the server generates HTML fragments and pushes them to the browser via Server-Sent Events (SSE), eliminating client-side state management complexity.

**Core philosophy (Tao of Datastar):**
- Most state should live in the backend as the single source of truth
- In Morph We Trust: send large DOM chunks, let morphing handle minimal updates
- Use loading indicators rather than optimistic updates that deceive users
- CQRS pattern: single long-lived SSE for reads, short-lived requests for writes

**Contrast with SPA architectures:**
- Hypermedia: `Server → HTML → Browser native DOM`
- SPA: `Server → JSON → Client framework → Virtual DOM → Render`

This paradigm complements functional domain modeling by maintaining clear effect boundaries: pure domain logic (sync), application orchestration (async/SSE), and infrastructure (I/O).
Side effects should be explicit in type signatures and isolated at boundaries to preserve compositionality.
In Rust, adopt a convention that makes the effect boundary visible: write functions that perform I/O as `async`, and keep synchronous functions pure.
The compiler does not enforce it, since a synchronous function can still block on I/O, so check it in review.
The Decider pattern (for example with fmodel-rust) gives the convention its shape: `decide` and `evolve` are pure synchronous functions; all I/O occurs at the HTTP and messaging boundary.

## Contents

| File | Description |
|------|-------------|
| [01-architecture.md](01-architecture.md) | Server-first philosophy, effect boundaries, HATEOAS principles, anti-patterns (client-side reactivity duplication, WASM SPAs, optimistic updates) |
| [02-sse-patterns.md](02-sse-patterns.md) | SSE protocol fundamentals, event types (PatchElements, PatchSignals), connection lifecycle, reconnection resilience, lag handling, resource cleanup |
| [03-datastar.md](03-datastar.md) | Datastar framework patterns: signal system, data attributes, backend actions, SDK event types, ReadSignals pattern, real-time updates |
| [04-css-architecture.md](04-css-architecture.md) | CUBE CSS methodology, composition primitives (Every Layout), design tokens with Open Props, cascade layers, `light-dark()` theming, container queries, PostCSS configuration, Light DOM requirement |
| [05-web-components.md](05-web-components.md) | Plain custom elements around charts, canvas and other libraries, with a complete tested sample and three traps (moving, morphing, writing a signal back); when to use Rocket; a note on Lit for projects that have it |
| [06-templating.md](06-templating.md) | Type-safe server-side templating, lazy vs eager evaluation, ID strategy for morphing, security (escaping, sanitization), testing patterns |
| [07-event-architecture.md](07-event-architecture.md) | Event sourcing with SSE, CQRS pattern for hypermedia, event log as authority, real-time projections |
| [08-analytics-data-serving.md](08-analytics-data-serving.md) | Analytics in axum handlers with DataFusion over Lance, or DuckDB via async-duckdb; query result serialization for SSE, predicate pushdown from UI interactions, remote data access, cache strategy |

## When to use hypermedia architecture

**Choose hypermedia when:**
- Server is authoritative for application state and business logic
- UI updates can tolerate server round-trip latency (CRUD apps, dashboards, content sites)
- You want minimal client-side JavaScript and bundle sizes
- Real-time updates are server-pushed (notifications, live data)

**For standalone documents (no server):**
When the document is self-contained and does not need server state (experiments, presentations, visualizations), see `preferences-hypermedia-documents` for the standalone authoring patterns that share the same design system and progressive enhancement approach.

**Reconsider when:**
- Application requires offline-first functionality
- Ultra-low-latency interactions are critical (collaborative drawing, real-time gaming)
- UI is highly stateful with complex client-side transitions (video editor, CAD tool)

## Technology ecosystem

**Hypermedia frameworks:** Datastar, htmx, Turbo (Hotwire)

**Backend SDKs (Datastar):** Go, Rust, PHP, Python, .NET, Ruby, Java, Kotlin, TypeScript, Clojure

**CSS architecture:** Open Props (design tokens), optionally a component library whose CSS you copy and own (Open Props UI is one example)

**Web component approaches:** Plain custom elements around a canvas or a library that draws for itself; Rocket (beta, from Datastar 1.0.5) for a component with reactive markup of its own; see [05-web-components.md](05-web-components.md)

**Templating (by language):**
- Rust: hypertext (lazy), maud (eager), askama (file-based)
- Go: templ (type-safe)
- Python: htpy (type-safe), Jinja2 (ecosystem standard)
- TypeScript: JSX/TSX with TypeScript

**What a full integration looks like:**

In Rust, a server that follows these patterns end to end has a Decider core of pure synchronous functions (fmodel-rust is one library for it) and an embedded event store as the authority.
A type-checked Lean specification beside the code holds the map of its types and states (see `spec-anchored-architecture`).
An in-process publish/subscribe signal tells each SSE connection that new events are committed, hypertext templates render lazily, and datastar-rust sends the fragments as SSE events.
The CSS uses design tokens and the CUBE cascade layers.
Caches come last, each one added only after measuring the server without it.
What this combination teaches is that the domain core needs no knowledge of HTTP, HTML or storage, so each of those can be replaced alone.

Stario (`Bobowski/stario`) is an illustrative Python 3.14+ framework for Datastar integration.
It demonstrates the Go-style handler pattern `(Context, Writer) -> None`, declarative HTML element functions, `data`/`at` Datastar attribute helpers, and the Relay in-process pub/sub system for broadcasting events across SSE connections.

## Related documents

- `preferences-web-platform-foundations` - shared vocabulary: 15 web platform properties, capability ladder, paradigm routing
- `preferences-hypermedia-documents` - standalone document authoring (presentations, experiments, visualizations) without a server backend
- preferences-theoretical-foundations - algebraic foundations: signals as comonads, web components as coalgebras, event sourcing as free monoids (see its decide-evolve-lens reference)
- `preferences-architectural-patterns` - onion/hexagonal architecture, effect boundaries
- `preferences-domain-modeling` - functional domain modeling, smart constructors
- `preferences-railway-oriented-programming` - Result-based error handling
- `preferences-distributed-systems` - who has authority over data, the outbox, idempotency keys
- `preferences-data-modeling` - table formats and query engines
- `preferences-rust-development` - Rust conventions and the default application stack
- `preferences-typescript-nodejs-development` - TypeScript patterns for Node.js backends
