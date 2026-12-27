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
- the workflow run, the number it claimed, and when it finished.

A claim is a record of its own, made before the row: the run, its number, and the version of each input ("A run's writes, in order").

The step's version must also cover the toolchain and the libraries the step runs with.
The hash of a built artifact, such as a Nix store path, does; beside a version declared by hand or hashed from the source, record the toolchain too.

The row, or a table beside it, also names the checks that passed on this table version and the data each of them used, so that independent evidence can be told from shared (`preferences-validation-assurance`, "Evidence for two parts together").
Which table versions a result came from, its lineage, follows from the recorded inputs, row by row, and needs no record of its own.

A table is out of date when it has no row, or when the contract, the step's version, the recorded toolchain, a parameter or the seed has changed since.
It is also out of date when the content hash of an input's current row differs from the one it read.
Take the hash over the rows, independent of their order, when the table is written; a hash of the data files or the manifest changes with compaction and brings back the first problem below.
A step whose result depends on the order of its input sorts it by a key first, or the order belongs to the key.
Where only the contract has changed, the stored result may already satisfy the new one.
A run may then take over the stored version instead of building one, under the two conditions in "A run's writes, in order"; a run that fails either builds the table.

Using a table that is not out of date is safe only under the law of rebuild (L10 in `refinement-driven-development`, `references/the-laws.md`): a stored result may be used again when its key is complete.
Here the key is everything the row records about what made the result, not the key by which a step recognizes its own write.
Complete means that nothing outside the key can move the result out of what the contract allows.
The law does not ask for a deterministic program.
A training step on a GPU need not give the same bits twice.
Where equal bits are too strict, the contract names the relation that takes their place, such as a tolerance on a stated measure, and nothing outside the key may move the result out of that relation.
Now and then, rebuild a result that the ledger calls current, from the recorded versions of its inputs, and compare it with the stored one under the contract's relation.
A difference means that the key lacks something or that the step breaks its contract.

Three choices in deciding what is out of date matter:

- **Compare with the ledger, not with the dataset.** A Lance dataset gains a version from compaction, from building an index and from any other commit, with the same rows in it. A rule that asks for the newest dataset version makes everything below it out of date after routine maintenance.
- **Use the step's version, not the service's.** With the service's version, every release rebuilds every table. A step whose version is a store path is therefore built as a package of its own.
- **Decide in order, while running.** Take the tables in topological order and decide each one only after its inputs have been brought up to date. A table below a stale one looks current until then. If the rebuilt input has the same content as before, the tables below it stay as they are; this is early cutoff. A list made before running can only say what might be rebuilt: every stale table and everything below it.

Source tables have no step that builds them.
Give each a ledger row when it is taken in, with its content hash, so that the same rule applies to them.

Read each input at the version the run's claim names, not at "latest", or the row states something that did not happen.
That version must still exist, and cleaning up old versions deletes it.
Choose the versions to delete by rules 6 and 7 of "A run's writes, in order".
Give Lance exactly these, in the `versions` argument of `cleanup_old_versions`, because a clean-up by age, or of everything but the tagged versions, can meet a version that was written after the look.
With that argument Lance never removes the newest version (read in the source of Lance 16.0.0-beta.11, not tried).

## Rules for the steps

- **The graph is a value.** Declare tables and their inputs as data, so it can be listed, drawn and checked for cycles without running anything. Dependencies found only while running are the harder, dynamic case; keep them inside one step where possible.
- **Workflow code decides, activities act.** A durable workflow is replayed from its history, so its own code must be deterministic: no clock, randomness, or input and output. Those belong in activities.
- **An activity may run twice.** Give each step a key made of the table, the partition and the run, and let it recognize a version it has already written. Lance can carry such a key in `transaction_properties` when a dataset is written.
- **Claim, write the table, then record.** Table and ledger are two stores, and no transaction covers both. Readers trust only versions that the ledger records, so a version written just before a crash stays invisible until the retry finds it by its key and writes the missing row. "A run's writes, in order" below has the whole order and what it rests on.
- **Loading what was stored returns it.** The law `load ∘ store = id` from [03-fp-discipline-and-enforcement.md](03-fp-discipline-and-enforcement.md) holds here too. Test it on generated record batches, including empty ones, nulls and nested columns.

## A run's writes, in order

The rules below were checked as a design, as `design-model-checking` describes, within the bounds named after them; they are not built yet.

