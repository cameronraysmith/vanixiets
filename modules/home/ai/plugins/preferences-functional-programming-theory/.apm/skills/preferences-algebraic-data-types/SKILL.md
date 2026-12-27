---
name: preferences-algebraic-data-types
description: Choices for algebraic data types across languages and databases, covering which primitives get a wrapper type, how alternatives are written and stored, and the constraints and unions that look strict but let invalid values through. Load when designing sum types or discriminated unions, or when storing them in a SQL table, as in SQLite or in the documented alternatives PostgreSQL and DuckDB.
---

# Algebraic data types

`preferences-domain-modeling` has the use of these types for aggregates, states and workflows; this skill has the choices in writing and storing them.

## Where the types come from

Domain types with alternatives are written by hand in each language, straight from the specification (`spec-anchored-architecture`).
They are not generated from a table or from a schema language such as LinkML, because those cannot carry alternatives whose handling a compiler checks for completeness.
Table schemas have one Arrow authority each, which `preferences-data-modeling` describes; sqlc generates the row types of tables, not the domain types.

Commands, events and refusals are three separate sum types.
An event may tell of a failure that did happen, such as `PaymentFailed`; a refused command, such as one for goods that are not in stock, is an error that `decide` returns, and no event.

## Which primitives get a type of their own

- Ids that must not be mixed: `UserId`, `OrderId`.
- Validated strings: an email address, a URL.
- Quantities with a unit or a range: meters, dollars, a percentage.
- Tokens and secrets: an API key, a password hash. Give their type a printed form that hides the value.

Types depend on each other without a cycle: primitives, value objects, entities, aggregates, workflows.
Break a cycle between two aggregates by referring to one of them by id.

## Languages

- **Python**: name the tag with `Field(discriminator="type")`.
  Without it, Pydantic tries every variant, and without tags it can pick the wrong one: `{"value": "x", "typo": 3}` becomes the first model that has a `value`.
  By default Pydantic also drops unknown fields silently; set `extra="forbid"` where a surplus field means a mistake.
- **TypeScript**: a `switch` that misses a case is an error only where the function has to return a value.
  Elsewhere end it with `default: value satisfies never`.
- **Go**: an interface with a marker method does not make the compiler check a type switch for completeness.
  Let its `default` case return an error, and use a linter for the check.
- **Rust**: a `_` arm switches the check off for every variant added later, so write the variants out where a new one needs a decision.

## Storing alternatives

### A closed set of values

| Choice | When | Limits |
|---|---|---|
| PostgreSQL `ENUM` | The set is fixed and known | `ADD VALUE` works, but the new value cannot be used before its transaction commits; a value can be renamed but not removed |
| `VARCHAR NOT NULL` with `CHECK (x IN (...))` | The set may change, or DuckDB runs the same migrations | Without `NOT NULL`, NULL passes the check |

DuckDB has `CREATE TYPE ... AS ENUM` too, but no `ALTER TYPE ... ADD VALUE`.
PostgreSQL's `CREATE DOMAIN` serves for a constrained primitive; DuckDB has none, so repeat the `CHECK` on the column there.

Adding a value is not harmless for others: a reader that knows only the old values fails on it, so the readers are updated before the first row or message with it is written.
A value that is no longer wanted stays in the type until no row holds it, and new code stops writing it.
`preferences-schema-versioning` has migrations.

### Alternatives with fields of their own

Store a column for the alternative, and either nullable columns for the fields or one JSON column.
Constrain each alternative, and test the stored form as `refinement-driven-development`, "Stored data", describes.

**A `CHECK` accepts a row when its condition is NULL.**
`status <> 'confirmed' OR jsonb_typeof(metadata->'confirmation_date') = 'string'` therefore accepts a confirmed row without any date, because the type of a missing key is NULL.
End the condition with `IS TRUE`:

```sql
-- PostgreSQL
CHECK ((status <> 'confirmed'
        OR jsonb_typeof(metadata->'confirmation_date') = 'string') IS TRUE)

-- DuckDB, whose type is JSON and not JSONB, and which has no ? operator
CHECK ((status <> 'confirmed'
        OR json_type(metadata, '$.confirmation_date') = 'VARCHAR') IS TRUE)

-- SQLite and D1, where json_type answers in other words
CHECK ((status <> 'confirmed'
        OR json_type(metadata, '$.confirmation_date') = 'text') IS TRUE)
```

- PostgreSQL's `metadata ? 'key'` asks only whether the key is there: `{"key": null}` passes.
- A check for the keys an alternative needs does not forbid the keys of another one.
  With nullable columns, write one constraint over the tag and all the fields, with a branch for each alternative, also for one that has no field:

  ```sql
  CHECK ((   (method = 'cash'     AND card_token IS NULL     AND account_number IS NULL)
          OR (method = 'card'     AND card_token IS NOT NULL AND account_number IS NULL)
          OR (method = 'transfer' AND card_token IS NULL     AND account_number IS NOT NULL)
         ) IS TRUE)
  ```
