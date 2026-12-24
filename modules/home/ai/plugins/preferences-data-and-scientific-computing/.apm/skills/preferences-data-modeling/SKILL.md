---
name: preferences-data-modeling
description: Data modeling conventions including Arrow-based columnar interchange, DuckDB/DuckLake lakehouse patterns, SQLMesh transformations, and scientific data contracts. Load when designing database structures, data pipelines, cross-language analytics, or data relationships.
---

# Data modeling

## Scope and purpose

This document covers data modeling for data pipelines and analytics, with Apache Arrow as the in-memory interchange format and as the contract for every table.

**Default for new work:** declare each table's schema once, in Arrow, and check every row type against it; store the table in Lance; query it with DataFusion inside the Rust service that owns it.
The sections on DuckDB, DuckLake and SQLMesh are for projects that use them, and DuckDB stays a good tool for exploring files at a shell.
An existing project's stack wins.

What this document covers:
- Arrow columnar format as the interoperability substrate across language runtimes
- Cross-language DuckDB bindings producing Arrow record batches
- Data warehouse schemas and transformations via SQLMesh
- DuckLake operational patterns and remote data access
- Columnar format evolution (Parquet, Vortex, Lance)
- Data quality checks, validation, and scientific data contracts
- Semantic layers and metrics
- Pipeline orchestration patterns

What this document does not cover:
- Application domain modeling (see `preferences-domain-modeling`)
- Business logic workflows
- State machines for entity lifecycles
- Smart constructors for domain types

The key distinction is that this document is about modeling data at rest (tables, schemas, metrics) and data in motion (Arrow record batches, IPC, cross-language interchange) while `preferences-domain-modeling` is about modeling domain logic (entities, workflows, state transitions).

For application domain modeling using functional programming patterns, see:
- `preferences-domain-modeling` for core patterns (smart constructors, state machines, workflows, aggregates)
- `preferences-architectural-patterns` for application structure (onion architecture, dependency injection)

## Foundational principles

### Type safety

Data schemas are contracts.
Treat them as type signatures that make implicit assumptions explicit.

- Validate bulk data at ingestion against the table's Arrow schema, and its values with checks over whole columns; keep per-record models such as Pydantic's for configuration, requests and small payloads
- Define explicit column types in all model definitions (avoid `SELECT *`)
- Document grain (primary keys) as part of the model contract
- Implement audit checks (uniqueness, not-null constraints) as executable type constraints
- Leverage schema evolution capabilities for non-breaking changes only
- Test schema changes in isolated environments before applying to production

### Functional patterns

Data transformations should behave as pure functions where practical.

- Treat SQL views and models as lazily-evaluated pure functions
- Use immutable data files (Parquet via DuckLake or similar formats)
- Make state changes explicit through snapshots and time travel capabilities
- Isolate side effects at pipeline boundaries (ingestion, egress)
- Prefer composition over inheritance in metric and model definitions
- Document data lineage as function composition chains

### Immutability and append-only patterns

Once written, data files should never be modified in place.

- Use append-only data files for all raw and processed data
- Implement updates through delete-insert patterns at partition boundaries
- Maintain historical snapshots for reproducibility and debugging
- Version all schema and model definitions in source control
- Treat data deletions as tombstone markers rather than physical removal where compliance allows

## Schema management

### Evolution principles

Schema changes should be transactional and backward-compatible when possible.

- Use transactional DDL for all schema modifications
- Document breaking vs non-breaking changes explicitly
- Employ column-level lineage tracking for impact analysis
- Test schema changes in virtual or development environments first
- Plan migration paths for breaking changes
- Maintain schema documentation alongside code

### Validation at boundaries

Validate data shape and constraints at system boundaries.

- Implement validation at ingestion points (before data enters the lake)
- Check records one at a time (Pydantic or similar in Python) only where they are few; check bulk data by column, in the runtime that owns the table
- Define data quality checks as executable contracts
- Fail fast on validation errors rather than propagating bad data
- Log validation failures for debugging and monitoring
- Consider partial validation for streaming scenarios (LLM outputs, etc.)

### Type-driven design with ADTs

For comprehensive guidance on modeling domain types and error handling, see:

- `preferences-algebraic-data-types` — sum types (discriminated unions), product types, newtype pattern, making illegal states unrepresentable
- `preferences-railway-oriented-programming` — Result types, bind/apply composition, effect signatures, two-track model

Key principles from ADT design:
- Use sum types (ENUMs, discriminated unions) to model "OR" relationships
- Use product types (records, tables) to model "AND" relationships
- Wrap primitives in newtypes to prevent semantic confusion (UserId vs OrderId)
- Design schemas so illegal states cannot be represented
- Use Result<T, E> for operations that can fail
- Distinguish bind (sequential, short-circuit) from apply (parallel, collect errors)

