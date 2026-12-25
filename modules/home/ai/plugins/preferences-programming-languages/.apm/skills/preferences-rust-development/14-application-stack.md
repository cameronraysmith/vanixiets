# Application stack

Read this when starting an application or service, choosing its libraries, or deciding what belongs in Rust and what in another language.

An existing project's language and libraries win.
These are defaults for new work and for parts being replaced anyway.

## Rust first, not Rust only

Write the core in Rust wherever feasible: domain types and rules, storage, workflows, the server and the command line.
Prefer crates written in Rust over bindings to C and C++ libraries, which add a second toolchain to every build and platform.

Other languages keep what they do best:

| Language | Its part |
|---|---|
| Lean 4 | The specification of the codebase's types and architecture, written first and type-checked throughout; the Rust types mirror it, and it need not prove anything (`preferences-theoretical-foundations`) |
| Nix | Builds, checks and environments |
| Python | The interface people and libraries use for modelling, and a home for what only it has, such as JAX and BayesFlow (`preferences-python-development`) |
| Julia | Numerical simulation, called from Python |

Data crosses between them as Arrow and rests in Lance tables, so a table a simulation wrote is read back by the Rust service without a conversion step.

## One binary where relevant

Put the server, the command line, the workflows and the embedded databases in one binary when they are deployed together.
One binary has one version, one configuration and one thing to restart, and a call inside it needs no protocol.

Keep something in its own process when it has a reason to be there: a different language runtime (Julia called from Python need not be; `preferences-python-development`, `02-interface-to-rust-and-julia.md`), a different scaling or failure boundary, a dependency whose versions conflict with the binary's, or work that runs on rented machines.

## One catalogue of operations, several interpreters

Define each operation once, as a function with typed input, output and errors, and derive every surface from it:

- the command line (clap);
- the HTTP interface (axum), with its OpenAPI description;
- tools for agents over the Model Context Protocol (rmcp);
- tools for a language model inside the same process (rig).

A surface holds only what is particular to it, such as status codes or argument names.
Business rules in a handler are the sign that the catalogue is being bypassed.
The rule is the catalogue, not the library that derives the surfaces: writing the adapters by hand satisfies it.

## Libraries

The states come from the projects' own documentation and registries, not from tests.
Check a candidate again before depending on it.

| Need | Library | State | If it does not hold up |
|---|---|---|---|
| Columnar data in memory | arrow-rs | Established; use the major version that Lance uses, which is often not the newest | |
| Versioned tables | Lance | Established, frequent breaking releases | Parquet files |
| Queries over tables | DataFusion | Established; its version must match the one Lance uses; traps and measurements: `preferences-data-modeling`, `references/datafusion-polars-lance.md` | |
| Decide and evolve | fmodel-rust | 0.9, small and rarely released. Its handler for event-sourced aggregates does not check the version it read when it saves, so add that yourself (`12-distributed-systems.md`) | The pattern is a few functions; write them (`preferences-event-sourcing`) |
| Embedded database | turso | Written in Rust, compatible with SQLite; 0.8, with 0.9 in pre-release | SQLite, which is a C library |
| Durable workflows | duroxide | Candidate only: 0.2, which its README calls a preview. Storage is a trait, with SQLite as an optional feature and PostgreSQL in its own crate; storage on turso is unproven, and no provider for it was found | An outbox table and a worker (`12-distributed-systems.md`) |
| Server and command line | axum, clap | Established | |
| Agent tools | rmcp | Active, frequent major versions | |
| One definition, many surfaces | server-less | 0.7, very young; derives axum, clap and Model Context Protocol surfaces from one `impl` block | Adapters by hand |
| Language model calls | rig | Interface still changing | A plain HTTP client |
| Server-driven pages | datastar | Active (`preferences-hypermedia-development`) | |

Call a language model only for a step that needs one.
Everything a rule or a query can decide stays ordinary code, which is testable and gives the same answer twice.

Durable workflows alone do not replace an asset orchestrator such as Dagster.
They remember where a run stopped, not which tables are out of date, so data pipelines also need a record of which table versions exist and what each was built from.

## The working loop

Two builds serve two purposes, and neither replaces the other:

- **cargo while editing.** It recompiles incrementally in `target/`, so checking, testing and linting an edit takes seconds.
- **Nix before publishing and in CI.** Each crate is its own derivation, so a machine or a CI run can take every crate it did not change from the store or a binary cache. `preferences-nix-development` has the crate2nix conventions, and they decide whether that caching works.

Give both a short, stable name through `just`.
Keep the root `justfile` to a list of modules and the few commands everyone needs, and put each concern in its own module file:

```just
[doc('The Cargo workspace: check, test and lint in target/')]
mod cargo 'justfiles/cargo.just'

[doc('Flake checks and builds, in the Nix store')]
mod nix 'justfiles/nix.just'
```

A `test` recipe in the `cargo` module and a `check` recipe in the `nix` module then say by their names which build runs, and `just --list` shows what a repository offers.
A recipe that wraps the same tool with the same arguments as CI keeps the two from drifting apart.
