# Data

Read this when choosing where facts are kept, how they are queried and how a result is known to be current.
Who has the authority over a table's schema and how stored data is checked are in `preferences-data-modeling` and in `refinement-driven-development`, "Stored data".

| Role | Tool | State | Why | What would change it | Checked |
|---|---|---|---|---|---|
| Columnar data in memory and between languages | Arrow; in Rust arrow-rs | Ready; tried | One layout that Rust, Python and Julia read without a copy | | 2026-12-26 |
| Bulk facts in versioned tables | Lance | Ready; tried on local disks | Versions, appends and reads by column, written in Rust, with no catalogue server: its directory namespace keeps tables as directories | Parquet files are the way back | 2026-12-26 |
| Queries over tables | DataFusion | Ready; tried | Written in Rust, and the engine Lance itself uses | | 2026-12-26 |
| Batch queries from Python | Polars' streaming engine, or DataFusion | Open | `preferences-data-modeling`, `references/datafusion-polars-lance.md`, has the measurements | | 2026-12-26 |
| What was built, from what, and whether it is current | A ledger table beside the tables | Ours | An orchestrator would be a second service; the rule is one table and one query | A project that already runs an orchestrator keeps it | 2026-12-26 |
| State that one program keeps for itself, whose tasks take turns at writing | Turso | Usable; tried | [`application.md`](application.md), which also names the alternative for writers on several machines | | 2026-12-26 |

**Versions move together.**
Lance fixes the major versions of DataFusion and Arrow, which are often not the newest.
Asking for a newer DataFusion beside Lance puts two copies of DataFusion and of Arrow into the lock file.

## Traps

- **Lance cannot store an Arrow union and has no check on rows** (seen at 15.0.0); even its primary key is not enforced.
  A type with alternatives is stored as a column for the alternative and nullable columns for its fields, and what keeps wrong rows out is a named check of the program (`refinement-driven-development`, "Stored data", check 2).
- **Lance on object storage is not measured by us.**
  The delay of each request may reorder the costs that the measurements on local disks show.
- **Lance releases break often.**
  Hold it to one release.

## Waiting for an event

| Role | Tool | The event | What to know | Checked |
|---|---|---|---|---|
| Queries over several machines | Ballista | One machine is not enough | It takes the codec for a table format from the user. Lance ships the conversion functions and no codec (seen at 15.0.0), so an adapter is to be written | 2026-12-26 |
| Views kept up to date by changes | dbsp | Computing again is too slow | It does not plug into DataFusion; the query is written again for it | 2026-12-26 |
| Matching records without a shared key | Splink | Exact keys are not enough | A Python package; it exchanges tables with the rest | 2026-12-26 |
| Formats a partner needs and we do not write | LinkML, Hydra | The partner names the format | A table's Arrow schema stays written by hand, and what they generate is checked against it (`preferences-data-modeling`) | 2026-12-26 |
| Distributions and statistics in Rust | statrs | A computation that has to run inside the Rust program | | 2026-12-26 |

## Documented alternatives

DuckDB, DuckLake, SQLMesh, Dagster and Parquet stay documented for projects that use them, in `preferences-data-modeling`, `preferences-schema-versioning` and `preferences-workflow-orchestration-algebra`; DuckDB is also a fine tool at a shell (`preferences-json-querying`).
None of them is the choice for new work.

## Owned by other skills

| Role | Choice | Skill |
|---|---|---|
| The authority over a table's schema | One Arrow schema for each table, written by hand, never generated from the specification or from a schema language | `preferences-data-modeling` |
| Passing tables between languages | The Arrow C Data Interface inside a process, Arrow IPC between processes | `preferences-data-modeling` |
