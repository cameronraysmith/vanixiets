# Functional-programming discipline and enforcement

The Dagster asset boundary is strong in identity and weak in data, so the lawfulness that the categorical reading of *01-dagster-categorical-mapping.md* assumes is a proof obligation you discharge in your own code rather than a property the framework checks.

## The discipline gap: identity is typed, data is not

The asset graph is a static relation between `AssetKey`s, and that identity is enforced: a dependency edge is an `AssetKey`-to-`AssetKey` arrow known before any run, matched by parameter name or `deps=`, and the framework refuses to resolve a graph with a dangling key.
This is the strength that makes the free-diagram mapping of *01-dagster-categorical-mapping.md* tight.

The data crossing that boundary is a different matter.
Dagster type enforcement is opt-in, runtime, and per-step: `_type_check_output` runs `do_type_check` against an output's `DagsterType` only when one is present, and an unannotated output defaults to `Any`, which type-checks trivially.
There is no framework-enforced static contract that an upstream output type is a subtype of the downstream input type across the graph.
The transport itself is untyped by signature: `IOManager.handle_output(self, context: OutputContext, obj: Any) -> None` stores an `Any`, and `IOManager.load_input(self, context: InputContext) -> Any` returns an `Any`.

This is exactly where the categorical reading hands you a *proof obligation* rather than a guarantee.
*01-dagster-categorical-mapping.md* rates the IO manager as *almost* a store algebra, lawful only when materialization is a pure function of `(AssetKey, PartitionKey)` and the round trip is identity, because Dagster does not enforce either condition.
The three *almost* mappings of that file — IO manager (lawful only if you make it so), resources (a gestural reader monad), asset checks (a runtime refinement contract, not a static type) — name precisely the places where the structure exists only if you impose it.
This file is the enforceable discipline that closes those gaps: the rule set that turns *almost* into *lawful*, the toolchain that makes each rule checkable, and the worked lawful IO manager that discharges the central obligation.
It does not restate the categorical mapping rationale (*01-dagster-categorical-mapping.md*) or the Airflow-to-Flyte-to-Dagster orchestrator spectrum (*02-asset-vs-task-spectrum.md*); it builds on both.

## The verification backbone: CCV closure operator

The discipline is enforceable only because each rule is paired with an automated regulator, and the regulators compose into a single deterministic command.
This is the compositional continuous verification (CCV) stance, summarized here and developed fully in `preferences-compositional-continuous-verification`.

The load-bearing primitive is the *operating-envelope-plus-regulator pair*.
An operating envelope is the declared set of conditions under which an artifact is committed to behaving correctly, made first-class as a structured artifact rather than assertions buried in test code, and it declares the coverage bins the regulators must saturate.
A regulator is an automated process that samples the artifact's actual behavior and compares it against the envelope; per the Conant–Ashby theorem (every good regulator must contain a model of the system it regulates) that model must be explicit.
The closure operator is abstractly one deterministic command that evaluates every regulator over the whole repository graph against pinned, content-addressed inputs, whose deterministic pass or fail operationalizes the question "is the system approximately correct?".
The load-bearing properties are single-command, deterministic, pinned-inputs, and all-regulators, not nix specifically.
Its canonical realization and the fleet default is `nix flake check` against a pinned `flake.lock`; in a non-nix repository the same abstraction is realized as the project's single deterministic check command (for example `just check` or `make test`) against its pinned lockfile (for example `uv.lock`).

