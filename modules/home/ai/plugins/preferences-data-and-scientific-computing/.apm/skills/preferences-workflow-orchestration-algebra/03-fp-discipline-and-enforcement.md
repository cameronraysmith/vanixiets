# Laws, checks and the IO manager

Dagster checks the names of assets and very little about the data between them: `handle_output` receives `Any`, and `load_input` returns `Any`.
Its caching and staleness are correct only if the rules on this page hold, and it enforces none of them.

## Rules for a pipeline

1. **Types at the boundary.**
   Small values are domain types, not `str`, `float` or `dict`; bulk data is an Arrow stream checked against a pinned schema.
2. **Parse at the entrance.**
   Data from outside is checked once, where it enters, and becomes a type that says so.
3. **The stages of a pipeline are different types**, not one record with flags or optional fields.
4. **Expected failures are values**, with domain errors apart from infrastructure errors (`preferences-railway-oriented-programming`); exceptions inside the steps are for defects.
   Only the asset function itself turns an error into an exception, because Dagster counts a returned error as success: raise for an infrastructure failure that should be retried, and `dg.Failure(..., allow_retries=False)` for one that should not.
5. **The computing is pure.**
   It imports no I/O and no telemetry, and resources are passed in, so that a test can replace them.
6. **Whatever is combined obeys its laws**; see "Merging partitions" below.
7. **Every asset, job, sensor and schedule has a check** that ships in the same commit; one found without a check is a gap to close, not a known state.
8. **The checks cover what the asset promises**: schema, missing values, ranges, row counts, freshness, and that an expected materialization happened.
9. **Each check has been seen to fail** on a fault planted on purpose, and again when the check changes.
10. **Exemptions have an owner and an end date**, and an expired one fails.
11. **One command runs everything against pinned inputs**: definitions, property tests and integration runs.
    In a Nix repository that is `nix flake check`; elsewhere it is, for example, `just check` or `make test` with the lock file.
12. **A change in what an asset does adds or strengthens its check in the same commit**, and estimates include that work.

`preferences-compositional-continuous-verification` has the reasons for rules 7 to 12.
The types are checked by basedpyright in strict mode, and at run time by `@beartype`, outermost, on functions at the boundary.

## The law of an IO manager

- **Loading returns what was stored**: the same Arrow schema, with names, types, order and nullability, and the same values in the same order.
  How rows are divided into batches is not part of the value.
- **The address depends only on the asset key and the partition key**, and different keys have different addresses.
  No run id, time or environment goes into it.

The first law is claimed for one schema at a time, because a store need not keep every Arrow type: Lance 15 returns `string_view` as `string`, and refuses `list_view`.

```python
# Shows two things: Arrow streams checked against a pinned schema, and an address that is a pure function.
from collections.abc import Mapping
from typing import NewType
from urllib.parse import quote

import dagster as dg
import lance
import pyarrow as pa
from beartype import beartype

StorageURI = NewType("StorageURI", str)

FEATURES = pa.schema([
    pa.field("name", pa.string(), nullable=False),
    pa.field("value", pa.float64()),
])


def escape(part: str) -> str:
    return quote(part, safe="").replace("~", "%7E").replace("%", "~")


@beartype
def address(key: dg.AssetKey, partition: str | None) -> StorageURI:
    parts = [f"key={escape(part)}" for part in key.path]
    if partition is not None:
        parts.append(f"partition={escape(partition)}")
    return StorageURI("/".join(parts))


@beartype
def require_schema(expected: pa.Schema, actual: pa.Schema) -> None:
    if not actual.equals(expected):
        raise TypeError(f"expected schema:\n{expected}\ngot:\n{actual}")


class LanceIOManager(dg.IOManager):
    @beartype
    def __init__(self, base_uri: str, schemas: Mapping[dg.AssetKey, pa.Schema]) -> None:
        self._base_uri = base_uri
        self._schemas = schemas

    def _uri(self, context: dg.InputContext | dg.OutputContext) -> str:
        partition = context.asset_partition_key if context.has_asset_partitions else None
        return f"{self._base_uri}/{address(context.asset_key, partition)}"

    @beartype
    def handle_output(self, context: dg.OutputContext, obj: pa.RecordBatchReader) -> None:
        require_schema(self._schemas[context.asset_key], obj.schema)
        lance.write_dataset(obj, self._uri(context), mode="overwrite")

    @beartype
    def load_input(self, context: dg.InputContext) -> pa.RecordBatchReader:
        reader = lance.dataset(self._uri(context)).scanner().to_reader()
        require_schema(self._schemas[context.asset_key], reader.schema)
        return reader
```

