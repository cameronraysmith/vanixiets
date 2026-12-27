---
name: preferences-data-modeling
description: Data modeling conventions including Arrow-based columnar interchange, DataFusion and Polars over Lance tables, DuckDB/DuckLake lakehouse patterns, SQLMesh transformations, and scientific data contracts. Load when designing database structures, data pipelines, cross-language analytics, or data relationships, or when querying Lance tables.
---

# Data modeling

## Scope and purpose

**Default for new work:** declare each table's schema once, in Arrow, and check every row type against it; store the table in Lance, except in DuckLake, whose tables stay on Parquet; query it with DataFusion inside the Rust service that owns it. Batch jobs in Python query it with Polars.
The sections on DuckDB, DuckLake and SQLMesh are for projects that use them, and DuckDB stays a good tool for exploring files at a shell.
An existing project's stack wins.

What this document covers:
- Table schemas, their one authority, and Arrow between languages
- Data warehouse schemas and transformations via SQLMesh
- DuckLake operational patterns and remote data access
- Columnar format evolution (Parquet, Vortex, Lance)
- Choosing between DataFusion and Polars over Lance, and what to do when such a query fails, is slow or runs out of memory: [references/datafusion-polars-lance.md](references/datafusion-polars-lance.md)
- Data quality checks, validation, and scientific data contracts
- Semantic layers and metrics
- Pipeline orchestration patterns

Entities, workflows and state machines of an application are in `preferences-domain-modeling`; migrations and generated query code are in `preferences-schema-versioning`; orchestrators are in `preferences-workflow-orchestration-algebra`.

## Schema-first binding generation

Domain types and table schemas reach each language by different routes.

**Domain types are written straight from the specification.**
They are the alternatives that the transforms match on, written directly in each language (enums in Rust, tagged unions in Python) with no schema language between; `preferences-domain-modeling` owns them, and `refinement-driven-development` compares the code with the specification.

**Table schemas have one Arrow authority each.**
This covers the columnar, table and record types of data we ingest or derive.
One Arrow schema per table is the authority: every row type and table definition is generated from it or checked against it, and nothing else defines the same table.
A check fails when a row type, a table definition or a stored table disagrees with that schema.
Another check shows that the stored values satisfy the constraints a schema cannot express, such as ranges and relations between columns.
That Arrow schema is written by hand, in the language that owns the writes.
A schema language such as LinkML comes in only when a partner needs a format that we do not write ourselves; the bindings it then emits (pydantic, SQL DDL, JSON Schema, protobuf, TypeScript) are checked against the Arrow schema like every other row type.

The routes differ because table schemas cannot faithfully carry alternatives (A or B or C) whose handling a compiler checks for completeness.
Where a domain value with alternatives is stored in a table, say how, for example a column for the alternative and nullable columns for its fields.

Where a project keeps a Lean specification of its types (`spec-anchored-architecture`), neither the domain types nor the table schemas are generated from it.
The code and the table schemas are written to agree with the specification, and tests or checks compare them with it; for stored data, `refinement-driven-development`, "Stored data", says what they compare.

### Meaning in outside vocabularies

Which ontology term a column stands for is curated knowledge, and no type or specification implies it.
A project that needs it keeps it in a layer of its own, joined to the table schema by column name; a project that does not leaves the layer out.
A test can check the form of that layer; whether a term is the right one is for a curator to judge.
LinkML is a good tool for it; see [references/linkml-data-model.md](references/linkml-data-model.md).

## Checking and changing data

- Say of each table whether its rows can be computed again from other stored data.
  If they cannot, the table is an authority: it is backed up, and a correction is a new entry beside the old one.
  Only a duty to delete goes before this, and then what was derived from the fact goes too.
  If they can, it records the contract, the versions of the code and of the inputs, the parameters and the seed it came from, and it may be deleted.
  What could be computed again only with another result, such as the weights of a trained model, counts as the first kind.
- Validate bulk data at ingestion against the table's Arrow schema, and its values with checks over whole columns, in the runtime that owns the table.
  Per-record models such as Pydantic's are for configuration, requests and small payloads.
