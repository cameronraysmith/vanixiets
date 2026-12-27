# DuckDB, DuckLake and SQLMesh

DuckDB, DuckLake, SQLMesh and Parquet files are documented alternatives, for projects that use them; new work takes the stores in [`../SKILL.md`](../SKILL.md#where-data-goes).
DuckDB stays a good tool for exploring files at a shell.

## DuckDB and DuckLake patterns

- The bindings are `duckdb` for Python, `DuckDB.jl` for Julia, `duckdb-rs` for Rust, and `async-duckdb` for an asynchronous Rust web service.
  They differ in how directly they yield Arrow data, so measure whether one copies before relying on it for large results.
- DuckLake keeps its catalog in a SQL database, not in metadata files, and its data in columnar files; `DATA_PATH` sets where the data lives, apart from the catalog.
- `CREATE TABLE ... WITH NO DATA` registers the schema of existing Parquet files without materializing them; the table's Arrow schema stays the authority, so compare the table this creates with it.
- `ducklake:hf://` opens a catalog hosted on HuggingFace, and `hf://` reads its datasets without downloading whole files.
- To let many clients query a remote catalog, run DuckDB on the server and stream Arrow record batches to them, so that no client downloads the dataset.

### Format evolution

Vortex (`vortex-data/vortex`) aims to succeed Parquet.
DuckDB reads and writes it natively, but DuckLake's catalog does not yet support it as a storage backend.

Lance (used by `slaf-project/slaf`) is an Arrow-native format optimized for ML and vector workloads.
DuckDB supports Lance via extension, and Lance files are lakehouse-compatible.

For DuckLake tables the practical stance is Parquet today, with Vortex and Lance as they mature.
DuckDB reads Parquet, Vortex and Lance, so query consumers get Arrow record batches whichever format backs the data; that a table reads as the same values after a change of format is shown by reading it back (`refinement-driven-development`, "Stored data", check 1).

## SQLMesh integration

- Give SQLMesh a DuckLake connection of its own for its state, separate from the catalog it builds; otherwise its plan and apply steps contend with DuckLake's transactions on the same catalog.
- Preview a change in a virtual environment and run its audits there before applying the plan.
- `preferences-schema-versioning` has an incremental model with grain, lookback and audits; as an update in place of a full computation it comes under "Checking and changing data" in [`../SKILL.md`](../SKILL.md#checking-and-changing-data).

A project that uses these tools and needs shared, downloadable datasets with no service of its own can combine three parts: SQLMesh for the transformations, DuckDB with a DuckLake catalog in a DuckDB file, and Parquet on HuggingFace Hub.
Add an ingestion tool or an orchestrator only when ingestion or scheduling outgrows what SQLMesh provides.