Approximate is precise, not vague: Rice's theorem and Ashby's law of requisite variety make perfect coverage structurally impossible, so the target is that the gap between intended and exercised behavior is visible, bounded, and decreasing.
The pairs compose into one closure operator through a four-property hierarchy, each property strictly stronger than the last.
*Existence* means at least one regulator of a given kind is present.
*Traceability* (breadth) means every artifact requiring regulation has at least one regulator targeting it, so the relation `regulates ⊆ Checks × Artifacts` is surjective onto artifacts-requiring-regulation; untraced code is structurally invisible.
*Adequacy* (depth) means the regulators in each traceability fiber jointly saturate the envelope's declared bins.
*Integrity* (vacuity-detection) means the regulator actually fails when its target is broken, verified by mutation testing: a deliberately broken mutant must kill the regulator.
The chain is that integrity is meaningless without adequacy, adequacy is meaningless without traceability, and traceability is meaningless without existence.
A fourth meta-regulator, the exemption audit, enumerates legitimate exemptions and fails on stale or unowned entries — the first three being traceability, adequacy, and integrity, with existence a baseline property rather than a standalone meta-check.
The meta-regulators for traceability, adequacy, integrity, and the exemption audit are themselves derivations in `checks.<system>` participating in the same parallel evaluation.

The sharpest form is the *no-leak principle*: for every artifact the regulator ships in the same commit, for every incident the coverage-model update is part of the same resolution, and for every check the demonstration that it can fail is part of its construction.
The planning unit is therefore the artifact-plus-regulator pair, never the artifact alone, so estimation must include regulator wiring.
The agent-side habit that operationalizes this is to enumerate `.#checks` and audit coverage rather than count checks:

```bash
nix eval --json ".#checks.$(nix eval --impure --raw --expr 'builtins.currentSystem')" \
  --apply builtins.attrNames | jaq -r '.[]'
```

The question is never "how many checks does this repo have?" but "does this set cover everything relevant, or are unchecked components leaking?".

For an orchestrator this maps directly.
Each Dagster asset, job, sensor, and schedule is an artifact needing an envelope — asset checks, freshness policies, type and partition contracts, expected-materialization invariants — and a regulator — `@asset_check` definitions, `dagster definitions validate`, op unit tests, integration runs — all composed under the repository's single `nix flake check` closure operator.

## The enforceable rule set

Dagster supplies asset and op graphs, run orchestration, schedules and sensors, asset checks, and a config and resource system, but it enforces none of the rules below by itself.
Each rule names a discipline the orchestrator does not impose and the regulator that discharges it.

| Rule | Discipline | Verification mechanism |
|---|---|---|
| 1. Domain vocabulary at boundaries | asset I/O and op signatures use `NewType`/Pydantic models, or for bulk data an Arrow stream checked against a pinned schema, never bare `str`/`float`/`dict` | basedpyright strict (static); `@beartype` and the schema check on boundary functions (runtime) |
| 2. Parse, do not validate | external data (sources, configs, upstream materializations) becomes a validated domain type via a smart constructor returning `Result` at the asset entry; no downstream re-checking | basedpyright (the type witnesses validity); Pydantic/`@beartype` at the edge; property test that the constructor rejects out-of-envelope input |
| 3. Pipeline state as a discriminated union | multi-stage lineage is state types with `Stage_n -> Result[Stage_{n+1}, Error]`, not bool flags or `Optional` fields; illegal transitions do not typecheck | basedpyright exhaustive `match`; example test that the unrepresentable transition has no constructor |
| 4. Failures as typed values | op/asset logic threads `Result[T, E]` composed by `bind`/`map_error` (the async track uses the `effect.async_result` builder, not method chaining); exceptions reserved for panics; errors classified domain vs infrastructure vs panic | basedpyright on the `Result` type; `@beartype`; classification maps to span-event labels |
| 5. Effects explicit and isolated | resources are passed as explicit dependencies (functional DI); the pure transformation core imports no I/O or telemetry; spans wrap only the pipeline entry | basedpyright effect-in-return-type signatures; architectural review of domain-layer imports; integration test swapping a production interpreter for an in-memory one |
| 6. Algebraic laws of combine/fold/merge | aggregations, partitioned and incremental merges, and replay satisfy associativity and identity (monoid) and the fold-reconstruction laws | Hypothesis property test over the monoid/fold laws; mutation test that a broken `evolve` is killed |
| 7. Every definition has an envelope and a regulator (traceability) | no asset/job/sensor/schedule ships without an asset check, freshness policy, or type contract and a flake check exercising it; a discovered-but-unchecked definition is a leak wired in the same commit | CCV traceability meta-regulator plus the enumerate-and-audit habit on `.#checks`; `dagster definitions validate` as a structural regulator |
| 8. Declared bins are saturated (adequacy) | asset checks cover the declared model (nullability, range, freshness, row-count and schema contracts, and observability-interaction: expected materializations emit expected events and spans) | CCV adequacy meta-regulator; asset-check coverage enumeration |
| 9. Each regulator fails on regression (integrity) | asset checks and op tests are non-vacuous; a drifted threshold, weakened assertion, or always-true freshness policy must be killed | CCV integrity meta-regulator via mutation testing; per-check mutation-kill rate as a measured property |
| 10. Exemptions are owned and current | any skipped asset/op/check is enumerated with an owner and an unexpired timestamp | CCV exemption-audit derivation, failing on stale or unowned entries |
| 11. One deterministic command against pinned inputs | all Dagster validation, op/asset tests, property tests, and integration runs are derivations in `checks.<system>` | the closure operator itself; local pass under pinned `flake.lock` equals CI pass |
| 12. Regulator wiring is part of the planning unit | when an asset's behavior changes its check is added or strengthened in the same commit; decomposition estimates the artifact-plus-regulator pair | process rule, audited by the traceability meta-regulator failing the closure operator when a changed artifact's regulator is absent |

