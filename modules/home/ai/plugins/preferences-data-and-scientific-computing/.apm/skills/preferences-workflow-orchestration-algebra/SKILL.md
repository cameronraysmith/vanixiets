---
name: preferences-workflow-orchestration-algebra
description: >
  Data pipelines read as build systems, through the lens of Build Systems à la Carte: durable
  workflows in Rust plus a ledger of built tables for new work in a Rust service, the orchestrator
  Dagster as a documented alternative, Flyte beside it, and the functional-programming and CCV
  discipline for the gaps an orchestrator does not enforce itself. Scoped to data-pipeline
  orchestration, not agent/subagent workflow DAGs. Load when running a data pipeline inside a Rust
  service, deciding what must be rebuilt, choosing between a ledger and an orchestrator or between
  orchestrators, writing a lawful IO manager, reasoning about static-vs-dynamic dependencies, or
  mapping, checking or typing existing Dagster or Flyte pipelines.
---

# Workflow orchestration algebra

A data pipeline is a build system: tables are its targets, and steps are its rules.
*Build Systems à la Carte* (Mokhov, Mitchell, Peyton Jones) splits such a system into a description of what depends on what, and an interpreter that runs the description against a store.
Keep the two apart, and it can be said precisely when caching is correct and what is left for you to guarantee.

## Where to start

| Situation | Read |
|---|---|
| New work in a service written in Rust, or durable workflows proposed in place of an orchestrator | [04-durable-workflows-and-ledger.md](04-durable-workflows-and-ledger.md) |
| Writing or auditing an IO manager; checks and tests for a pipeline; merging partitions | [03-fp-discipline-and-enforcement.md](03-fp-discipline-and-enforcement.md) |
| Choosing an orchestrator, or working on Dagster or Flyte | This page |

Dagster is the example here because its parts match the algebra most closely, not because it is the default.
For its commands and current API, use Dagster's documentation, or `dagster-expert` from the `dagster-io/skills` marketplace, which is installed separately and is not one of these skills.

## Which orchestrator

| | Airflow, with operators | Flyte 2 | Dagster |
|---|---|---|---|
| A node is | an operator with an effect | a typed function | a named, stored table or file (an asset) |
| An edge is | an order | a value passed at run time | a declared dependency between names |
| Graph known before the run | the order only | no; it grows while Python runs | yes, between assets |
| Types at the boundary | none | checked when a value crosses | optional, checked while running |
| Knows what is out of date | no | no; it caches single calls | yes, as a status |

New work in a Rust service takes the ledger of [04-durable-workflows-and-ledger.md](04-durable-workflows-and-ledger.md); an orchestrator is for a project that already has one, and among them:

- **Dagster** where the result is a set of tables that must stay consistent with each other: lineage, partitions, staleness.
- **Flyte 2** where the work is computing whose shape depends on intermediate values, and the inputs and outputs of a step are typed values.
- **Airflow** where a project already has it.
  Its assets can start one pipeline when another has updated a named table, but Airflow does not look at the data, so what is out of date is yours to record.

Flyte 2 is not Flyte 1: `@workflow`, `@dynamic`, `conditional`, `map_task` and `LaunchPlan` are gone.
A workflow is an `async` task, declared with `@env.task` on a `TaskEnvironment`, that awaits other tasks; `flyte.map` fans out, and `flyte.new_condition` waits for a signal from outside.

- Its cache is off by default.
  With `cache="auto"`, the version is a hash of the function's own source: **a change in a helper that the function calls does not invalidate the cache.**
  Use an explicit version (`Cache("override", version_override=...)`) or a policy of your own where that matters.
- Called directly, outside a run, a task is a plain Python function, and its types are not checked; test the types with `flyte.run`.

## Description and interpreter

Almost every part of Dagster belongs to one side, and mixing up the sides causes most of the confusion.
*Tight* means that the structure is there.
*Almost* means that it holds only under a condition that Dagster does not check, and that condition is your work.

| Dagster | In the algebra | Fit | What you must add |
|---|---|---|---|
| Asset graph | the `Tasks` term, a free diagram over the dependencies | tight | |
| Static assets against `DynamicOut` and dynamic partitions | `Applicative` against `Monad` | tight | |
| Partitions and partition mappings | a family of values indexed by the partition key | tight | For a sparse product, only the valid combinations, not the full product |
| Materialization, `code_version`, `DataVersion` | the trace of a build | tight as a record | That the versions say what you mean, and that something acts on them; see below |
| IO manager | the store's side of the interpreter | almost | `load ∘ store = id`, and an address that depends on asset and partition only |
| Resources | a reader of context | almost, a guideline | Pure steps that reach effects only through a resource |
| Asset checks | a predicate on a stored value | almost | A type that carries the result; the check runs only after the table is written |
| Sensors, schedules, automation conditions | outside: they decide when, not what | | |
| Ops and graphs | morphisms in a free monoidal category | tight | They are the layer under assets; write assets |

Never present an *almost* as *tight*: the missing condition is the useful part.

## Static and dynamic dependencies

- **The graph between assets is static**, and it should stay so: only then can it be sorted, drawn and checked before anything runs.
- Dynamic structure exists in two places only: steps inside an asset (`DynamicOut` with `.map` and `.collect`), and partition keys added at run time (`DynamicPartitionsDefinition`).
  Neither adds an edge between assets.
- Between the two stands `Selective`: all candidate dependencies are visible in advance, and only some are used.
  `@multi_asset(can_subset=True)` and partition mappings work this way.
  It comes from the authors' later paper, not from the 2018 one.
- Assets that a factory builds from configuration are still a static graph.
  Combining the results of several factories must be associative and have a neutral element; `03-fp-discipline-and-enforcement.md` tests that.

## What Dagster does not do by itself

Tested with Dagster 1.13.

- **It does not skip what is up to date.**
  `code_version` and `DataVersion` yield a staleness status; a materialization still runs every selected asset.
- **`AutomationCondition.eager()` runs downstream assets after every new materialization upstream**, even if the data version is the same.
  To stop there, keep the guards of `eager()` and replace only its trigger: `AutomationCondition.eager().replace("any_deps_updated", AutomationCondition.any_deps_match(AutomationCondition.data_version_changed()))`.
- **The default data version is not a hash of the content.**
  It is derived from the code version and the versions of the inputs, and without a `code_version` it is new at every run.
  To stop an update that changes nothing, return the hash of the content: `MaterializeResult(data_version=DataVersion(...))`.
  With an IO manager, use `Output(value, data_version=...)`.
- **A misspelled name in `deps=` is not an error**; a misspelled parameter is.
  `deps=["nowhere"]` becomes an external asset, and `dagster definitions validate` passes.
  Compare the list of external assets with the one you expect.
- **Types between assets are not compared when the definitions load.**
  An `int` that feeds a `str` parameter fails only in the run, and an output without annotation is not checked at all.
- **A blocking check with severity `ERROR` stops the assets after it only in the same run, and the faulty table is already stored.**
  A later run reads that table. With automation, add `& AutomationCondition.all_deps_blocking_checks_passed()`.
  Keep the version before it, and let readers outside Dagster read a version that has passed.

`AutomationCondition`s combine with `&`, `|` and `~` as sets of partitions to request, so the Boolean laws hold for their result, not for the written expression.

## Related skills

- `preferences-theoretical-foundations`, its internal-language reference, for free structures and interpreters
- `preferences-compositional-continuous-verification` for checks that together cover a system
- `preferences-python-development` for the Python tools and handing over Arrow data
- `preferences-data-modeling` for schemas and table formats
