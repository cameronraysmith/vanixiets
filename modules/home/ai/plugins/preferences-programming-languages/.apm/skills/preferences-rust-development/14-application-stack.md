# Application stack

Read this when starting an application or service, or deciding what belongs in Rust and what in another language.

An existing project's language and libraries win.
These are defaults for new work and for parts being replaced anyway.

## Rust first, not Rust only

Write the core in Rust wherever feasible: domain types and rules, storage, workflows, the server and the command line.
Prefer crates written in Rust over bindings to C and C++ libraries, which add a second toolchain to every build and platform.

Other languages keep what they do best:

| Language | Its part |
|---|---|
| Lean 4 | The specification of the codebase's types and architecture, written first and type-checked throughout; the Rust types mirror it, and it need not prove anything (`spec-anchored-architecture`) |
| Nix | Builds, checks and environments |
| Python | The interface people and libraries use for modelling, and a home for what only it has, such as JAX and BayesFlow (`preferences-python-development`) |
| Julia | Numerical simulation, called as a library inside the process of the Python or Rust program that runs the work |

Data crosses between them as Arrow and rests in Lance tables, so a table a simulation wrote is read back by the Rust service without a conversion step.

## One binary where relevant

Put the server, the command line, the workflows and the embedded databases in one binary when they are deployed together.
One binary has one version, one configuration and one thing to restart, and a call inside it needs no protocol.

Keep something in its own process when it has a reason to be there:

- a different language runtime (Julia is not one, outside the three cases that `preferences-python-development`, `02-interface-to-rust-and-julia.md`, names),
- a different scaling or failure boundary,
- a dependency whose versions conflict with the binary's, or
- work that runs on rented machines.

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

Which library serves each need, how ready it is and what the way back is stands in `preferred-stack`, `application.md` and `data.md`.
Look there before adding a dependency, and check a candidate's present state before depending on it.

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
