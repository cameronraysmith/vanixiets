---
name: preferences-data-modeling
description: >-
  Use when designing a table, a schema, a data pipeline or analytics across languages, when deciding how a type with a rule is stored, or when querying Lance tables. Stored data comes under the same laws as code: read refinement-driven-development first for those laws, then this skill for what remains of data engineering under each of them and what no law settles. The default is one Arrow schema, written by hand, for each table that a second program reads, a program's own state in Turso, bulk facts in Lance, DataFusion in the Rust service that owns a table and Polars or DataFusion from Python. DuckDB, DuckLake and SQLMesh are documented alternatives, for projects that already use them.
---

# Data modeling

A table, a file or a message realizes a domain type of `preferences-domain-modeling`: the type says which values exist, and the stored form reads back as those values and nothing else.
Laws L4 to L6 say when it does.
`refinement-driven-development` states them under "Stored data", as four checks, and lists the laws in `references/the-laws.md`; read "Stored data" first.
Like code, a stored form is not trusted and may be replaced, as long as its facts are kept.
An existing project's stack wins.

## Where data goes

| Data | Store | What the store refuses |
|---|---|---|
| State that one program keeps for itself, whose tasks take turns at writing | Turso, with SQLite as the way back (`preferred-stack`, `application.md`) | Rows that break a constraint the table declares |
| Bulk facts in versioned tables | Lance (`preferred-stack`, `data.md`) | Only what does not fit the column types; no rule about values, not even the primary key |

A project therefore has two checks:

- **What a store cannot refuse is held by a named check of the program** (`refinement-driven-development`, "Stored data", check 2).
  Lance refuses only what does not fit the column types, so there every rule about values, the key and the alternatives included, rests on that check.
- **Every load of a table is counted**, and the check fails when a row that was read is neither stored nor refused with its reason (`refinement-driven-development`, "Stored data", "What comes from outside", has the equation).

Query Lance with DataFusion in the Rust service that owns the table and with Polars or DataFusion from Python; [references/datafusion-polars-lance.md](references/datafusion-polars-lance.md) has the measurements and the traps.
Lance for bulk facts is a preference, not a measured result.
DuckDB, DuckLake, SQLMesh and Parquet files are documented alternatives for projects that use them: [references/duckdb-ducklake-sqlmesh.md](references/duckdb-ducklake-sqlmesh.md).

## Domain types and table schemas

Domain types and table schemas reach each language by different routes.
Neither is generated from the Lean specification (`spec-anchored-architecture`): both are written to agree with it, and checks compare them with it.

**Domain types are written straight from the specification.**
They are the alternatives that the transforms match on, written directly in each language (enums in Rust, tagged unions in Python) with no schema language between; `preferences-domain-modeling` owns them, and `refinement-driven-development` compares the code with the specification.

**Table schemas have one Arrow authority each.**
A table that a second program reads, or whose rows are exported, has one Arrow schema as its authority.
Every row type and table definition is generated from it or checked against it, and nothing else defines the same table.
A check fails when a row type, a table definition or a stored table disagrees with that schema.
Another check shows that the stored values satisfy the constraints a schema cannot express, such as ranges and relations between columns.

That Arrow schema is written by hand, in the language that owns the writes.
The row type is its own type, beside the domain type; `preferred-stack`, `application.md`, names the libraries for stored and sent forms.
A schema language comes in only when a partner needs a format that we do not write ourselves, and what it generates is checked against the Arrow schema ([references/linkml-partner-format.md](references/linkml-partner-format.md)).

A table that only one program reads and writes does not need an Arrow schema: the script that creates it is its authority.
Write the Arrow schema before a second program reads the table or its rows are exported.

The routes differ because no table schema carries alternatives so that a compiler can check that each is handled.
`preferences-algebraic-data-types`, "Storing alternatives", says how such a type is stored.
`preferences-scalable-probabilistic-modeling-workflow`, `06-data-contract-and-diagnostic-reference.md`, has layouts for trajectories, diagnostics and posterior samples.

### Meaning in outside vocabularies

Which ontology term a column stands for is curated knowledge, and no type or specification implies it.
A project that needs it keeps it in a layer of its own, joined to the table schema by column name.
A check fails when the layer names a column the schema does not have; whether a term is the right one is for a curator to judge.

