# DataFusion and Polars over Lance

Read this before choosing an engine for tables stored in Lance, or when a query over them is slow, fails, or runs out of memory.

## What this rests on

The measurements were made on 8 December 2026 with pylance 15.0.0 (which embeds DataFusion 55.0.0 and arrow-rs 59.2), datafusion-python 55.0.0, polars 2.2.0 and pyarrow 26.0.1.
They used TPC-H at scale factors 10 and 100 (SF10 and SF100) on one 18-core, 64 GiB Apple-silicon Mac reading local NVMe.
The runs with a memory limit used a 16 GiB Linux virtual machine on the same Mac, reading the data through a shared mount, so their times do not compare with the Mac's.
Every run was one query at a time.
Other work shared the machine, so the engines rank against each other, and no single time predicts another machine.

Measure again when any of these versions changes: several findings are properties of Lance's table provider, which is under active development.

With datafusion-python 56.0.0 and pyarrow 27.0.0, small trials gave the same results for float literals, for filters on unsigned columns and for hash joins that do not spill.
None of these trials read a Lance table through DataFusion, which fails with 56.0.0 (see "Versions move together").
The float literals needed no table, the joins read Parquet files, and the filters ran in Polars and in Lance's own scanner.
The times and the memory figures were not measured again.

### Not measured

Do not promise any of these on the strength of this page:

- **Many clients at once.** The latency of a server under simultaneous requests is unknown, and so is whether the single-partition cost below matters there.
- **Object storage.** The delay of each request to S3 or R2 may reorder every cost here.
- **Newer versions** of Lance, DataFusion or Polars, apart from the small trials above.
- **A table provider that reads Lance fragments as separate partitions.** It should remove the single-partition cost below, but none was built.

## Which engine

| Work | Engine | Why |
|---|---|---|
| A Rust service that embeds a query engine | DataFusion, through Lance's `LanceTableProvider` | Memory limits per query, cancellation, async execution on tokio, extension points, and a provider that Lance maintains. Polars limits memory per process, runs on its own threads, and has no Rust integration from Lance. `preferences-hypermedia-development`, `08-analytics-data-serving.md`, has the arrangement in a web server |
| Batch jobs in Python | Open: Polars' streaming engine, through `pl.scan_pyarrow_dataset`, or DataFusion | At SF10 on one Mac, Polars was faster on 21 of 22 TPC-H queries and level on the other (geometric mean 0.146 s against 0.408 s with warm caches, 0.304 s against 0.561 s cold). At SF100 it finished all six heavy queries tried; DataFusion, with a 24 GiB memory pool and its default hash joins, failed two. DataFusion limits memory per query and is the Rust service's engine. With Polars, pass `allow_pyarrow_filter=False` where a filter meets nulls. In a container of a few GiB, test both |

The first row rests on what a server needs, not on a measured server.
Avoid Polars' in-memory engine and LanceDB's `to_polars()` for these jobs: the first was 3.2 times slower than the streaming engine on the SF10 geometric mean, the second 3.4 times on one aggregation.

On five heavy TPC-H queries, Rust and Python ran DataFusion within about 10% of each other, so moving a query from Python to Rust is not by itself a speedup.

## Traps with DataFusion

- **One partition per table.** Lance's provider hands DataFusion each table as a single partition, so repartitioning above a scan runs on one thread. At SF10, spreading the stream before the join took one query from 0.56 to 0.32 s; the probe did it by reading each table through a view with `WHERE random() >= 0.0`. This was a probe on one query, not a recommended setting.
- **Filters that keep most rows.** The provider accepts every filter, and Lance reads as if a filter keeps about 0.1% of rows. A Rust wrapper that declined every filter halved one query and cut another by 30%. Declining only the filters that keep most rows, while pushing selective ones down so that Lance's indexes apply, follows from this but was not built. The Python binding exposes no such setting.
- **Hash joins do not spill.** Large joins fail with `Resources exhausted` in `HashJoinInput`. Setting `datafusion.optimizer.prefer_hash_join` to `false` selects sort-merge joins, which spill. At SF100 with a 24 GiB pool they finished both failing queries, 9 to 11 times slower than Polars. Set it only for queries whose hash joins fail, because it made joins that already fit 2 to 8 times slower. It does not rescue a small container: under a 3 GiB limit in the Linux virtual machine it finished one of six queries, where hash joins finished three.
- **The memory pool does not count everything.** With the pool at 75% of a 6 GiB or 3 GiB limit, the kernel still killed some queries. Leave headroom outside the pool, and test the container size under a hard limit.
- **Open files.** Spilling joins open many files and exceeded the soft limit of 1,024 that a systemd scope starts with, so raise it. Keeping spill files on local disk is a precaution, not a measured gain.
- **Float literals.** Without `datafusion.sql_parser.parse_float_as_decimal`, `0.06 + 0.01` parses below `0.07`, and a query using it as a bound returned a wrong total.
- **Exact equality on float sums.** Summation order varies between runs, so a query comparing two float sums returned one row or none from run to run. It was seen only in DataFusion, but expect the same risk in any engine that sums floats in parallel. Where totals must be equal, sum integers or fixed-point decimals (`preferences-theoretical-foundations`, rule 4).

