---
name: preferences-schema-versioning
description: Rules for database migrations and the code generated from them, covering which file is the authority (for a table's shape its Arrow schema, or the script that creates a table only one program uses; the migration files for the steps), the order of safe steps, what may be destroyed, how a table in Turso or in Lance is changed, and the check on old rows. As documented alternatives it has PostgreSQL with Atlas and sqlc, SQLMesh, and migrations that must also run on DuckDB. Load when planning or writing schema migrations, or generating query code from a schema.
---

# Schema versioning

Changed event types are in `preferences-event-sourcing`, "Changing event types".

## Two authorities

- **What a table looks like**, its columns, their types and which may be empty: the table's one Arrow schema.
  `preferences-data-modeling` says how it comes about.
- **How a stored table gets there**, the steps, their order and how existing rows are carried over: the migration files.
  They are also the authority for what exists only in the database, such as indexes.

Where only one program reads and writes a table, the script that creates it takes the Arrow schema's place (`preferences-data-modeling`).

A change of the domain begins in the specification, one that touches only the storage in the table's schema; the migration that brings the stored table to it comes last.
A check applies all migrations to an empty database and compares the resulting tables with the Arrow schemas of those that have one.
Another applies the newest migration to old rows, one for each alternative and each missing value, and reads them with the new code.
This check passes when each row has the meaning it had, or the one that the new specification names for it, and the operations that are kept give the same before and after (`refinement-driven-development`, "Stored data", check 4).
Types generated from the migrations are derived, and are checked against the Arrow schema like every other row type.
The Arrow schema, the migration and the queries that need it go into one commit.

## Migration steps

- **Keep the old shape only where something you do not change in the same step reads it or holds data in it.**
  Otherwise change everything in one migration and keep nothing old; for facts that cannot be computed again, see the step that destroys data below.
- Where the old shape has to stay for a while, take these steps in this order, each deployed before the next:
  1. add the new column, nullable;
  2. write both columns;
  3. fill in the old rows;
  4. move the readers;
  5. stop writing the old column;
  6. add `NOT NULL` and other constraints;
  7. remove the old column.

  A reader that moves before the old rows are filled in reads `NULL` there, and may store it back.
- **Before a step that destroys data** (dropping a column or table, narrowing a type), ask whether the facts in it could be computed again.
  Those that could not are kept, even when no program reads them any more, unless a duty to delete goes before: carry them over to a place that holds them unchanged, and check them there.
  The step itself comes only after no deployed version uses the old shape, and after a backup whose restore has been tried.
  A down migration brings back the column, not its values.
- **A migration that has been applied anywhere else is never edited**; write another one.
- In PostgreSQL, on a table in use, create and drop indexes with `CONCURRENTLY`, outside a transaction.
  When that fails it leaves an invalid index, which has to be dropped before the next attempt.
- In PostgreSQL, set a `lock_timeout` for `ALTER TABLE` on a table in use, because a statement that waits for its lock blocks every query behind it.

## Changing a table in Turso or in Lance

The cases below were tried on Turso 0.9.0-pre.10, on small files with foreign keys on.
Each ran in one transaction, and a script that failed took back everything before it.

- **Run the scripts as one list, new ones at the end.**
  `PRAGMA user_version` holds how many have run; all that are missing run in one transaction together with the new number, and a program that is older than the file refuses it.
- **A table of facts that cannot be computed again changes by adding:** a column that may be empty, or one with a default, which old rows then get.
  A `NOT NULL` column without a default is refused, and so is a column whose `CHECK` the default breaks.
- **Renaming a column or a table and dropping a column work in place.**
  An index and a `CHECK` follow a renamed column, and a reference from another table follows a renamed table; an index on a column is dropped before the column.
- **Another `CHECK` needs a copy:** make the new table, copy the rows, drop the old table, rename the new one and make its indexes again, in one transaction.
  An old row that breaks the new `CHECK` refuses the copy and leaves the old table untouched.
  Copy together with a table every table whose rows refer to it, because `DROP TABLE` is refused while such rows exist, also with foreign keys deferred or switched off inside the transaction.
- **Test a change on a file as the last release wrote it:** open it with the new program, and compare what each row means with what it meant.
  A test on an empty file shows nothing about old rows; this is the second check under "Two authorities".
- **A table that can be computed again is made anew under a new name and not changed.**
  That is the way for a Lance table: the ledger names table and version, and readers open only that (`preferences-workflow-orchestration-algebra`, `04-durable-workflows-and-ledger.md`).

Not tried:

- any of this on a large file;
- a copy that changes a primary or foreign key, which should go the same way;
- a power cut during such a change;
- a file that one release of Turso wrote, opened by the next;
- whether triggers have to be made again on a copied table; and
- in Lance adding, renaming or dropping a column, adding rows, or two versions of one table in use.

## Atlas

This is the way for PostgreSQL, a documented alternative (`preferred-stack`).
Atlas checks and applies the migrations, and sqlc generates from the same directory, so that no second copy of the DDL exists.

```bash
atlas migrate new add_role --dir file://migrations      # then write the SQL
atlas migrate hash --dir file://migrations              # record the edited file in atlas.sum
atlas migrate lint --dir file://migrations --dev-url "$SCRATCH_URL" --latest 1
atlas migrate apply --dir file://migrations --url "$DATABASE_URL" --dry-run
atlas migrate apply --dir file://migrations --url "$DATABASE_URL"
```

- `--dev-url` names an empty scratch database in which Atlas creates and drops objects; never give it one that is in use.
- Read the output of the dry run before applying to a database that matters.
- Run `hash` only for a migration you have just written.
  A checksum error about an older file means that an applied migration was changed: find out why instead of hashing it away.
- `lint` ends with an error on a destructive change; make it a required check.
  `--latest 1` looks at the newest migration only; in CI use `--git-base main`, which covers every migration of the branch.
  In the official build it needs an Atlas Pro login; the community build in nixpkgs ran it without one (1.4.0).
- A migration with `CONCURRENTLY` begins with `-- atlas:txmode none` and an empty line, or it fails inside the transaction.
- `atlas migrate diff` plans from a desired schema.
  With `src` set to the migration directory itself, it compares the directory with itself and always reports that nothing has changed.

## sqlc

This too is the way for PostgreSQL, a documented alternative.

```yaml
version: "2"
plugins:
  - name: py
    wasm:
      url: https://downloads.sqlc.dev/plugin/sqlc-gen-python_1.3.0.wasm
      sha256: fbedae96b5ecae2380a70fb5b925fd4bff58a6cfb1f3140375d098fbab7b3a3c
sql:
  - engine: postgresql
    schema: migrations
    queries: queries
    codegen:
      - plugin: py
        out: src/generated
        options:
          package: db
          emit_pydantic_models: true
          emit_async_querier: true
```

- The generated code is committed, and `sqlc diff` as a check fails when it no longer matches.
- The generated functions raise or return the language's own error; wrap them where the workflow needs a `Result`.

## SQLMesh, in projects that use it

SQLMesh does not read the migration directory: its models are `SELECT` statements, and it creates their tables itself.
So `sqlmesh plan` does not test a migration.

```sql
MODEL (
  name analytics.daily_user_activity,
  kind INCREMENTAL_BY_TIME_RANGE (time_column event_date, lookback 2),
  dialect postgres,
  grain (user_id, event_date),
  audits (
    UNIQUE_COMBINATION_OF_COLUMNS(columns := (user_id, event_date)),
    NOT_NULL(columns := (user_id, event_date))
  )
);

SELECT user_id, created_at::date AS event_date, count(*) AS event_count
FROM raw.events
WHERE created_at BETWEEN @start_dt AND @end_dt
GROUP BY user_id, created_at::date
```

- An incremental model filters its source by the time range; without the `WHERE`, every run reads all of it.
- `UNIQUE_VALUES` tests each column by itself and fails on a grain of two columns.

## Migrations that also run on DuckDB

Only for a project that needs it: PostgreSQL and DuckDB are both documented alternatives, and a project on PostgreSQL does not give up its features for this.
Run every migration on both databases in a test, because translation with sqlglot does not remove these limits (DuckDB 2.0.1, sqlglot 30.8.0):

| Not in DuckDB | Instead |
|---|---|
| `CITEXT`, `CREATE DOMAIN` | `VARCHAR` with a `CHECK` in `CREATE TABLE` |
| Range types, `EXCLUDE` | A start and an end column; the rule against overlaps has to be enforced elsewhere |
| `GENERATED ... AS IDENTITY` | A UUID, or a sequence |
| Foreign keys with `ON DELETE CASCADE` or `SET NULL` | Delete explicitly |
| `ALTER TABLE ... ADD CONSTRAINT` for `CHECK` and foreign keys | Declare them in `CREATE TABLE` |
| Partial indexes | A full index |
| `JSONB` as written | sqlglot turns it into `JSON` |

`sqlglot.transpile` returns a list; run every statement in it, not only the first.