### Schema-first binding generation

Domain types and table schemas reach each language by different routes.

**Domain types are written straight from the specification.**
They are the alternatives that the transforms match on, written directly in each language (Rust enums, Python Expression tagged unions) with no schema language between; preferences-domain-modeling owns them, and refinement-driven-development compares the code with the specification.

**Table schemas have one Arrow authority each.**
This covers the columnar, table and record types of data we ingest or derive.
One Arrow schema per table is the authority: every row type and table definition is generated from it or checked against it, and nothing else defines the same table.
A check fails when a row type, a table definition or a stored table disagrees with that schema.
Another check shows that the stored values satisfy the constraints a schema cannot express, such as ranges and relations between columns.
Each project chooses how that Arrow schema comes about: written by hand in the language that owns the writes, or generated from a schema language such as LinkML, where one YAML schema also emits pydantic, SQL DDL, JSON Schema, protobuf, and TypeScript bindings on demand.
Bindings that such a schema language emits are checked against the Arrow schema like every other row type.
LinkML belongs to the same codegen-from-one-schema family as sqlc; see preferences-schema-versioning for that toolchain.

The routes differ because frame-based and relational schemas cannot faithfully carry alternatives (A or B or C) whose handling a compiler checks for completeness; a table is a product of columns, so little is lost by describing it in a schema language.
Where a domain value with alternatives is stored in a table, say how, for example a column for the alternative and nullable columns for its fields, and test that writing and reading a value returns it.

Where a project keeps a Lean specification of its types (spec-anchored-architecture), neither the domain types nor the table schemas are generated from it.
The code and the table schemas are written to agree with the specification, and tests or checks compare them with it.

### Meaning in outside vocabularies

Structure and meaning are kept apart.
Which ontology term a column stands for is curated knowledge, and no type or specification implies it.
A project that needs it keeps it in a layer of its own, joined to the table schema by column name; a project that does not leaves the layer out.
A test can check the form of that layer; whether a term is the right one is for a curator to judge.
LinkML is a good tool for it; see [references/linkml-data-model.md](references/linkml-data-model.md).

## Incremental processing patterns

### Time-partitioned models

When processing event data, partition by time to enable efficient incremental updates.

- Use `INCREMENTAL_BY_TIME_RANGE` or equivalent patterns for time-series data
- Configure lookback windows to handle late-arriving data gracefully
- Document time columns and partition granularity explicitly
- Implement idempotent transformations (delete + insert within partition)
- Track processing state explicitly (watermarks, snapshots)
- Test backfill and reprocessing scenarios

### State tracking

Make data pipeline state explicit and queryable.

- Maintain processing metadata (last processed timestamp, record counts)
- Use snapshots for point-in-time recovery
- Implement time travel for debugging and rollback
- Track data lineage and transformation history
- Version control pipeline definitions and state schemas

For modeling pipeline execution states (Pending, Running, Completed, Failed), consider using state machine patterns from `preferences-domain-modeling` §"Pattern 3: State machines for entity lifecycles".
This applies to job status tracking, data quality checks, and orchestration workflows.

## Semantic layer patterns

In this section *semantic layer* means the BI and metrics sense: business logic (metrics, dimensions) separated from physical storage.
This is a distinct sense from the layer that binds columns to outside vocabularies (SHACL, OWL, RDF), described in "Meaning in outside vocabularies" above; both senses are legitimate, and the term should be read from context.

### Logical vs physical separation

Separate business logic (metrics, dimensions) from physical storage schema.

- Define metrics once in version-controlled configuration (YAML, SQL)
- Abstract physical table structure behind logical views
- Enable ad-hoc query composition without pre-aggregation
- Use semantic definitions as documentation and contracts
- Maintain metric lineage and dependencies explicitly
- Test metrics in isolation from physical implementation

### Metric composition

Build complex metrics from simpler, reusable components.

- Define base metrics as atomic units
- Compose derived metrics from base metrics with explicit dependencies
- Document metric calculation logic alongside definitions
- Version metrics and track breaking changes
- Validate metric consistency across different tools and interfaces

## Arrow as interoperability substrate

Apache Arrow is the in-memory columnar format that query engines, table formats and languages share.
It connects the engine (DataFusion, DuckDB or Polars), on-disk storage (Lance or Parquet), and computational consumers across Python, Julia, and Rust.

Arrow record batches serve as the universal in-memory interchange format.
Within a process, results cross language boundaries through Arrow's C Data Interface without serialization or copying, where both libraries implement it.
DataFusion, DuckDB, Polars, pyarrow and arrow-rs do; Arrow.jl did not in December 2026, so a hand-over to or from Julia needs its own route (`preferences-python-development` has one).
Parquet files memory-map to Arrow with predicate pushdown, so the transition from storage to compute avoids unnecessary materialization.
Arrow IPC enables efficient cross-process and cross-language data transfer, and GPU streaming via Arrow IPC or GDS/KvikIO saturates GPU compute without CPU-side bottlenecks.

