---
name: preferences-production-readiness
description: >
  Production readiness and observability-driven development practices for
  deploying, operating, and learning from production systems. Covers
  production readiness checklists, observability-driven development (ODD),
  progressive delivery, CI/CD pipeline observability, incident learning
  closure, and the feedback topology from alerting through SLO revision.
  Load when deploying to production, defining health checks, designing
  progressive delivery, conducting post-incident review, instrumenting
  CI/CD pipelines, or defining production readiness criteria.
---

# Production readiness

A system is ready for production when its operators can answer "what is happening and why?" from its own telemetry, without shipping new code.
How to instrument, define objectives and write alerts is in `preferences-observability-engineering`; this skill says what must hold before a merge, during a rollout and after an incident.

## Before a merge

No pull request is submitted or accepted without a concrete answer, from the system's telemetry, to "How will I know if this change is working as intended?"
A change that alters behavior without the instrumentation that shows it is incomplete, like a change without tests.

Four questions every engineer must answer after deployment:

1. Is the code doing what you expected it to do?
2. How does it compare to the previous version?
3. Are users actively using the code?
4. Are any abnormal conditions emerging?

If the instrumentation in a pull request cannot answer these four questions, the pull request is not ready to merge.

## Changing a running system

The same question governs a remediation during or after an incident, and a configuration change such as a limit, a quota or a timeout.

- Name the observed failure first, and find its cause before adding a guard; a guard against a failure nobody observed is a second unverified change, with costs of its own.
- Before the change ships, put in place the measurement that will show whether it worked, and take its baseline.
- Change one thing at a time, and judge each change against that baseline.
- Revert a change that does not show the improvement, or that worsens another measured signal.
- A guard against a rare event names the event that will exercise it, and is judged when that event occurs or by a deliberate test of it.

For example, when orphaned build sandboxes fill a build host's disk, a job that removes them addresses that failure; limits added before the failure is understood address nothing observed, and a limit nobody measured can slow an unrelated check severalfold.

## Health checks and alerts

- Keep liveness, readiness and startup apart.
  Liveness never checks a dependency, or a database outage restarts the whole fleet; readiness does check them, and only takes the instance out of traffic.
- Reserve the error level for what needs a person; a cache miss or a retried request is not an error.
- Each alert has a runbook that starts the investigation, corrected after an incident in which it did not help.
- Review every page that woke somebody, and remove or downgrade it if there was nothing to do.

## Progressive delivery

- Separate deployment from release: ship behind a feature flag, expose it to a subset of users, answer the four questions, widen, and repeat until the release is complete.
- Telemetry decides each promotion or rollback, by comparing the new population with the old one; elapsed time without complaints does not.
- Whoever merged the change watches it deploy and is the one paged for the next thirty to sixty minutes.
- Record the flag state and user cohort on the telemetry, because combinations of flags cannot all be tested beforehand.
- A release flag has an expiry: once the feature is fully released, remove the flag and its branch.
  Kill switches and degradation toggles are long-lived and follow a policy of their own.
- A degraded mode, such as an open circuit breaker or a fallback response, emits an event with the same fields as a normal request; otherwise nobody notices it before it closes again.

## CI/CD pipeline observability

- Treat the pipeline as a production system: one build is one trace from the push through tests and publication to deployment, with commit, worker, step and suite as attributes.
- Measure the cache hit rate by cache layer and by worker, and record what caused each invalidation; otherwise slow builds cannot be told from cache faults.

Signals particular to Nix pipelines are in `preferences-nix-ci-cd-integration` §"Pipeline observability".

## After an incident

- Every incident produces at least one concrete improvement to the system's observability or operation: a signal, a better alert, a test, or a change that removes the failure mode.
- Aim it at the gap that cost the most: a test where one could have caught the failure, instrumentation where the failure could not be foreseen, often both.
- Do not answer each outage with a runbook, a dashboard and an alert for that one failure.
  The next failure is usually a new one, so improve the general telemetry: wider events, better coverage, stronger queries.
- Grade severity by the effect on users: a noisy failover nobody felt is minor, a silent corruption of a few users' data is major.
- The review looks for causes in design, tooling and process, not for a culprit, and no person stays the only one who can resolve a kind of failure.

## Continuous validation

The CI/CD/CV shorthand: continuous integration validates correctness against a specification, and continuous delivery validates the mechanics of deployment.
Continuous validation, the shorthand's third term, keeps checking the running system against its operating envelope, for example by fault injection and by watching its objectives.

- An injected fault also tests the alerting: if nothing notices it, the alerting is what needs work.
- Revise the objectives as use and expectations change, because every faster loop is calibrated on them.

"Continuous validation" here has the narrow Rosenthal–Jones runtime sense.
The wider discipline over construction, integration and runtime is Compositional Continuous Verification (CCV), in `preferences-compositional-continuous-verification`.
Do not write the bare "CV" outside the CI/CD/CV shorthand.

## Related skills

- `preferences-validation-assurance`: test severity and the evidence available before deployment.
- `preferences-change-management`: who authorizes a deployment, and under which conditions.
- `preferences-web-application-deployment`: the mechanics of the deployment platform.