- State each table's grain (its primary key) with the table, and check it for uniqueness and nulls.
- Data files are append-only.
  An update to a table that can be computed again deletes and inserts a whole time partition, so that a rerun gives the same result, with a lookback window for late data; a fact that cannot be computed again is corrected by a new entry beside the old one.
  Do both in one transaction, and keep the previous snapshot until the result has been checked.
- Record a deletion as a tombstone rather than removing data, except where compliance demands removal.

*Semantic layer* has two senses, to be read from context: metrics and dimensions kept apart from physical storage, and the binding of columns to outside vocabularies described above.
Metrics in the first sense are defined once, in version control, and every tool reads that definition.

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
Each is a judgement to write down, not a property to check:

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

## Arrow as interoperability substrate

Within a process, results cross language boundaries through Arrow's C Data Interface without a copy, where both libraries implement it.
DataFusion, DuckDB, Polars, pyarrow and arrow-rs do; Arrow.jl did not when last checked, so a hand-over to or from Julia needs its own route (`preferences-python-development` has one).
Between processes, use Arrow IPC.

Reading from or writing to a file format still decodes or encodes.
Sharing also ends where a consumer converts: most conversions to pandas, and those to NumPy or JAX with nulls, several chunks or another type, copy.
Keep data in Arrow until the consumer that needs another layout, and never pass bulk data through Python objects; `preferences-python-development` lists these places and what to do at each, in `03-arrow-zero-copy-boundary.md`.

## DuckDB and DuckLake patterns

- The bindings are `duckdb` for Python, `DuckDB.jl` for Julia, `duckdb-rs` for Rust, and `async-duckdb` for an asynchronous Rust web service.
  They differ in how directly they yield Arrow data, so measure whether one copies before relying on it for large results.
- DuckLake keeps its catalog in a SQL database, not in metadata files, and its data in columnar files; `DATA_PATH` sets where the data lives, apart from the catalog.
- `CREATE TABLE ... WITH NO DATA` registers the schema of existing Parquet files without materializing them.
- `ducklake:hf://` opens a catalog hosted on HuggingFace, and `hf://` reads its datasets without downloading whole files.
- To let many clients query a remote catalog, run DuckDB on the server and stream Arrow record batches to them, so that no client downloads the dataset.

### Format evolution

Vortex (`vortex-data/vortex`) aims to succeed Parquet.
DuckDB reads and writes it natively, but DuckLake's catalog does not yet support it as a storage backend.

Lance (used by `slaf-project/slaf`) is an Arrow-native format optimized for ML and vector workloads.
DuckDB supports Lance via extension, and Lance files are lakehouse-compatible.

For DuckLake tables the practical stance is Parquet today, with Vortex and Lance as they mature.
DuckDB reads Parquet, Vortex and Lance, so the transition is transparent to query consumers — the Arrow record batches they receive are identical regardless of which on-disk format backs the data.
For tables that a Rust service queries in its own process, Lance is the default; that is a preference, not a measured result.
Read [references/datafusion-polars-lance.md](references/datafusion-polars-lance.md) before choosing the engine for tables in Lance; it compares engines, not storage formats.

## SQLMesh integration

- Give SQLMesh a DuckLake connection of its own for its state, separate from the catalog it builds; otherwise its plan and apply steps contend with DuckLake's transactions on the same catalog.
- Preview a change in a virtual environment and run its audits there before applying the plan.
- `preferences-schema-versioning` has an incremental model with grain, lookback and audits.

A project that needs shared, downloadable datasets and no service of its own can combine three parts: SQLMesh for the transformations, DuckDB with a DuckLake catalog in a DuckDB file, and Parquet on HuggingFace Hub.
Add an ingestion tool or an orchestrator only when ingestion or scheduling outgrows what SQLMesh provides.

## Scientific data contract patterns

- Store trajectories of variable length in Arrow list and struct columns, neither flattened nor padded to a fixed grid.
- Diagnostics have one row per `(dataset_id, parameter)`, and posterior samples one row per sample with a column per parameter.
- A registry table links each model version to its simulations, approximator and results, and says what invalidated them.

`preferences-scalable-probabilistic-modeling-workflow` has these tables in full, in `06-data-contract-and-diagnostic-reference.md`.