The practical consequence is that a consumer that speaks Arrow, such as a Python dataframe library or a Rust web server, receives query results with no intermediate representation.
Reading from or writing to a file format still decodes or encodes.
Sharing also ends where a consumer converts: most conversions to pandas, and those to NumPy or JAX with nulls, several chunks or another type, copy.
`preferences-python-development` lists these places and what to do at each, in `03-arrow-zero-copy-boundary.md`.

### Cross-language DuckDB bindings

DuckDB has bindings in all three languages, which vary in maturity and in how directly they yield Arrow data.

- Python: `duckdb` package, the most mature binding with tight pandas and polars integration
- Julia: `DuckDB.jl` (`duckdb/DuckDB.jl`), which lets Julia's scientific libraries read lakehouse data
- Rust: `duckdb-rs` (`duckdb/duckdb-rs`) for embedded analytics, and `async-duckdb` (`jessekrubin/async-duckdb`) for async web application serving via axum

A single DuckLake catalog can serve Python notebooks, Julia processes and Rust services.
Measure whether a given binding copies before relying on it for large results.

## DuckDB and DuckLake patterns

Read models and materialized views in analytics architectures form a Galois connection with the underlying event log or source data.
The projection from events to views is information-lossy but composable; views are quotients of the source data under an equivalence relation.
Query caching is memoization over the query profunctor, with cache invalidation governed by naturality conditions.
DuckLake's time-travel capability implements temporal versioning as indexed types, connecting to the bitemporal semantics described in event sourcing.
See preferences-theoretical-foundations references/abstraction-as-adjunction.md for the order-theoretic model in which a best abstraction, when one exists, is the left adjoint of a Galois connection.

### Metadata management

Store catalog metadata in SQL databases, not file-based catalogs.

- Use DuckLake or similar for lakehouse patterns with full ACID support
- Store all table metadata (schemas, snapshots, statistics) in relational catalogs
- Leverage transactional guarantees for atomic updates
- Query metadata tables directly for lineage and governance
- Avoid complex file-based metadata (JSON, Avro manifests) where possible

### Query optimization

Leverage DuckDB's strengths for analytical workloads.

- Use Parquet for columnar storage with compression
- Push down predicates and projections to file scans
- Leverage partition pruning through statistics
- Query data where it lives to reduce data movement
- Use inline data storage for small, frequently-changing tables
- Profile queries to identify bottlenecks

### Local development to production

Bridge local DuckDB development with production deployments.

- Develop and test locally with DuckDB files or in-memory databases
- Use consistent SQL dialect between local and production environments
- Deploy to cloud environments (Fabric, MotherDuck) with minimal code changes
- Maintain parity between local and production data samples
- Test incremental logic locally before scheduling in production

### DuckLake operational patterns

DuckLake provides ACID transactions without running a database server, implementing an embedded lakehouse pattern where the catalog is a DuckDB database and data lives in columnar files.

Zero-copy table registration via `CREATE TABLE ... WITH NO DATA` registers external schemas without materializing data, which is useful for schema-only integration with existing Parquet file collections.
The `DATA_PATH` sentinel controls where materialized data lives, separating catalog state from data storage location.
The `ducklake:hf://` protocol enables direct catalog access to HuggingFace-hosted datasets.

For SQLMesh integration, use a separate DuckLake state connection to keep the transformation engine's internal state isolated from the catalog being built.
This avoids contention between SQLMesh's plan/apply lifecycle and DuckLake's ACID transactions on the same catalog.

### httpfs and remote data access

DuckDB's httpfs extension enables predicate pushdown over remote Parquet files, meaning only the relevant row groups and columns are transferred over the network.
The `hf://` protocol provides native access to HuggingFace Hub datasets without downloading full files locally.

This enables server-side DuckDB architectures where a web application queries remote DuckLake catalogs and streams Arrow record batches to clients, avoiding the need for browsers or client applications to download full datasets.
Combined with DuckLake's catalog metadata, the query planner can prune partitions and push predicates before any data crosses the network boundary.

### Format evolution

Parquet is the current standard on-disk columnar format and the default for DuckLake data storage.
Two emerging formats extend the columnar ecosystem in complementary directions.

Vortex (`vortex-data/vortex`) is an emerging successor to Parquet with improved compression and query performance.
DuckDB already supports native Vortex read and write, though DuckLake's catalog implementation does not yet support Vortex as a storage backend.