Rules 1 through 6 are the local FP discipline; rules 7 through 12 are the CCV apparatus those local rules compose into.
The discipline is wasted unless it reduces to one command, and the command is hollow unless the local rules give it something true to check.

## The toolchain

Four layers close four distinct gaps; each rule above cites the layer that discharges it.

*basedpyright (strict static)* enforces that every public function and class carries annotations and that the program type-checks under strict mode.
It is the compile-time guard that makes "illegal states unrepresentable" checkable: discriminated unions narrow under `match`, `Literal` discriminants and `NewType` brands distinguish semantic domains, and `frozen` immutability holds.
It cannot see runtime boundaries where deserialized or untyped external data arrives.

*beartype (runtime)* enforces the annotated signatures at call time exactly at the boundaries basedpyright cannot reach — data crossing process, serialization, and network edges.
Stack `@beartype` outermost so it checks the unwrapped signature, and initialize OpenTelemetry before beartype's import hooks to avoid instrumentation conflicts.

*Expression (dbrattli/Expression)* supplies explicit-effect, railway-oriented composition: `Result[T, E]` with constructors `Ok` and `Error`, plus `Option[T]`; the async track is the `effect.async_result` builder (a generator/`yield`-form effect over an async function), not a method-chained value.
The surface used here is `from expression import Result, Ok, Error`, the methods `.map`, `.bind`, `.map_error`, `.is_ok()`, `.is_error()`, and `pipe(value, f, ...)`.
Errors are values, so the failure track is type-visible and composable: workflows compose via `bind` (dependent, short-circuiting) and `map_error` (widening to a unified error).
Pattern matching follows the library's own tagged-union form, `case Result(tag="ok", ok=value)` and `case Result(tag="error", error=err)`.

*Pydantic and frozen dataclasses* provide smart constructors and immutability — a private constructor plus a public `create(raw) -> Result[T, Error]` that validates once, so downstream code never re-checks.
Hypothesis provides property-based law testing through `@given`, `strategies as st`, `st.builds`, and `st.from_type`, asserting both sides of a law equal across thousands of generated, shrinking inputs.

## Centerpiece: a lawful IO manager

The IO manager is the one component *01-dagster-categorical-mapping.md* rates *almost* a store algebra and the one you must write yourself, so it is where the categorical reading earns its keep.
This worked example is Lance-flavored but generalizes to any content-addressed store: substitute the Lance dataset write and scan for any pure put and get against an address.
It carries Arrow record batches and never builds a Python object per row; `preferences-python-development` says what that would cost, in `03-arrow-zero-copy-boundary.md`.
The pinned schema is on the schema side of the *lowering-path bifurcation* (defined in full by `preferences-data-modeling`): take it from the table's one schema authority, whichever the project has chosen.

