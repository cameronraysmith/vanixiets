# A service or tool in Rust

Read this when choosing the libraries of a new application.
What belongs in Rust and what in another language, one binary, the catalogue of operations and the working loop are in `preferences-rust-development`, `14-application-stack.md`.

| Role | Tool | State | Why | What would change it | Checked |
|---|---|---|---|---|---|
| Core language | Rust, with crates written in Rust before bindings to C or C++ | Ready | Bindings add a second toolchain to every build and platform | | |
| Compiler | The nightly release that Charon pins, kept up to date | Ready | No change of compiler is needed to lift a function into Lean; which functions can be lifted is in `refinement-driven-development`, `references/lift-charon-aeneas.md` | Charon working on the stable release | 2026-12-26 |
| Domain types | Enums and structs written by hand from the Lean specification; nutype for a range or a rule on a string | Ready | The compiler then refuses the states the specification does not have | | 2026-12-26 |
| Quantities with a unit | uom | Ready by its documentation; not yet used in a program of ours | Dimensions are checked when compiling, at no cost when running | A first use that shows otherwise | 2026-12-26 |
| Decisions over state (decide and evolve) | fmodel-rust | Usable; tried | It is the pattern and little more | It is small and rarely released; the pattern is a few functions, so writing them by hand is the way back (`preferences-event-sourcing`) | 2026-12-26 |
| Stored and sent forms | serde on the stored or sent type, not on the domain type; serde_arrow for Arrow; schemars for JSON Schema | Ready; serde_arrow and schemars not yet used in a program of ours | The stored form then changes only when somebody changes it, never with a field of the domain type | | 2026-12-26 |
| State that one program keeps for itself, whose tasks take turns at writing | Turso | Usable; tried | Written in Rust and compatible with SQLite | Its release 1.0 makes it Ready. SQLite, a C library, is the way back | 2026-12-26 |
| Long-running work that must survive a crash | duroxide | Usable; tried with a store of our own on Turso, not yet in production | Workflows and activities run inside the program, with no service beside it | Its README calls it a preview. An outbox table and a worker are the way back (`preferences-rust-development`, `12-distributed-systems.md`) | 2026-12-26 |
| Who may do what | Cedar | Ready by its documentation; not yet used in a program of ours | Policies are data that can be read, tested and analysed apart from the code | | 2026-12-26 |
| HTTP server, command line | axum, clap | Ready; tried | | | 2026-12-26 |
| Tools for agents over the Model Context Protocol | rmcp | Ready, with frequent major versions | It is the protocol's official Rust library | | 2026-12-26 |
| One definition, several surfaces | server-less | Usable | It derives the axum, clap and Model Context Protocol surfaces from one `impl` block | It is young; adapters written by hand are the way back, and the rule is the one catalogue of operations, not this library | 2026-12-26 |
| Calls to a language model | rig | Usable | | Its README says that releases break its interface; a plain HTTP client is the way back | 2026-12-26 |
| Pages driven by the server | the crate `datastar` | Usable; tried | A thin layer over server-sent events, cheap to replace ([`web-and-documents.md`](web-and-documents.md)) | | 2026-12-26 |
| A database that many programs on several machines write to | PostgreSQL | Documented alternative | `preferences-schema-versioning` and `preferences-distributed-systems` describe its use | | |

## Traps

- **Turso's `CHECK` accepts a row whose condition is unknown,** as SQL does in general (seen at 0.8.4, in a run; not tried on a later release).
  A row with a missing tag gets through `CHECK (kind IN ('a', 'b'))` unless the tag is declared `NOT NULL`; `preferences-algebraic-data-types`, "Alternatives with fields of their own", has the constraint to write.
  `PRAGMA ignore_check_constraints = 1` turns the checks off for its connection (seen at 0.8.4, in a run), so no program sets it.
  `refinement-driven-development`, "Stored data", check 2, says what to test.
- **Turso is before its 1.0.**
  Hold it to one release or one commit, and run the tests of your own stores before moving it.
- **What is tried on Turso and what is not** (at 0.9.0-pre.10).
  Tried: one program whose connections write one at a time.
  In that trial, after a power cut, a killed program and a full disk, nothing that had been answered was lost and nothing was reported as saved that was not in the file.
  Not shown: writers that overlap (`BEGIN CONCURRENT`), long use and large files, a move from one version to the next with real data, and the way back to SQLite.
  Changing a table: `preferences-schema-versioning`, "Changing a table in Turso or in Lance", has what was tried and what was not.
- **Never open Turso's file with `sqlite3` while the program has it open** (a rule we follow; not tried by us): the two would write as if each were alone.
- **duroxide ships stores for SQLite and PostgreSQL and none for Turso** (seen at 0.2.1).
  A store for Turso is written in the project, and duroxide's own tests for stores check it; it then has to follow each release of duroxide.
- **fmodel-rust's handler for event-sourced aggregates does not check the version it read when it saves** (seen at 0.9.1).
  Add that check yourself (`preferences-rust-development`, `12-distributed-systems.md`).
- **serde_arrow chooses its Arrow version by a feature.**
  Take the one that Lance uses ([`data.md`](data.md)).
- **Cedar's proofs are about its model in Lean.**
  The Rust library is compared with that model by randomized tests and is not itself proved.

## Owned by other skills

| Role | Choice | Skill |
|---|---|---|
| Errors, lints, unsafe code, logging | anyhow and miette, clippy, Miri | `preferences-rust-development` |
| Building the workspace in Nix | crate2nix | `preferences-nix-development` |
| Event stores other than a table of one's own | KurrentDB | `preferences-event-sourcing` |
| Task runner | just, one module for each concern | `preferences-rust-development`, `14-application-stack.md` |