1. **A run first claims its place, in one transaction of the ledger:** the next number, and with it the version of the input that is current at that moment.
2. **The input's version is read inside that transaction,** not a moment before.
3. **Every attempt of the run reads the input at the version the claim names,** never "latest".
4. **The ledger takes one row for each run and refuses a second;** an attempt that is refused is done, and its version is never read.
5. **The current version of a table is the one in the row with the highest claimed number,** not the table's highest version.
6. **A clean-up of the table spares every version that a row names, and every version whose run has no row yet.**
7. **A clean-up spares every version that an open claim names.**
   For an input that is the version the claim read, so its clean-up reads the claims of the tables made from it; for the table itself it is a stored version that a run takes over.

With all seven, in every order tried:

- readers never see rows made from an older input than rows the ledger has named before;
- a row names the input its version was made from;
- a version that the ledger names is there; and
- each run gets its row in the end, as long as every attempt goes on while it can and a crashed one is started again.

A clean-up may look in the ledger and delete later.
Take one rule away and one of these breaks.
Writing the table and then the row without a claim, for instance, lets readers go back to older rows without any crash.
One order that does this: one run reads its input and stalls, the input moves on, a second run writes and gets its row, and the first writes after it.

Two things may be added to the seven, each under its own conditions.

- **A clean-up may spare less where readers always want the current rows.**
  It then spares only the version the current row names and every version whose run has no row yet.
  Then only the version of the current row is certain to be there; that of an older row may be gone.
  A reader who looks up the current row and opens it a moment later can find that version gone; he looks up the current row again, and gets rows in the end.
  Where anybody may still name an older version, for instance to repeat a result, rule 6 holds as written.
- **A run may take over a stored version instead of building one,** when only the contract has changed and the stored version passes the new check.
  Its claim names that version, and the ledger refuses the claim unless two things hold in the same transaction.
  The input that the version was made from is still the current one, and the row that names the version is still the current row.
  A run whose claim is refused claims in the ordinary way and builds the table.
  Without the first condition older rows come back: the input moves on, another run gets its row, and the new row wins by its higher number.
  Without the second, where the clean-up spares less, the version may already be chosen for deletion, and the new row names something that is gone.

- **Bounds:** one table whose rows each run replaces; every order tried for two runs with three attempts in all (up to two crashes, or an input that moves on up to twice).
  Every order was also tried for two runs with two attempts each, and for three runs with one attempt each (one crash, one move of the input).
  That each run gets its row in the end was tried for less: two runs with three attempts and one crash, and three runs with one attempt each and no crash.
  The clean-up that spares less was tried in the same bounds with one reader who reads once, and that this reader gets rows in the end for three attempts without a crash.
  A run that takes over a stored version was tried together with the clean-up that spares less, which deletes more than rule 6.
  It was tried for three runs with one attempt each, one of them such a run, with up to one crash or an input that moves on up to twice.
  That such a run gets its row in the end was tried without a crash and with one move of the input.
- **Assumed:** a clean-up never takes a table's newest version, which is how Lance's clean-up of named versions behaves.
- **Not yet tested on the real stores:**
  - that the ledger does one transaction at a time and refuses a second row for a run;
  - that number and input version are claimed in one transaction, for which the ledger holds each input's current version, so an input from outside is entered there first; and
  - that a table's version carries its run's key and is found again by it.
- **Not covered:**
  - a write that adds to the newest version instead of replacing the rows;
  - two attempts at once of a run that takes over a stored version, and the check against the new contract itself, which is taken as passed before the claim;
  - a reader who comes back later for a version he once read, under the clean-up that spares less: keep that version by rule 6 as written, or by a tag;
  - several partitions;
  - a power cut that loses what a store had confirmed;
  - a run that is given up for ever, which keeps its version from being cleaned until somebody closes it; and
  - two runs on the same input with different programs, such as an old process still at work after a release, where the later claim wins, also with the old program.

## Choosing

Prefer this arrangement when the service is written in Rust, the pipeline is part of it, and the graph is small enough to read.

Keep an asset orchestrator where the project already uses one; what it brings ready-made is a web interface over the graph, backfills over many partitions, schedules and sensors.

A step in Python or on a rented machine fits either arrangement.
It is an activity that reads its inputs at given versions, writes one table version and returns that version.

`preferred-stack` lists the preferred libraries by role.
`preferences-distributed-systems` covers idempotence and retries in general.
