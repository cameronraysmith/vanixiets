# Durable workflows with a ledger of built tables

Read this when a data pipeline is to run inside a Rust service instead of a separate orchestrator, or when someone proposes durable workflows as a replacement for one.

Nothing on this page has been run as a whole.
It is the algebra of this skill applied to other parts, and the first project that builds it should correct it.

## What an orchestrator does, in parts

An asset orchestrator such as Dagster does four things, and only the last is about running code:

| Part | In Build Systems à la Carte | In Dagster | In a Rust service |
|---|---|---|---|
| Which tables exist and what each is built from | the `Tasks` term | asset graph | a graph declared as data in the code |
| What was built, from which inputs | the trace store | materializations and data versions | a ledger table |
| Which tables are out of date | the rebuilder | staleness rules | a query over the graph and the ledger |
| Running the steps, with retries, across crashes | the scheduler's execution | executor | a durable workflow library |

A durable workflow library gives the fourth part.
It remembers how far a run has come, so a crash resumes rather than restarts.
It does not know what a table is, that one is built from another, or that an input has changed since.
Without the ledger, the only safe answer to "what must be rebuilt?" is "everything".

## The ledger

Write one row for every table version a step has built:

- the table and its partition, if it has one;
- the version of the table that was written, for Lance its dataset version, and a hash of its content;
- the contract the step realizes, as the version of the clause of the specification it was built to keep;
- the version of the step that wrote it, declared by hand or hashed from the step's own definition;
- the parameters, and the seed where the step draws random numbers;
- every input, with the version that was read and the content hash of that version;
- the workflow run, and when it finished.

The step's version must also cover the toolchain and the libraries the step runs with.
The hash of a built artifact, such as a Nix store path, does; beside a version declared by hand or hashed from the source, record the toolchain too.

The row, or a table beside it, also names the checks that passed on this table version and the data each of them used, so that independent evidence can be told from shared (`preferences-validation-assurance`, "Evidence for two parts together").
Which table versions a result came from, its lineage, follows from the recorded inputs, row by row, and needs no record of its own.

A table is out of date when it has no row, when the contract, the step's version, the recorded toolchain, a parameter or the seed has changed since, or when the content hash of an input's latest row differs from the one it read.
Take the hash over the rows, independent of their order, when the table is written; a hash of the data files or the manifest changes with compaction and brings back the first problem below.
A step whose result depends on the order of its input sorts it by a key first, or the order belongs to the key.
Where only the contract has changed, check the stored result against the new one first; if it passes, a new row records that, and nothing is built again.

This rule is safe only under the law of rebuild (L10 in `refinement-driven-development`, `references/the-laws.md`): a stored result may be used again when its key is complete.
The key here is everything the row records about what made the result, not the key by which a step recognizes its own write, and complete means that nothing outside it can move the result out of what the contract allows.
The law does not ask for a deterministic program.
A training step on a GPU need not give the same bits twice; where equal bits are too strict, the contract names the relation that takes their place, such as a tolerance on a stated measure, and nothing outside the key may move the result out of that relation.
Now and then, rebuild a result that the ledger calls current, from the recorded versions of its inputs, and compare it with the stored one under the contract's relation.
A difference means that the key lacks something or that the step breaks its contract.

Three choices in deciding what is out of date matter:

- **Compare with the ledger, not with the dataset.** A Lance dataset gains a version from compaction, from building an index and from any other commit, with the same rows in it. A rule that asks for the newest dataset version makes everything below it out of date after routine maintenance.
- **Use the step's version, not the service's.** With the service's version, every release rebuilds every table. A step whose version is a store path is therefore built as a package of its own.
- **Decide in order, while running.** Take the tables in topological order and decide each one only after its inputs have been brought up to date. A table below a stale one looks current until then. If the rebuilt input has the same content as before, the tables below it stay as they are; this is early cutoff. A list made before running can only say what might be rebuilt: every stale table and everything below it.

Source tables have no step that builds them.
Give each a ledger row when it is taken in, with its content hash, so that the same rule applies to them.

Read each input at the version the ledger row will name, not at "latest", or the row states something that did not happen.
That version must still exist, and cleaning up old versions deletes it.
Tag the versions that current ledger rows and unfinished runs name, before the clean-up runs.
Lance then refuses a clean-up that meets a tagged version; pass `error_if_tagged_old_versions=False` to keep the tagged ones and delete the rest.

## Rules for the steps

- **The graph is a value.** Declare tables and their inputs as data, so it can be listed, drawn and checked for cycles without running anything. Dependencies found only while running are the harder, dynamic case; keep them inside one step where possible.
- **Workflow code decides, activities act.** A durable workflow is replayed from its history, so its own code must be deterministic: no clock, randomness, or input and output. Those belong in activities.
- **An activity may run twice.** Give each step a key made of the table, the partition and the run, and let it recognize a version it has already written. Lance can carry such a key in `transaction_properties` when a dataset is written.
- **The table first, then the ledger.** They are two writes, and no transaction covers both; this order is safe because readers trust only versions that the ledger records. If the process stops between them, the new version stays invisible until the retry finds it by its key and writes the missing row. The other order would record a version that does not exist.
- **Not covered by these rules, and open:** two attempts of one step that overlap, and a clean-up that runs while a retry can still come. A version that no ledger row names yet has to survive as long as a retry can come; taking the newest row as the current one is wrong when attempts overlap; and the versions of the inputs have to be stored with the write itself. Until this design has been checked as `design-model-checking` describes, let one attempt at a time write a table.
- **Loading what was stored returns it.** The law `load ∘ store = id` from [03-fp-discipline-and-enforcement.md](03-fp-discipline-and-enforcement.md) holds here too. Test it on generated record batches, including empty ones, nulls and nested columns.

## Choosing

Prefer this arrangement when the service is written in Rust, the pipeline is part of it, and the graph is small enough to read.

Keep an asset orchestrator where the project already uses one; what it brings ready-made is a web interface over the graph, backfills over many partitions, schedules and sensors.

A step in Python or on a rented machine fits either arrangement.
It is an activity that reads its inputs at given versions, writes one table version and returns that version.

`preferred-stack` lists the preferred libraries by role.
`preferences-distributed-systems` covers idempotence and retries in general.