### The law, stated precisely

Two coherence conditions turn the IO-manager-as-store-algebra mapping from *almost* into lawful.

The first is *round-trip identity*: `load_input(handle_output(x)) == x` for every table `x` with the asset's pinned schema, where equality means the same Arrow schema and the same content.
The schema half covers names, types, order and nullability, so a silent coercion fails it; the content half compares the values in row order.
How the rows are divided into batches is not part of the value, because a store may divide them differently.
The law is claimed one schema at a time, because a store need not keep every Arrow type: Lance returned a `string_view` column as `string`, and refused a `list_view` one.

The second is *address determinism*: the storage address is a pure function of `(AssetKey, PartitionKey)` alone, `address: (AssetKey, PartitionKey | None) -> StorageURI`, independent of wall-clock time, run id, or environment.
Determinism plus injectivity (distinct keys map to distinct addresses) is what makes materialization a function of the key, which is the precise condition under which Dagster's caching and `DataVersion` early-cutoff become correct in the Build Systems à la Carte sense.

Together these make the IO manager a lawful algebra interpreting the free asset diagram into store effects.

### The implementation

The contrast that matters is a boundary checked against a pinned schema versus `Any`-typed transport.

```python
# WRONG: Any in, Any out — the round-trip law is unstatable and unchecked.
class LanceIOManagerUntyped(dg.IOManager):
    def handle_output(self, context: dg.OutputContext, obj) -> None:
        write_lance(self._uri(context.asset_key), obj)  # obj: Any

    def load_input(self, context: dg.InputContext):
        return read_lance(self._uri(context.asset_key))  # -> Any
```

```python
# CORRECT: Arrow streams checked against a pinned schema; address a pure function.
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

Both directions stream, so memory is bounded by the batches and not by the table, and a reader can be consumed only once.
The type `pa.RecordBatchReader` does not name the columns, so basedpyright cannot check them; `require_schema` does, before anything is written and before anything is handed on.
`address` is relative to the base location and computed purely from identity: it escapes each part of the key, so a `/` inside a part cannot make two keys meet.
The escape character is `~` because Lance decodes percent-escapes in a URL: with `%`, the keys `["a/key=b"]` and `["a", "b"]` met at one place under `s3://` and `file://`, though not under a plain path.
`asset_partition_key` is the partition of the asset being stored or loaded; `partition_key` is that of the run, which differs when a partition mapping reads, for example, the previous day.
This manager loads one partition per input: when an input spans several, as when a weekly asset reads a daily one, `asset_partition_key` raises an error.
A manager for such assets reads each of `context.asset_partition_keys` and returns their batches as one stream.
`overwrite` replaces the content of one key and partition, and Lance keeps the earlier version.
`@beartype` sits outermost on each method per the decorator-stacking rule.

### The property test

The two laws are Hypothesis properties, over generated tables with the pinned schema, divided into batches of varying size, and over generated keys.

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

`build_output_context` and `build_input_context` are Dagster's test-context builders, and the temporary directory keeps the round trip hermetic.
Building tables from Python rows and reading them whole is right here, because they are a few rows long.
`Table.equals` ignores how rows are divided into batches and treats NaN as unequal to itself, which is why the generator leaves NaN out.
The round-trip test is the executable form of the coherence condition for this one schema; write one for each schema an asset uses.
The address test shows injectivity by reading the key back, since two keys with one address could not both be recovered.
Comparing the addresses of two independently generated keys would prove little: such a test passed for an address that only joined the parts with `/`, because two different keys that meet are almost never drawn together.
The example ran with Dagster 1.13.35, pylance 15.0.0 and pyarrow 27.0.0, in these tests and in runs with and without partitions, and the addresses were also tried under `file://` and against a local S3 emulator.