## Checking and changing data

- Say of each table whether its rows can be computed again from other stored data.
  If they cannot, the table is an authority: it is backed up, and a correction or a withdrawal is a new entry beside the old one.
  Only a duty to delete goes before this, and then what was derived from the fact goes too.
  If they can, the table is derived: it records the key of the law of rebuild (`preferences-workflow-orchestration-algebra`, `04-durable-workflows-and-ledger.md`, "The ledger") and may be deleted.
  A result that a second run would give only within the contract's bound, such as trained weights, is derived and records that key; it is backed up all the same where other results rest on this very one.
- Validate bulk data at ingestion against the table's Arrow schema, and its values with checks over whole columns, in the runtime that owns the table.
- State each table's grain (its primary key) with the table, and check it for uniqueness and nulls.
- A derived table is computed again in full by default.
  An update in place of the full computation, such as replacing one time partition, is licensed by the law of change, and a repeat by the law of retry (`preferences-workflow-orchestration-algebra`, `03-fp-discipline-and-enforcement.md`, "Merging partitions"; `preferences-distributed-systems`, "Repeated messages").
  Particular to tables: rows that arrive later than the range an update reads are missed without a sign, so the test against the full computation includes such rows.
  Also particular to tables: readers open the version that the ledger names, never the newest (`04-durable-workflows-and-ledger.md`, "Rules for the steps").
- Define each metric once, in version control, for every tool to read.

## Data engineering as refinement

The usual subjects of data engineering are cases of the laws listed in `refinement-driven-development`, `references/the-laws.md`, and each is checked where its law is stated:

| Subject | Stated in |
|---|---|
| Schemas, serialization, checks on rows | `refinement-driven-development`, "Stored data", checks 1 and 2 |
| Transformations in SQL or in a query engine | the same, check 3 |
| Schema evolution, migrations, backfills | the same, check 4; `preferences-schema-versioning` |
| Ingestion | the same, "What comes from outside" |
| Incremental models, streaming, materialized views | `preferences-workflow-orchestration-algebra`, `03-fp-discipline-and-enforcement.md` |
| Partitioning and distributed queries | `preferences-theoretical-foundations`, rules 3 and 4 |
| Delivery at least once, idempotent writes | `preferences-distributed-systems`, "Repeated messages" |
| Orchestration, caching, lineage, reproducibility | `preferences-workflow-orchestration-algebra`, `04-durable-workflows-and-ledger.md` |
| Data contracts between teams | `preferences-bounded-context-design`; `preferences-theoretical-foundations`, `references/assume-guarantee-contracts.md` |
| Data quality checks and monitoring | `preferences-compositional-continuous-verification`; `preferences-validation-assurance`, "Evidence for two parts together" |

Which tool serves each row is in `preferred-stack`.

## What no law settles

Four things in work with data remain when the laws are met.
Each begins as a judgment that no check can make; once written down, it is a clause of the contract like any other and gets a check that can fail:

- **How uncertain a value is.**
  The laws join certainties about parts; none says how the size of an error grows over several steps.
  Where a result is approximate, state at each step the relation that takes the place of equality, with its bound.
- **Whether two records mean the same thing.**
  With an exact key this is a constraint of the store, or a named check where the store cannot refuse.
  Without one it is a model with an error rate, and its matches are derived data that can be computed again.
- **Cost:** how a table is laid out and partitioned, and what is kept ready.
  A layout may change freely as long as the table reads as the same values.
- **Duties,** such as deleting a person's data or keeping records for a period.
  The first item under "Checking and changing data" gives the order, the duty first and with it what was derived; which duties hold comes from outside the program.

## Tables between languages

Programs in different languages hand each other tables and, inside one process, plain arrays of numbers, never types: a table crosses within a process through Arrow's C Data Interface and between processes as Arrow IPC.
Keep data in Arrow until the consumer that needs another layout; `preferences-python-development` says where a hand-over copies after all (`03-arrow-zero-copy-boundary.md`) and how tables cross to Rust and Julia (`02-interface-to-rust-and-julia.md`).