Lance (used by `slaf-project/slaf`) is an Arrow-native format optimized for ML and vector workloads.
DuckDB supports Lance via extension, and Lance files are lakehouse-compatible.

The practical stance is Parquet today, with Vortex and Lance as they mature.
DuckDB's native support for all three formats means the transition is transparent to query consumers — the Arrow record batches they receive are identical regardless of which on-disk format backs the data.

## SQLMesh integration

### Model kinds and patterns

Choose appropriate model kinds for different use cases.

- `SEED` - for static reference data loaded from files
- `INCREMENTAL_BY_TIME_RANGE` - for time-partitioned event data
- `VIEW` - for logical transformations without materialization
- `FULL` - for complete refresh of derived tables
- Document rationale for model kind selection

### Virtual environments and testing

Test changes safely before affecting production.

- Use virtual environments to preview changes
- Run audits and tests before applying plans
- Validate data quality in isolated environments
- Enable column-level lineage for impact analysis
- Roll back changes atomically if issues arise

### Audit and governance

Build data quality checks into model definitions.

- Define audits as executable contracts (unique, not-null, ranges)
- Document grain (primary keys) explicitly in model metadata
- Track model dependencies and lineage
- Version models and track breaking changes
- Implement continuous testing for data quality

## Scientific data contract patterns

Data artifacts from scientific and computational workflows benefit from columnar storage that a query engine can read directly, when they follow consistent structural conventions.

Simulation ensembles produce millions of (parameter, observation) pairs where observations may be variable-length time series.
Arrow list and struct columns naturally represent these variable-length trajectories without flattening to a fixed grid, and engines with nested types query them without denormalization.

Diagnostic tables — SBC ranks, z-scores, contractions, calibration metrics — are inherently tabular with one row per (dataset_id, parameter).
These are the simplest case: flat columnar tables that translate directly to diagnostic visualizations.

Posterior samples are tabular with (sample_id, parameter columns), directly queryable for summary statistics, quantiles, and convergence diagnostics.
Storing these in a versioned table format, or as Parquet partitioned by model version, enables queries across model iterations.

Model provenance registries track which artifacts belong to which model version: (model_version, ensemble_path, approximator_path, timestamp, invalidated_by).
This is the metadata layer that connects simulation outputs, trained approximators, and diagnostic results into a queryable lineage graph.

Experimental design sweep results follow the pattern (design_config, parameter, metric_value), enabling cross-configuration queries to identify which experimental designs yield the best inference performance.

See `preferences-scalable-probabilistic-modeling-workflow` section 06 for diagnostic threshold definitions and paradigm-specific applicability.

## A serverless lakehouse with DuckDB

A project that needs shared, downloadable datasets and no service of its own can combine three components: SQLMesh for data build and transformation, DuckDB with DuckLake for catalog management and query, and HuggingFace Hub with git-xet/git-lfs for data hosting and distribution.
The catalog is then a DuckDB file, data lives in Parquet on HuggingFace, and SQLMesh manages the transformation DAG.

Add an ingestion tool or an orchestrator only when ingestion or scheduling outgrows what SQLMesh provides.

## Composability and modularity

### Reusable transformations

Build libraries of reusable data transformations.

- Extract common logic into views or utility models
- Parameterize transformations where appropriate
- Document inputs, outputs, and assumptions
- Test transformations in isolation
- Version transformation logic separately from business rules

### Cross-tool consistency

Ensure metrics and logic remain consistent across tools.

- Define metrics in a central semantic layer
- Use the same SQL dialect across tools where possible
- Share schema definitions between validation and transformation code
- Test metric calculations across different interfaces
- Document expected behavior and edge cases

## Best practices summary

When modeling data, prioritize:

1. Explicit contracts — schemas, types, and constraints as documentation
2. Immutability — append-only patterns and versioning
3. Composability — building complex models from simple, reusable components
4. Testability — validating transformations in isolation
5. Lineage — tracking data flow from source to consumption
6. Type safety — leveraging type systems to catch errors early
7. Transactionality — ACID guarantees for consistency
8. Separation of concerns — logical models separate from physical storage
9. Arrow interchange — zero-copy columnar format as the universal data handoff between languages and processes; keep data in Arrow until the consumer that needs another layout, and never pass bulk data through Python objects

Remember that data pipelines should make side effects explicit in their signatures and isolate them at boundaries to preserve compositionality, discharging those effects through capability interfaces and handlers rather than committing to any single carrier such as a monad transformer stack.
See preferences-theoretical-foundations (and its references/effects-handlers.md) for why a capability interface, not a transformer tower, is the primitive.

For concrete implementation patterns see `preferences-railway-oriented-programming` (Result types, bind/apply, effect signatures) and `preferences-algebraic-data-types` (domain modeling with sum/product types).