- Both directions stream, so memory is bounded by the batches.
  A reader can be consumed only once.
- The schema is checked before anything is written and before anything is handed on, because the type `RecordBatchReader` does not name the columns.
- `FEATURES` is written out here only for the example: take the pinned schema from the table's one authority (`preferences-data-modeling`).
- `escape` uses `~`, because Lance decodes percent escapes in a URL: with `%`, the keys `["a/key=b"]` and `["a", "b"]` met at one place under `s3://` and `file://`.
- **`asset_partition_key` is the partition of the asset**; `partition_key` is that of the run, which differs when a partition mapping reads, for example, the previous day.
- This manager loads one partition for each input.
  When a weekly asset reads a daily one, `asset_partition_key` raises an error; such a manager reads each of `context.asset_partition_keys` and returns their batches as one stream.
- `overwrite` replaces the content of one key and partition.
  Lance keeps the earlier version until a clean-up removes it, so tag a version that must survive.
  In a store without versions, write to a new place and switch over only when the write is complete.
  This manager keeps neither the law of retry nor a ledger: a repeated write replaces what is there, and a reader gets the newest version; [04-durable-workflows-and-ledger.md](04-durable-workflows-and-ledger.md), "Rules for the steps", has the rules for both.
- How much memory a write takes depends on how the result is handed over: `preferences-data-modeling`, `references/datafusion-polars-lance.md`, "Writing results into Lance".

### Testing the laws

```python
from tempfile import TemporaryDirectory
from urllib.parse import unquote

from hypothesis import given, settings, strategies as st

KEY = dg.AssetKey(["features"])
rows = st.lists(
    st.fixed_dictionaries({"name": st.text(), "value": st.none() | st.floats(allow_nan=False)}),
    max_size=8,
)
tables = rows.map(lambda r: pa.Table.from_pylist(r, schema=FEATURES))


@settings(deadline=None)
@given(tables, st.integers(min_value=1, max_value=4))
def test_round_trip_identity(x: pa.Table, batch_size: int) -> None:
    """load_input ∘ handle_output == id: the same schema and the same content."""
    with TemporaryDirectory() as base:
        mgr = LanceIOManager(base, {KEY: FEATURES})
        mgr.handle_output(dg.build_output_context(asset_key=KEY), x.to_reader(batch_size))
        loaded = mgr.load_input(dg.build_input_context(asset_key=KEY)).read_all()
    assert loaded.schema.equals(x.schema)
    assert loaded.equals(x)


def parse(uri: str) -> tuple[dg.AssetKey, str | None]:
    names = [name.split("=", 1) for name in uri.split("/")]
    key = [unquote(value.replace("~", "%")) for kind, value in names if kind == "key"]
    partition = [unquote(value.replace("~", "%")) for kind, value in names if kind == "partition"]
    return dg.AssetKey(key), partition[0] if partition else None


parts = st.text("a/=%~", max_size=4) | st.text()
keys = st.lists(parts, min_size=1, max_size=4).map(dg.AssetKey)


@given(keys, st.none() | parts)
def test_address_can_be_read_back(key: dg.AssetKey, partition: str | None) -> None:
    uri = address(key, partition)
    assert parse(uri) == (key, partition)
    assert unquote(uri) == uri  # nothing left for a store to decode
```