### The runtime regulator

An `@asset_check` watches the schema half of the law on live materializations.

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

`AssetCheckResult` carries `passed: bool`, `severity: AssetCheckSeverity` (`WARN` or `ERROR`), `metadata`, and `description`; `blocking=True` with `ERROR` severity stops downstream assets when the check fails.
It reads only the schema, so it costs the same for a table of any size.
It says nothing about content: the stream that was written is gone by then, so that half rests on the property test.

To close the CCV loop, wire the property tests and `dagster definitions validate` into the closure operator — the one deterministic command that evaluates every regulator against pinned inputs.
The canonical realization wraps them as derivations under `checks.<system>` so `nix flake check` evaluates them against the pinned `flake.lock`; in a non-nix consumer (for example a `uv` + `just`-only repository with no `flake.nix`) the same wiring is the project's single deterministic check command against its pinned `uv.lock`.
The asset check becomes the runtime regulator inside a Dagster run, and the build-time regulator runs inside the closure operator; both ship in the same commit as `LanceIOManager` per the no-leak principle, and the traceability meta-regulator fails the closure operator if the IO manager changes without its regulator.

## Auditing a real IO manager against the law

The worked `LanceIOManager` is the right answer; auditing a real one is the more common task, and the rubric below converts the law into checkable obligations against an existing implementation.

| Constraint | What to check | Pass condition |
|---|---|---|
| Address purity and injectivity | `address` reads only `(AssetKey, PartitionKey)`; no run id, wall-clock time, or mutable state | a pure function whose output is determined by the key, injective so distinct keys or partitions yield distinct addresses |
| Round-trip identity `load ∘ store = id` | one canonical transport on both sides; no silent type coercion on load | `load` returns a table with the same schema and the same content as the stored one |
| Typed boundary | the `obj` parameter and the load return annotate a type, not `Any` | for bulk data an Arrow stream checked against a pinned schema, for small values a domain model, both under `@beartype` |
| Thin store algebra | `handle_output`/`load_input` read and write only | no business logic embedded in the transport |
| Partition fibering | the address includes the partition; append vs merge vs overwrite is stated | partition appears in the address and the write semantics are declared, not implicit |
| Parse-don't-validate plus schema | external bytes are checked once, the schema is enforced, and the regulators ship together | an asserted, pinned schema on load, or a smart constructor for a small value, and the property test plus `@asset_check` plus closure-operator wiring in the same commit |

When an audit fails a row, the canonical remediation is a short patch-list: type the boundary; pick one canonical transport and pin or assert its schema; extract a pure injective `address()` reading only the key and partition; reconcile any reported metadata with the real write address; declare the partition semantics; parse-don't-validate on load; and ship the property test, the `@asset_check`, and the closure-operator wiring in the same commit.

Three generic anti-patterns recur and each fails a specific row.
An Arrow-in / pandas-out transport mismatch fails the round trip by type, because `load` does not return what `store` was given.
A run id mixed into the address fails address purity, because the same key resolves to a different location across runs.
A separator-collision from naive path-flattening — joining a multi-segment `AssetKey` and a partition with a shared delimiter — fails injectivity, because two distinct keys can flatten to one address.

### File and directory-payload variant

The centerpiece is a *value* store: a table written to and read from a Lance dataset as Arrow streams.
A file or directory-payload IO manager is different — a `UPathIOManager`-style manager whose materialized artifact is a path or directory, not an in-memory value — and the law specializes accordingly.
State `load ∘ store = id` over filesystem *contents* via content-hash or manifest equality (for example a `blake3` manifest over the materialized tree), not a value round trip, because there is no in-memory value to compare and the artifact is the bytes on disk.
A polymorphic load return — path versus URI versus handle, selected by an input mode — must be a discriminated sum returning branded types (a `Literal`-discriminated union of `NewType` brands), never unsafe dispatch on the downstream input's type annotation, so the consumed mode is type-visible and exhaustively matchable rather than inferred from a coercion target.

