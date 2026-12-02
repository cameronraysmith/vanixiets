## Why

The dev-loop view answers four questions about separate stages: CI queue wait, formation-to-land, deploys per host and evaluation cost. It cannot follow one change from its first build to the hosts that run it. Three facts are missing from the dev-loop history: which pull requests were in each batch and when each entered and left the merge queue, the commit each deploy ran, and the alerts that fired after a deploy. Without them it cannot show lead time, the stage where changes wait longest, or change failure rate. The audit of 2026-12-02 measured that land-to-deploy (minutes to 7.5 h) dominates the PR queue (p50 under 6 min) and the merge queue (about 18 s). Today that can be inferred only by matching closures, which gives negative lead times.

## What Changes

**The view's name**
- From: the Perses view `fleet/devloop`, "Dev loop".
- To: `fleet/change-flow`, "Change flow". The old address `/projects/fleet/dashboards/devloop` answers with a permanent redirect to the new one for 90 days, and the redirect is then removed.
- Reason: a reader asks about a change and how it flows. "devloop" names the operator's loop, not anything a reader can measure.
- Impact: bookmarks keep working during the redirect window. Links inside Perses use the new name. The open `converge-fleet-to-main-by-pull` task 6.5 linked its view from "Dev loop's Deploys panel"; this commit renames that target to the change-flow view's deploys panel.

**Panels that follow a change from first build to running host**
- A table of recent changes, one row per landed pull request: first CI build, enqueue, batch, batch formed, landed commit, first deploy per host, and the time the last converging host took the change.
- Throughput per day: pull requests landed, batches, landed commits, and deploys per host counting only closure changes.
- Lead time per day (p50 and p90): first CI build to landed (from when CI first built the pull request, which can be up to 83 minutes after its opening), enqueue to landed, landed to first deploy per host, and landed to every converging host.
- Queue wait per day: CI queue wait against the 1 h objective (kept), merge-queue wait from enqueue to batch, and formation-to-land (kept).
- Batch sizes: members at formation (mean and max per day) and pull requests per landing.
- Failure and retry: CI failure ratio per lane without cancelled builds, failing checks (table), nixbot reruns, re-enqueued pull requests, dequeues by reason, bisected batches, rejections, attributed deploys whose commit no landing announced, change failure rate, and time to restore.
- Evaluation cost (kept, merged into one panel group).

**Three new collections**
- `devloop.mq_event`: gitea-mq's `enqueued PR` line, which it writes today and to which a local patch adds the pull request's head commit, plus two lines the patch adds, `pr batched` and `pr dequeued` (with its reason and batch), the latter written after the save that removes the entry, including for members held back by an open dependency. Read by a second journald receiver on magnetite. The head commit is how a pull request's builds are found, since nixbot leaves some of them without the pull request's number.
- `devloop.deploy_record.commit`: the column exists but is always empty. It is filled by the convergence and hold lines of `converge-fleet-to-main-by-pull`. A deploy is attributed to the commit of a convergence line on the host, or of a hold on the host whose closure is the same store path as a later activation on that same host, before the hold expires or is released. Deploys with neither are shown as unattributed.
- `devloop.alert_event`: one row per alert-instance transition (fired or resolved). The evaluator appends it to a file on magnetite, and magnetite's agent collector ships the file.

**Regulators**
- `vmTests.x86_64-linux.perses-greptimedb` writes a fixture covering every panel, and checks each query against the values it expects from that fixture, not only that rows come back.
- A new `vmTests.x86_64-linux.devloop-ingest-flow` (medium), built from the devloop-ingest container, carries the ingest cases for mq_event and alert_event and the flow queries against named expected rows. devloop-ingest itself already measures 266 s of its 300 s medium limit.
- `devloop-reconcile` gains C9 (mq_event against the journal, row for row) and C10 (alert_event against the transition file); their mutant legs run in the enormous `devloop-ingest-reconcile`.

## Capabilities

### New Capabilities

- `change-flow` (behavioral): a person can follow one change from its first build to every host that runs it, and see throughput, lead time, queue wait, batch size and failure rates per day over the dev-loop history.

### Modified Capabilities

- `devloop-collection` (behavioral): the dev-loop history also keeps merge-queue entries and exits, and alert-instance transitions. A deploy can be attributed to a commit, not only to closures.
- `devloop-collection-interface` (interface): the `mq_event` and `alert_event` tables, the journald and file receivers that fill them, the gitea-mq patch's two lines, reconcile clauses C9 and C10, and the new container test. Trust boundary: these properties establish that the stated lines and file records are parsed, stored and reconciled as declared. They do not establish that gitea-mq or the evaluator write a line for every event, or that a commit named in a hold or convergence line is the commit the host built from.
- `fleet-dashboard` (behavioral): the dev-loop view becomes the change-flow view, and its panels follow a change.
- `fleet-dashboard-interface` (interface): the view file's name and identity, the redirect from the old address, and the container test's query-by-expectation case. Trust boundary: the test shows each query returns the expected values over fixture rows through the datasource. It does not show that a chart draws them, or that production rows have the fixture's shape.
- `fleet-alerting-interface` (interface): the evaluator computes alert transitions, including resolutions by deletion, and appends them to a transition file before posting. Trust boundary: a transition is recorded once the evaluator has written the state. A run killed between the state write and the append loses that record, and C10 cannot see the loss, because the file never held it.
- `world-assumptions` (world): designations for the new terms, and assumptions about gitea-mq's line order, the main branch moving forward only, and a pull request's first build.

## Impact

- Hosts: magnetite only (gitea-mq, collector receivers, store schema, fleet-alert evaluator, Perses view and nginx redirect, reconcile). No other agent host changes. The deploy-record lines that carry `commit` come from `converge-fleet-to-main-by-pull`, which this change only reads.
- Code: `modules/nixos/perses/resources/dashboard-devloop.json` (renamed), `modules/nixos/perses.nix` (redirect location and serving predicate), `modules/clan/services/otel-collector/schema.nix` (two tables), `modules/nixos/devloop-collection.nix` (receivers, reconcile), `modules/nixos/gitea-mq.nix` with a new patch beside `gitea-mq-batch-settle.patch`, `modules/nixos/fleet-alert.nix` and `fleet-alert/transition.jq` with its reference model, `modules/vm-tests/perses-greptimedb.nix`, `modules/vm-tests/devloop-ingest.nix`, and the docs page `fleet-observability.md`.
- Dependencies: the lead-time-to-deploy and convergence panels show rows only once `converge-fleet-to-main-by-pull` writes commit-bearing lines on a host. Until then they show deploys as unattributed rather than estimating them.