- `Table.equals` ignores batches and treats NaN as unequal to itself, which is why the generator leaves NaN out.
- Write one round-trip test for each schema.
- The address test reads the key back.
  Comparing the addresses of two random keys would prove little, because keys that collide are almost never drawn together; such a test passed for an address that only joined the parts with `/`.

### Watching it in operation

```python
BASE_URI = "/data/catalog"  # the base location the deployed manager was given


@dg.asset_check(asset=KEY, blocking=True)
def features_keep_their_schema() -> dg.AssetCheckResult:
    stored = lance.dataset(f"{BASE_URI}/{address(KEY, None)}").schema
    return dg.AssetCheckResult(
        passed=stored.equals(FEATURES),
        severity=dg.AssetCheckSeverity.ERROR,
        description="the stored table has the pinned schema",
    )
```

It reads only the schema, so it costs the same for a table of any size, and it says nothing about the content.
The code above ran with Dagster 1.13.35, pylance 15.0.0 and pyarrow 27.0.0.

## Auditing an existing IO manager

| Look at | It passes when | Usual fault |
|---|---|---|
| Address | It is computed from asset and partition only, and can be read back | A run id in the path; key parts joined with a separator that they may contain |
| Round trip | One transport on both sides, no conversion on loading | Arrow in, pandas out |
| Boundary | The parameter and the return value have a type, and the schema is asserted | `Any` |
| Content of the methods | Reading and writing only | Business logic in the transport |
| Partitions | The partition is in the address, and append, merge or overwrite is stated | Unstated |
| Metadata | The reported location is the one that was written | A second computation of the path |
| Tests | A round-trip test for each schema, the address test and the asset check exist, run in the one command of rule 11, and change in the same commit as the manager | None, or only an example with one table |

Before changing the address of a manager in use, plan how existing data reaches the new place, because the old tables are otherwise no longer found.
Keep them until the new ones have been compared.

### Files and directories

Where the asset is a file or a directory, as with a `UPathIOManager`, compare content hashes, for example a manifest of `blake3` hashes over the tree.
If loading can return a path, a URI or an open handle, make that a tagged union chosen by a setting, and do not infer it from the type annotation of the reading asset.

## Merging partitions

A backfill may fill partitions in any order, and an incremental run adds to an earlier result.
Both are correct only under laws, so test them with generated values (`executable-specification-testing`):

- **Associative, with a neutral element**: work may be regrouped, and an empty partition changes nothing.
- **Commutative as well**: partitions may arrive in any order.
- **A fold over two parts equals the fold over the whole**: a run may continue from a checkpoint, which is the law of change below for data that is only added. Where the two parts are folded apart and then merged, it is the law of parts, stated in `preferences-theoretical-foundations`, rules 3 and 4.
- **Repeating a partition replaces it and does not add it again**, because runs are retried. That covers a repeat that follows at once; a late one, after newer data has replaced the partition, is refused by its key, as the law of retry demands (`preferences-distributed-systems`, "Repeated messages").

```python
@given(partials, partials, partials)
def test_merge_associative(a, b, c) -> None:
    assert merge(merge(a, b), c) == merge(a, merge(b, c))
```

Sums of floats are not associative in the last digits, so their order shows: compare them with a tolerance, or add integers or fixed-point decimals.
Then break `merge` on purpose once, and see the test fail.
The same laws apply to combining the definitions that several asset factories return.

These laws cover data that is only added.
In general, an update may stand for the full computation when it gives the same result, which is the law of change (L7 in `refinement-driven-development`, `references/the-laws.md`): `f (x + Δ) = f x + f_Δ (x, Δ)`, where `Δ` is the change to the input and `f_Δ` computes the change to the result.
Recompute by default, and update only where recomputing is too slow.
A change that alters or removes rows needs values that can be subtracted: counts and sums can, with removed rows counted as negative, while a minimum or a maximum cannot unless more than the result is kept. A maximum per sensor and day is an example: when the day's highest reading is removed, the new maximum is found only among the day's other readings.
Test the update against the full computation on generated changes, removals included.