## Traps with Polars

- **Polars' own filters fail on unsigned columns in Lance.** Polars passes filters to Lance as pyarrow expressions, and on `uint8`, `uint16`, `uint32` and `uint64` columns the query fails, for example with `ArrowInvalid`; Polars does not fall back by itself. Give Lance the filter as a SQL string, `ds.scanner(filter="k < 10")`, and let Polars read the result, which also uses indexes. Or pass `allow_pyarrow_filter=False` to `pl.scan_pyarrow_dataset`, which reads every row of the columns used and filters in Polars.
- **`scan_pyarrow_dataset` is marked unstable.** Its documentation warns that pushed-down comparisons with nulls can give other results than Polars, and that predicates pass through Python's `eval`, so never build them from untrusted input. `allow_pyarrow_filter=False` avoids the pushdown.
- **Large joins can be killed.** In these runs the kernel killed the process when the limit was below the join's working set. No memory budget was set for them; `POLARS_OOC_MEMORY_BUDGET_MB` sets one for the streaming engine. In a separate trial on one Mac, with a budget of 500 MB, a join of two Parquet tables of 40 million rows peaked at 2.2 to 2.3 GB instead of 4.75 GB. In the same trial the join took 2.7 to 2.9 s instead of 1.0 s. The peak was still more than four times the budget, and the setting was not tried over Lance or under a hard limit, so set it well below the container's limit and test under that limit. Without it, size the container above the largest join's working set. The heaviest of these at SF100 peaked at about 12 GiB: all six queries finished under a 12 GiB limit with almost no room left, and three were killed at 6 GiB.

## Indexes

Add a BTREE index on the key a table is sorted by, when jobs select by that key.
With warm caches at SF100, finding one key went from 0.2 s to 2 ms in DataFusion and from 0.11 s to 1 ms in Polars, and the read from 1.7 GB to almost nothing.
With cold caches the gain was about threefold, from 0.3 to 0.1 s.
The gain shrinks as more rows match: selecting 10% of the keys took Polars 0.36 s with the index and 0.40 s without.

Measure any other index before keeping it.
Where matching rows are scattered across a table sorted by another column, the index read fewer bytes but took longer than a scan for a single date.
A bitmap index on a column with few values helped DataFusion, and helped Polars when Lance got the filter as a SQL string, but slowed Polars' own pushdown.

## Writing results into Lance

Peak memory at SF100, for a projection of 312 million rows and four columns and for a `merge_insert` of 15 million rows into 150 million:

| From | Use | Avoid |
|---|---|---|
| Polars | `LazyFrame.collect_batches` streamed into `lance.write_dataset` (1.4 GiB) | `collect` first (12.5 GiB) |
| DataFusion in Python | `execute_stream()` (1.0 GiB) | `pa.RecordBatchReader.from_stream`, which drains partitions one after another (19.9 GiB) |
| Polars, with `merge_insert` | A collected table, when it fits in memory (2.6 GiB) | A stream source (12.6 GiB; the cause is not known) |

DataFusion's streams peaked at 14.3 to 14.5 GiB in the same `merge_insert`; collecting its result first was not measured.
These savings apply to results that stream: a group-by over 150 million keys peaked at 13 to 18 GiB on every path, highest with `execute_stream()`.

These figures are about memory; whether a write may be repeated is the law of retry (`preferences-distributed-systems`, "Repeated messages"), and `preferences-workflow-orchestration-algebra`, `04-durable-workflows-and-ledger.md`, "Rules for the steps", applies it to a step that writes a table.
A reader opens the version of a table that the ledger names, not the newest (the same page).

## Versions move together

`preferred-stack`, `data.md`, "Versions move together", has the rule; particular to these engines:

- In Python, pylance 15.0.0 needs `datafusion>=55,<56`; with 56.0.0 the first query fails with "Incompatible DataFusion table provider major version". pylance does not declare this for a normal installation, so pin it yourself.
- In Rust, update `lance` and `datafusion` in one change. Lance's build needs `protoc`.
- LanceDB bundles its own Lance and DataFusion, so check its versions too.
