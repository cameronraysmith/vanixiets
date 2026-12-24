---
name: preferences-observability-engineering
description: >
  Observability engineering foundations for understanding system behavior
  through structured events, distributed traces, and service-level objectives.
  Covers the observability paradigm (structured events, high cardinality,
  high dimensionality, explorability), SLO-driven reliability, instrumentation
  principles, telemetry pipelines, sampling, and investigation. Load when designing instrumentation, adding telemetry,
  working with OpenTelemetry, structured events, tracing, metrics, analyzing
  production behavior, SLO definition, or alerting strategy.
---

# Observability engineering

The test of the telemetry is whether an operator can explain a state nobody foresaw without shipping new code.

## Rule names and notification state

A notified unit that evaluates clauses at two cadences keeps each cadence's last verdict separately, so a passing run of one cadence never resolves a failure posted by the other.
With one shared verdict, the next fast-cadence pass clears a slow-cadence breach that still stands.

An alert rule's metric names are read from a store that already holds the series, before the rule merges; a replay of the rule that returns nothing blocks the merge.
One series can carry different names at the exporter, at the collector and in the store (a store may append `_total` to an OTLP sum, for example), and a rule written from the exposition name matches nothing and stays silent.

## What to alert on

- Alert on a symptom users feel, through a service-level objective, and not on a presumed cause such as CPU, thread count or a slow dependency.
- Every alert gives the responder a way to investigate it.
- Alert on the burn rate of the error budget, before the budget is gone.
- Do not add an alert for each incident without removing any: alerts that nobody acts on teach people to ignore the rest.

## Service-level objectives

- Set the objective before writing the code, because it decides the architecture; one read off the running system only describes what was built.
- Give each critical user journey its own target rather than one target for all endpoints.
- Count good and bad events, not good and bad time windows.
  A window with one slow request in ten thousand would otherwise count the same as a full outage.
- State a latency indicator as a threshold on each request, not as a percentile over a window, which is a time window again.
- Use a sliding 30-day window, not a calendar month, whose reset removes the reason to protect a spent budget.
- When the budget is spent, stability work replaces feature work until it recovers.
- Extrapolate the failure proportion over the expected traffic, not the failure count over time: 25 failures in 50 requests at night means half of the daytime requests too.
- A baseline window predicts about four times its own length ahead without correction for seasonality: 6 hours of data for a 24-hour forecast, 1 hour for a 4-hour one.
- An alert that extrapolates only from the recent baseline is fast and can fire on ordinary traffic changes; one that also counts the budget already spent in the window is slower and more accurate.
- When several objectives burn at once, start from the one closest to the user and use the internal ones to locate the cause.

## Instrumentation

- The unit is one wide structured event per request and service: open it at entry, add every identifier, result and flag as it becomes known, emit it at exit or on error.
  With tracing, that event is the service's span.
- Err toward adding a field; a missing one costs a deployment and a wait for the problem to recur.
- Keep high-cardinality fields (user, request, build, tenant) on events and spans, never as metric labels, where each value creates a time series.
- Metrics are for known, low-cardinality indicators: rate, errors and duration at each service boundary, and utilization, saturation and errors for each significant resource.
- Record a process value that matters to a request, such as queue depth or pool use at that moment, as an attribute of its span; a standalone metric is for values outside any request.
- Put feature flag and experiment assignments on the span.
- An error event carries enough input, state and dependency responses to be understood without reproducing it.
- Work in this order: automatic instrumentation, then domain attributes on its spans, which gain the most for the least code, then sub-spans for expensive internal steps.
- Start with the services that hurt most, not with a small quiet one that has nothing to debug.
- Write the telemetry of a new code path with the code; an incident adds the depth that was missing, and adding it is the first action after finding the gap.
- Review asks whether a production failure of this code could be investigated from its telemetry alone; if not, the instrumentation is added before the merge.
- The team that owns the code instruments it; a platform team supplies the libraries, the pipeline and the backends.
- Use the OpenTelemetry semantic conventions for names, and keep our own names as constants in one shared place, because a later rename breaks every query, dashboard and alert.

Where telemetry belongs in the layers of a program: `preferences-architectural-patterns`.

## Pipeline, sampling and retention

- Instrument once against the OpenTelemetry API, export OTLP to a collector, and route to the backends there.
- Redact personal data in the pipeline, before telemetry leaves the network boundary.
- Reduce volume by sampling whole events, not by aggregating before storage: a kept event still has every field, an aggregate can never be taken apart.
- Keep or drop a trace as a whole, by a deterministic hash of the `trace_id` or a decision propagated from the root.
  Use tail-based sampling where errors and slow traces must be kept, and pay for it with a buffer.
- Every sampled event carries its `sample_rate` (10 for 1 in 10), and queries weight by it: a count is the sum of `sample_rate`, a sum is the sum of `x * sample_rate`, and an average is the second divided by the first.
- Keep queryable detail for at least the length of the objective's window, or a burn inside it cannot be investigated.
- An error stored both in its trace and in an error tracker is wanted duplication: the trace explains it, the tracker groups it and ties it to a release.
  Product analytics may keep its own transport.
- Record which signal goes through which pipeline to which backend, so that a signal without a home is found before an incident.

## Investigating

1. Compare the anomalous population with a baseline from a comparable period, to confirm that something changed.
2. Compare the distribution of every field between the two populations and take the field that differs most.
3. Filter on it and repeat, until the scope is small enough for a debugger or profiler.

Do not stop at the first field that correlates: a deployment at the same moment is not yet the cause.
Do not start from a guess or from dashboards, which show only what somebody predicted.

## Observability checks as first-class CCV regulators

Every artifact that emits telemetry has a check in its check set that verifies the path end to end in dev mode: emission, collection and transport, arrival, and the query that operations will really issue.
A check that the configuration parses, or that the SDK prints something, does not count.
The check set of an artifact without it is incomplete, in the sense of adequacy that `preferences-compositional-continuous-verification` defines.

The build-time observability-contract regulator pattern:

1. Bring up a local OpenTelemetry collector and trace store.
2. Drive synthetic traffic through the application.
3. Assert through the store's query API that the expected spans arrived, with their attributes and parent-child structure.

Run it under process-compose for an application, in an nspawn-based test for a service on NixOS, and in a full NixOS VM test where the module and the kernel matter.
The choice among them is in `preferences-nix-checks-architecture` §"Choosing among integration regulators" and its `references/process-compose-checks.md`.
`nix-flake-pr-cycle` Phase 1 audits that the check exists.

## Related skills

- `preferences-production-readiness`: what must hold before a merge, during a rollout and after an incident.
- `preferences-validation-assurance`: the evidence that tests give before deployment.