## Monoid and fold laws for incremental and partitioned re-materialization

Backfills, out-of-order partition fills, and incremental merges are correct only when the combining operation is a monoid and replay is a fold, because associativity and identity are the algebraic licence for re-grouping work without changing the result.

The fold-reconstruction laws are `fold(evolve, s0, []) == s0`, `fold(evolve, s0, [e]) == evolve(s0, e)`, and `fold(evolve, s0, es1 ++ es2) == fold(evolve, fold(evolve, s0, es1), es2)`.
The third is the fold-over-concatenation law, which holds exactly when the underlying combine is associative, and it is what licenses checkpointing and incremental reconstruction: a partition processed now and a partition processed later compose to the same materialization as processing them together.
When the partition-merge operation is additionally a commutative monoid, out-of-order fills produce the same result as in-order fills, which is the algebraic justification for a backfill that lands partitions in arbitrary order.
This is the same fold/replay law family that `preferences-event-sourcing` uses for state reconstruction; the partition-merge here is the orchestrator instance of the event-fold there.

A Hypothesis sketch asserts the monoid laws over the merge directly; `merge`, `EMPTY`, and `PartitionMerge` stand for the project's actual partition-merge operation, its identity element, and its carrier type, so this block is a template rather than copy-pasteable code.

```python
from hypothesis import given, strategies as st

partials = st.builds(PartitionMerge, ...)  # st.builds over the merge's carrier type


@given(partials, partials, partials)
def test_merge_associative(a, b, c) -> None:
    assert merge(merge(a, b), c) == merge(a, merge(b, c))


@given(partials)
def test_merge_identity(a) -> None:
    assert merge(EMPTY, a) == a and merge(a, EMPTY) == a


@given(partials, partials)
def test_merge_commutative(a, b) -> None:
    assert merge(a, b) == merge(b, a)  # licenses out-of-order partition fills
```

A passing associativity and identity pair is rule 6's regulator; an integrity mutation that breaks `merge`'s associativity must be killed by this test.
See `preferences-algebraic-laws` for the full law catalogue and the parametricity argument that some of these laws are guaranteed by the signature and need no test.

The same rule-6 monoid obligation governs the asset-factory response named in *01-dagster-categorical-mapping.md* entry 1.
When a project ships a factory framework that builds definitions and combines them across factories, that combine is a monoid: the identity is the empty response, and the combine concatenates the contributed asset, check, and job definitions.
A factory framework therefore owes the same Hypothesis associativity and identity property tests as `merge` above, over the response carrier rather than the partition-merge carrier; the construction being effectful and cached does not exempt the combine from its laws.

## Cross-references

- `preferences-domain-modeling` — smart constructors as the initial algebra, parse-don't-validate, making illegal states unrepresentable, and the Decider as the pure algebraic core.
- `preferences-railway-oriented-programming` — `Result`/`Ok`/`Error` composition by `bind`/`map_error`, the failure track, and domain-vs-infrastructure-vs-panic error classification.
- `preferences-algebraic-laws` — the law catalogue (semigroup, monoid, functor, applicative, monad, fold) and property-based verification with Hypothesis.
- `preferences-python-development` — the basedpyright/beartype/Expression toolchain, decorator-stacking order, and telemetry-at-boundaries discipline.
- `preferences-compositional-continuous-verification` — the operating-envelope-plus-regulator pair, the existence/traceability/adequacy/integrity hierarchy, the no-leak principle, and the `.#checks` enumerate-and-audit habit.
- `preferences-event-sourcing` — the fold/replay reconstruction laws that license incremental and partitioned re-materialization.
- `preferences-data-modeling` — the schema-factored side of the lowering-path bifurcation: the one schema authority each table has, chosen per project, that an IO manager binds to or is checked against.
- *01-dagster-categorical-mapping.md* — the categorical mapping whose *almost* gaps this file closes.
- *02-asset-vs-task-spectrum.md* — the orchestrator spectrum this discipline applies within.
