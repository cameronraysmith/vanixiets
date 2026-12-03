## Context

The dev-loop view (`modules/nixos/perses/resources/dashboard-devloop.json`, `metadata.name: devloop`) has four panels on `main`. All four use daily `date_bin` bars anchored at `$__from`, which the first repair introduced: `queue-wait`, `formation-to-land`, `deploys` and `evaluation`. They read five of the six `devloop` tables. The table set and allow-list are in `flake.lib.otelCollectorSchema.devloop.tables` (`modules/clan/services/otel-collector/schema.nix`). They are filled by the receivers in `modules/nixos/devloop-collection.nix` and by the agent role's `devloopRecordFiles` (`modules/clan/services/otel-collector/agent.nix`).

The audit of 2026-12-02 found:
- the store holds data for every panel;
- no table records when a pull request entered or left the merge queue, or which pull requests a batch held (`batch_event` keeps counts only);
- `deploy_record.commit` is empty on all 86 rows of the week;
- alerts live only in `/var/lib/fleet-alert/state.json`;
- `ci_build` carries pull-request builds of `sciexp/ironstar` beside vanixiets' own, with no column that tells them apart.

Joining pull requests to deploys by closure equality gave negative lead times. Hosts run the development join before publishing, and unrelated pull requests share closures.

Sources read for this design:
- gitea-mq at the pinned `e9704aa9` (`flake.lock:571`, the same as `ghq` HEAD). It logs `enqueued PR` with `pr` and `position` once per new entry (`internal/queue/queue.go:93`), through the text handler `key_value_parser` reads (`cmd/gitea-mq/main.go:53`; `devloop-collection.nix:947-966`), and a second line, `enqueued PR from <source>`, from the poller (`internal/poller/poller.go:368`). `dequeued PR` (`queue.go:105`) covers only exits through `Service.Dequeue`. Exits pass `metrics.Dequeued` with a reason (`internal/metrics`; reasons `merged`, `closed`, `retargeted`, `pushed`, `cancelled`, `draft`, `blocked`, `check_failed`, `timeout`, `success_timeout`, `conflict`, `error`) on every path but two: `holdBlocked` and repository removal (A584). `FormBatch` holds the member entries, with their PR numbers, in its transaction (`internal/queue/batch.go:19-61`). Queue entries are deleted on exit (`internal/store/pg/query.sql:13-15`, `:96-97`), so gitea-mq's own database cannot answer for the past.
- gitea-mq's Prometheus counters (`gitea_mq_prs_enqueued_total`, `prs_dequeued_total{reason}`, `merged_pr_queue_duration_seconds`) are process-local, reset on restart, carry no PR, and are not scraped.
- nixbot at the pinned `f15752b7` has no table holding a pull request's opening time. A build's `created_at` is the earliest time the fleet holds for a pull request. On 2026-12-02, for the last 20 merged pull requests, 9 first builds started within 10 minutes of the opening and 11 later, up to 5,001 s (A587). nixbot records a pull request's build with the base branch, `main`, and leaves `pr_number` null on some: 5 of those 20 first builds had none, while their `ci_attribute` rows carry the head commit.
- `converge-fleet-to-main-by-pull` (in progress) defines the commit-bearing deploy record lines:
  - hold: `{"host","hold","by","session","commit","closure","until","ts"}`, appended by the deployer before it activates (task 5.4, code done);
  - convergence: `{"host","converged","commit","closure","generation","ts"}`, appended after a passing health check;
  - rejection: `{"host","rejected","commit","ts"}`;
  - waiting: `{"host","waiting","commit","ts"}`.

  Its gate counts a hold's commit as attributed to the host only after an activation of the hold's closure (its D7).
- fleet-alert's `transition.jq` is pure and returns `{state, posts}`. The evaluator is a DynamicUser service with `StateDirectory = "fleet-alert"` on magnetite.

Stakeholders: the person steering, who reads the view; agent sessions that query `devloop` through `just obs sql`.

## Goals / Non-Goals

**Goals:**
- One view, `change-flow`, that follows a change from its first CI build to every host running it, with throughput, lead time, queue wait, batch size and failure/retry panels.
- The three collections those panels need, each with a source, table, receiver, retention, join and reconcile clause.
- Every panel query checked against fixture rows for the values it should return.

**Non-Goals:**
- Pull-request opening and review times from the forge. They are a separate collection with its own credential (Open Questions).
- Linking agent sessions to pull requests (`agent` database). Spans carry no commit or branch today.
- The per-host convergence table and Mac memory panels. They belong to `converge-fleet-to-main-by-pull`'s `fleet-convergence` view, which this view links to.
- A rendering regulator (headless chart render). The query-by-expectation case narrows the gap but does not close it.
- Changing what any host other than magnetite collects.

## Decisions

### D1: Rename the view and redirect the old address for 90 days

- **Choice**: rename `dashboard-devloop.json` to `dashboard-change-flow.json`, with `metadata.name: change-flow` and display name "Change flow". Perses provisions exactly the committed files, so `devloop` disappears at magnetite's next deploy. magnetite's nginx vhost gains one exact-match location, `= /projects/fleet/dashboards/devloop`, returning 301 to `/projects/fleet/dashboards/change-flow$is_args$args`. The serving predicate in `modules/nixos/perses.nix` accepts it by name, and the predicate's mutants gain a redirect to another host. A close-out task removes the location 90 days after deploy.
- **Rationale**: a direct load of the old address reaches nginx, so bookmarks keep working. Perses navigation is client-side, but nothing inside Perses links to `devloop` once the file is renamed.
- **Alternatives**:
  - keeping `metadata.name: devloop` with only the display name changed: the address would keep naming the old concept;
  - two provisioned views: duplicates, and the provisioned-set case would have to allow both;
  - a hard cutover with no redirect: cheaper, and acceptable if the person prefers (Open Questions).
- **Boundary**: source-versus-delivered. The redirect is delivered only when magnetite deploys.

### D2: One `mq_event` table from gitea-mq's journal, with a local patch adding two lines

- **Choice**: a new table `devloop.mq_event`, one row per queue event:

  | Column | Type | Meaning |
  |---|---|---|
  | `pr` | int64 | pull request number (vanixiets alone; `modules/nixos/gitea-mq.nix` keeps `repos = [ "cameronraysmith/vanixiets" ]`) |
  | `msg` | string | `enqueued PR`, `pr batched` or `pr dequeued` |
  | `position` | int64 | queue position at enqueue |
  | `head` | string | the pull request's head commit at enqueue, on `enqueued PR` |
  | `batch` | int64 | batch number for `pr batched`, and for `pr dequeued` when the entry was in a batch |
  | `reason` | string | dequeue reason, from gitea-mq's fixed `metrics.Reason` set |
  | `ts` | timestamp, time index | the journal's `__REALTIME_TIMESTAMP`, as for `batch_event` |

  Primary key `(pr, msg)`. Two events of one PR with one message differ in `ts`, so a re-enqueue keeps both rows (A46).
- **Source**: gitea-mq's journal on magnetite.
  - `enqueued PR` exists today with `pr` and `position`. The patch adds `head`, the `prHeadSHA` that `Service.Enqueue` already receives and stores in the entry (`internal/queue/queue.go:59-93`). Nothing else the change collects names a pull request's commit: `ci_build.pr_number` is null on some pull-request builds (A587), and `batch_event` names only batch commits.
  - A new patch, `modules/nixos/gitea-mq-queue-records.patch`, rebased on and applied after `gitea-mq-batch-settle.patch` (which already edits `internal/batch/batch.go`) and `gitea-mq-mirror-while-testing.patch`, adds two lines:
    - `pr batched` (`batch`, `pr`), one per member, after `FormBatch` commits;
    - `pr dequeued` (`pr`, `reason`, and `batch` when the entry has one), for every exit, written only after the `SaveBatch` or `Dequeue` that deletes the entry succeeds. Upstream's `metrics.Dequeued` is not that point: an ejection calls it before the `SaveBatch` that deletes the entry (`internal/batch/batch.go:786-787`). So the patch collects the batch path's exits with their reasons and logs them once `SaveBatch` returns, and logs the poller's, merge's and monitor's exits after `Dequeue` returns.
    - `holdBlocked` (`internal/batch/batch.go:874-909`) removes held-back members through `EjectedIds` with no `metrics.Dequeued` and no line; the patch adds `pr dequeued` with reason `blocked` there, on the same after-`SaveBatch` rule.
    - Repository removal (`internal/registry/registry.go:236-241`: `CancelLiveBatches`, `DequeueAll`, no reason) is out of scope: the merge queue manages vanixiets alone.
  - The patch puts the log calls in small helpers and adds a Go test that logs through `slog.NewTextHandler`, as `cmd/gitea-mq/main.go:53` does, compares each line with a golden line, and matches the receiver's exact grep against it. The container test's stub prints the same golden lines. The package build runs the test.
- **Receiver**: `journald/gitea-mq-queue`, a second journald receiver beside `journald/gitea-mq`. It uses the same all-boots wrapper, `file_storage` cursor, `retry_on_failure` and key-value parser, with `grep = 'msg="(enqueued PR|pr batched|pr dequeued)"'`. The closing quote excludes `enqueued PR from <source>`. `recordTimestamps.mq_event = [ "ts" ]`.
- **Retention**: the `devloop` database's 365 days.
- **Joins**:
  - `mq_event.batch = batch_event.batch`. The landed commit of a merged PR is the `sha` of its batch's newest `batch landed` at or before the `pr dequeued` row (A585).
  - A build belongs to PR P when `pr_number = P` or `merged_pr_number = P` on any of its `ci_build` rows, or its `commit_sha` is the `head` of one of P's `enqueued PR` rows, restricted to vanixiets builds (D4, D9). P's first build is the earliest such build's `created_at`. A build of a head P had before its last push is found only if it carries P's number. On the 20 pull requests of A587 this join found every first build; `ci_build.pr_number` alone missed 5.
- **Reconcile**: C9 compares the previous day's three messages in the journal with `mq_event` row for row, by `pr`, `msg`, `ts`, `position`, `head`, `batch` and `reason`. C3 compares only per-message counts, so C9 cannot reuse it.
- **Rationale**: the journal is the only place the history survives. gitea-mq deletes queue entries, and its counters carry no PR. Two lines, written where the batch is formed and after each entry's deletion succeeds, cover every entry and every exit but repository removal, without changing the batch state machine.
- **Alternatives**:
  - a `sqlquery` receiver on gitea-mq's database: entries are deleted on exit, so it would miss every exit between polls;
  - scraping gitea-mq's metrics: no PR, and counters reset on restart;
  - extending `journald/gitea-mq`'s grep into `batch_event`: mixes two keys in one table and breaks A44's five-message contract;
  - a `pr landed` line at the two landing sites: redundant given A585, and a third patch site.
- **Boundary**: vendored-versus-first-party. The two lines are our patch over vendored gitea-mq. Upstreaming them is an open question; until then the patch is rebased with each gitea-mq bump, as the settle patch is.

### D3: `deploy_record.commit` is read, not written, by this change; attribution follows the gate's rule

- **Choice**: the commit a deploy ran is the `commit` of:
  - (a) a convergence line with a `commit` on the host, at its own `ts`; or
  - (b) a hold line on the host whose `closure` is the same store path as a later activation line's on that same host (never across hosts), before the hold's `until` and before a release of it, at the activation's `ts`.

  This is the rule `converge-fleet-to-main-by-pull`'s gate uses (its D7), so the gate and the view cannot disagree. Convergence lines carry the deploy commit's `Main:` trailer (`pkgs/by-name/fleet-converge-health/fleet_converge_health.py:165`). A closure-changing activation (`closure` differs from `previous_closure`) with neither is shown as unattributed, a count per host per day, and is never matched by closure. Under (a), an activation counts as attributed only by a convergence line with a `commit` naming its closure at or after it and before the host's next activation, so a convergence after a rollback to an earlier closure does not attribute that closure's earlier activation. A deploy is "from main" when its commit equals a fast-forward `batch landed` `sha`.
- **Source**: deploy record lines written by the deployer (`fleet-deploy-request`), `clan-update-ask` (converge task 5.5) and comin's post-deployment hook (converge D12).
- **Table and columns**: existing `devloop.deploy_record`: `host`, `kind`, `closure`, `commit`, `hold`, `converged`, `rejected`, `until`, `release`, `ts`. Nothing is added.
- **Receiver**: the existing `file_log/deploy-record` on every agent host.
- **Retention**: 365 days.
- **Joins**:
  - `deploy_record.commit = batch_event.sha` where `msg = 'batch landed'`, giving landed-to-deploy;
  - `deploy_record.commit = ci_attribute.commit_sha`.
- **Landed to deploy for a landed commit S on host H**: the earliest attributed deploy on H whose commit is a landed commit whose landing is at or after S's. By A586, a later commit of `main` contains S. For a PR that leaves H's closure unchanged, this runs until H's next closure-changing landing is deployed, so it measures H's deploy cadence, not this PR's cost.
- **Commits that are not landed commits**: a stack landing logs the batch branch's commit (`internal/batch/batch.go:528`), but GitHub's `merge-async` (`internal/github/forge.go:516-523`) writes its own merge commit, which becomes `main`. The repository's owner also pushes fast-forward commits to `main` directly, such as flake input updates, which no `batch landed` line announces (A586: 39 since 2026-09-09). A deploy at either kind of commit, or at a commit not on `main`, is attributed but has no landing time; it counts for no lead time and is counted in `deploys-off-landing`. A585 and the landed-commit join are restricted to fast-forward landings.
- **Rationale**: closures depend only on the tree, and `system.configurationRevision` stays unset (converge Context), so the activation itself cannot know its commit. Writing one would rebuild every host per commit and break converge's D10 obligation.
- **Alternatives**:
  - closure equality with `ci_attribute.outputs_out`: gave negative lead times in the audit;
  - adding `commit` to the activation line through an environment variable from the deployer: not every activation path has one, and it would duplicate the hold line.

### D4: `ci_build` gains `project`

- **Choice**: add `project` (string, `p.owner || '/' || p.name`) to `ci_build`'s allow-list and export query, the same expression `ci_attribute` uses, and grant `builds.project_id` and `projects` to the collector, which already holds them.
- **Consequence**: editing the query restarts the receiver's cursor from `tracking_start_value` (the comment at `sqlqueryReceiver`). The build history nixbot keeps (90 days) is re-read once. Under A46, each `(build_id, finished_at)` row is rewritten with `project` filled. Rows older than nixbot's retention, and earlier attempts nixbot overwrote, keep a null `project`.
- **One-time classification**: a command `devloop-classify-builds` (a package in `pkgs/by-name/`, made an app, run once on magnetite as the store's admin account) reads every `ci_build` row whose `project` is null, takes the `project` of that `build_id`'s `ci_attribute` rows (the join that found the 29 ironstar builds, see Risks), or `unknown` when there are none, and writes each row back with all its columns unchanged but `project`. Under A46 the row with the same `build_id` and `finished_at` is replaced, not duplicated. It runs after the re-read has caught up, so in-retention rows already carry nixbot's own value, and as soon as possible after deploy, because until it runs the per-repository panels omit every older build. What the re-read can reach is fixed by the deploy date, not the classification's: each day the deploy waits, one more day of builds falls out of nixbot's keeping and depends on the classification instead. Panels drop no rows silently: they count only named repositories, and `build-repositories` shows `unknown` and any remaining null rows. The new package's generated check `package-devloop-classify-builds` gets a size-class entry on both gated systems. The close-out removes the package.
- **Boundary**: source-versus-delivered. The classification writes to the deployed store once; it is not part of any host's configuration, so a redeploy does not repeat it.
- **Alternative**: joining `ci_attribute` for the project on every query. It scans the largest table (about 200,000 rows a week) and risks GreptimeDB's 512 MiB query limit, which withdrew `CheckOutgrewItsClass`.

### D5: `alert_event` from a transition file the evaluator appends

- **Choice**: a new table `devloop.alert_event`, one row per alert-instance transition:

  | Column | Type | Meaning |
  |---|---|---|
  | `rule` | string | alert rule name |
  | `instance` | string | the instance's label set, canonical `k=v` sorted and joined by `,`; label values only, never annotations or summaries |
  | `host` | string | the instance's `host_name` label, when present |
  | `severity` | string | `critical`, `warning` or `info` |
  | `state` | string | `fired` or `resolved` |
  | `fired_at` | timestamp | for `resolved`, when the instance fired |
  | `ts` | timestamp, time index | the evaluator run's `now` |

  Primary key `(rule, instance)`.
- **Source**: `transition.jq` returns a third field, `events`, computed purely from the state difference, so the reference model `modules/checks/fleet-alert/model.py` and the property test cover it. A `fired` event is emitted when an instance's phase becomes `firing`, and each instance keeps a new `firedAt`, because `activeSince` is the pending time and `firingPostedAt` may be null. A `resolved` event is emitted when a firing instance becomes `resolved`, or when it is deleted without a resolution post, as every info instance and every never-posted firing instance is (`transition.jq:128`). `budget_post` only adds an `AlertBudgetExceeded` post and suppresses nothing (`:163`), so posting and recording have the same instances. The evaluator appends the events to `/var/log/fleet-alert/transitions.jsonl`, after writing the state and before posting. systemd-tmpfiles creates the file as root's with group `fleet-alert-transitions` and mode 0664, and the unit joins that group: a `LogsDirectory` of the unit's dynamic user would lie under `/var/log/private`, which the collector cannot enter. `fleet-deadman` on cinnabar shares `transition.jq` but does not append: its one rule, `AlertEvaluatorSilent`, is excluded from change failure.
- **Receiver**: `vanixiets.otelCollector.devloopRecordFiles.alert-transition = { file; table = "alert_event"; }`, set by `modules/nixos/fleet-alert.nix` where the evaluator runs. It is read by magnetite's agent collector through the existing `file_log/<name>` rendering.
- **Retention**: 365 days, in `devloop` rather than `fleet` (30 days). Change failure rate and time to restore are compared across months.
- **Joins**:
  - `alert_event.host = deploy_record.host`, with a `fired` row's `ts` within 2 h after the most recent closure-changing deploy on that host (the watcher's 7200 s soak window), for change failure;
  - `fired_at` to `ts` of the `resolved` row, for time to restore.
- **Reconcile**: C10 compares the previous day's lines in the transition file with `alert_event` row for row by every column.
- **Alternatives**:
  - parsing ntfy posts: lossy, since info instances post no resolution and never-posted instances post nothing;
  - a `sqlquery` on `state.json`: not a database, and it holds only current instances;
  - writing to the store from the evaluator: it holds the read-only `regulator` account, and giving it a writer would break `fleet-alerting-interface`'s query-only boundary.
- **Boundary**: first-party only.

### D6: Panels

Rules for every query:
- It follows the view rules in `fleet-observability.md`: qualified `"devloop"."<table>"`, no `WITH`, no `SELECT *`.
- Time series bin daily with `date_bin(INTERVAL '1 day', <t>, to_timestamp_millis($__from))` and set `"visual": {"display": "bar"}`.
- Ranked lists use the `Table` plugin with a synthetic `to_timestamp_millis($__to) AS "ts"`.
- A Perses series takes one value column, so a multi-measure panel has one query per measure.
- Vanixiets builds are those with `project = 'cameronraysmith/vanixiets'` (D4). No query counts a null or `unknown` `project` as any repository's.
- Lanes, for vanixiets builds, tested in this order: merge queue when `branch LIKE 'gitea-mq/batch/%'`, even when the batch is one pull request's head; pull request when `pr_number` or `merged_pr_number` is set on any of the build's `ci_build` rows, or when its `commit_sha` is the `head` of an `enqueued PR` row (D9); main otherwise. nixbot records a pull request's build with branch `main` and sometimes no `pr_number` (A587), so neither column alone separates the pull-request lane from the main lane. The main lane holds direct pushes to `main` (A586) and a residue: pull-request builds that carry no number and whose commit was never enqueued. Of the 53 builds since 2026-12-01 with branch `main` and a null `pr_number`, 12 carry a PR number on an attribute row and 41 are the head commit of a merged pull request, so on 2026-12-02 the rule puts all 53 in the pull-request lane and the residue is empty; the panel descriptions name it. Cancelled builds are excluded from outcome measures. `queue-wait` counts the pull-request lane's builds.

| Group | Panel id | What it shows | Tables |
|---|---|---|---|
| One change | `recent-changes` (Table) | per PR landed in range: first CI build, last enqueue, batch, batch formed, landed sha and time, first deploy on any host, time the last converging host took it, hosts deployed | `ci_build`, `mq_event`, `batch_event`, `deploy_record` |
| Throughput | `landed-per-day` | PRs landed (`pr dequeued` reason `merged`), batches done, landed commits (`batch landed`) | `mq_event`, `batch_event` |
| | `deploys` (kept, fixed) | closure-changing activations per host per day, and unattributed ones (D3: no valid hold of the closure, and no convergence line with a commit naming it before the host's next activation) | `deploy_record` |
| Lead time | `lead-build-to-land` | p50/p90 first CI build to landed, per landing day; it starts when CI first built the PR, not when the PR was opened, so it understates lead time by nixbot's acceptance delay (A587: up to 83 min) | `ci_build`, `mq_event`, `batch_event` |
| | `lead-enqueue-to-land` | p50/p90 last enqueue to landed | `mq_event`, `batch_event` |
| | `lead-land-to-deploy` | p50/p90 landed to first attributed deploy, per host; for a PR that leaves host H's closure unchanged, this runs until H's next attributed deploy of a commit landed at or after it, which is the time until H next took any change | `batch_event`, `deploy_record` |
| | `lead-land-to-converged` | p50/p90 landed to the last converging host taking it, per PR over the converging hosts (a convergence line with a commit in range) that took it; and the PRs landed per day not yet on every converging host, the censoring the percentiles leave out | `batch_event`, `deploy_record` |
| Queue wait | `queue-wait` (kept) | CI queue wait p50/p90/p99 of first attempts of vanixiets pull-request-lane builds (the `ci-failure-ratio` lane, so numberless builds found through a merged number or a queued head count), with a constant 3600 s objective series and the PR build count | `ci_build`, `mq_event` |
| | `merge-queue-wait` | p50/p90 last enqueue to `pr batched` | `mq_event` |
| | `formation-to-land` (kept) | p50/p90 formation to done | `batch_event` |
| Batch size | `batch-size` | mean and max `members` at formation, mean PRs per landing (`pr dequeued` merged rows per `batch landed`) | `batch_event`, `mq_event` |
| Failure and retry | `ci-failure-ratio` | failed / (all but cancelled) per lane per day; the main lane includes the residue of unnumbered, never-enqueued pull-request builds | `ci_build`, `mq_event` |
| | `failing-checks` (Table) | attr, status, builds, last failure, top 50 | `ci_attribute` |
| | `reruns` | builds with more than one stored attempt per day | `ci_build` |
| | `requeues` | PRs with more than one `enqueued PR` row in range | `mq_event` |
| | `dequeues-by-reason` | `pr dequeued` per reason per day, `merged` excluded | `mq_event` |
| | `bisected-batches` | batches with `builds > 1` at `batch done`, and flaky batches | `batch_event` |
| | `deploy-rejections` | rejections per host per day | `deploy_record` |
| | `deploys-off-landing` | attributed deploys whose commit is not a landed commit (stack merges, direct pushes to `main`, non-main commits) per host per day | `deploy_record`, `batch_event` |
| | `change-failure-rate` | change failures (designation in `world-assumptions`) over closure-changing deploys, per day: a rejection within 2 h, or a warning or critical instance on the same host whose `fired` `ts` is within 2 h of the deploy, blamed only on the most recent closure-changing deploy before it, ignoring instances whose rule and labels fired in the 24 h before the deploy and the rules `RuleSignalMissing`, `AlertEvaluatorSilent` and `StoreQueryFailing`. A rule whose `for` is 2 h or more never counts | `deploy_record`, `alert_event` |
| | `time-to-restore` | p50/max `fired_at` to `resolved` for the instances counted above | `alert_event`, `deploy_record` |
| Evaluation | `evaluation` (kept) | p90 wall time and max peak/ceiling per evaluator, OOM and budget kills | `eval_run` |
| Data quality | `build-repositories` (Table) | builds in range per `project`, `unknown` included, and any row still null | `ci_build` |

Kept panels keep their ids. The `deploys` panel's description links the `fleet-convergence` view once it exists.

### D7: Regulators and size classes

- `vmTests.x86_64-linux.perses-greptimedb` (small, measured 19.85 s script):
  - `queryChecked` lists `change-flow` instead of `devloop`.
  - `emit_devloop` writes a fixture in which every panel has at least two daily bins and the joins are told apart:
    - PR numbers and batch numbers from disjoint ranges, so a join on the wrong column returns nothing;
    - an `sciexp/ironstar` build with the same `pr_number` as a vanixiets PR and an earlier `created_at`; a `ci_build` row with a null `project` whose `ci_attribute` rows name `sciexp/ironstar`, which must come out as ironstar; and a null-`project` row with no attribute rows, which must come out `unknown`. The test runs `devloop-classify-builds` against its store after writing the fixture and before the expectation case;
    - three lanes and a cancelled build; at each lane edge: a pull-request build with a null `pr_number` and no numbered attribute row, found only through an `enqueued PR` `head`; a merge-queue batch build whose commit is a queued head; a direct push to `main` with a null `pr_number`; and a never-enqueued pull-request build with no number, which falls in the main lane's residue; two PRs batched and landed together; a bisected batch landing in two parts with a PR ejected `check_failed`; a re-enqueued PR; a member held back `blocked`; a PR whose first build has a null `pr_number` and is found by its head commit;
    - after a landing S, a host deploying an earlier landing's commit, never S's own, then a later landing's commit; a deploy of a stack merge's commit no landing announced;
    - a hold followed by an activation of its closure, a hold released, one expired and one never followed by its activation; a convergence line; a converging host that took only the earliest landing; a convergence on a closure after a rollback to it, whose earlier activation stays unattributed; a convergence line without a commit; an activation with no attribution entry; a rejection;
    - for change failure: two closure-changing deploys on one host within 2 h, an alert on another host, one at 2 h + 1 s, one before the deploy, an info alert, one whose rule and labels fired in the 24 h before the deploy, and one `RuleSignalMissing`; one day with two restored alerts of different durations.
  - A new case compares each query's rows with an `expected` map rendered beside the fixture, keyed by `<panel>/<query index>`; the existing case only requires a minimum row count (`modules/vm-tests/perses-greptimedb.nix:418`). A panel query missing from the map fails evaluation, as `notQueryChecked` placement does.
  - A `MUTANTS` table in `devloop-ingest.nix`'s form (`:1545-1551`: name to expression, old and new text) holds one mutant per join or predicate: the newest-landing join, the project filter, the first build's head-commit join, each lane predicate (build `pr_number`, `merged_pr_number`, the head of `commit_sha` enqueued, a number on another row of the build, batch branch, and the batch branch tested first), the skipped classification of `commit_sha` and `merged_pr_number` (D9), queue-wait's lane predicate and its batch exclusion, the attribution's host, release and expiry conditions, the convergence's commit and next-activation conditions, the converging hosts' commit condition, the old every-converging-host filter, the forward-landing rule, the 2 h window, the most-recent-deploy rule, the 24 h prior-firing rule, the excluded rules, and a quantile swap in `lead-land-to-deploy`, `lead-land-to-converged` and `time-to-restore`. Each must change its query's rows. One more mutant skips the classification run, which must change `build-repositories`' rows.
  - The class stays small: about 30 more queries and as many mutants, each under 1 s against tens of rows. The first run records the script time.
- `vmTests.x86_64-linux.devloop-ingest` (medium) gains no case. It measured 266.11 s of 300 on 2026-11-30, and 257.16 s on 2026-12-02 once the shared container printed the queue lines and shipped the transition file, so new cases there would breach its class.
- A new `vmTests.x86_64-linux.devloop-ingest-flow` (medium, `measured = false` until its first run), built from the same container module, holds ingest cases only:
  - `mqEvents`: the stub `gitea-mq.service` prints the patch test's four golden lines and an `enqueued PR from api` line, and exactly four rows reach `mq_event` field for field, the batchless exit with a null `batch`;
  - `alertEvents`: a fired and a resolved line appended to the transition file reach `alert_event`;
  - `ciBuildProject`: `ci_build` rows carry `project`;
  - `flowQueries`: the lead-time, attribution and change-failure queries over the rows the collector itself wrote, each compared with named expected rows, with its own `MUTANTS` table, one per join or predicate.
- `vmTests.x86_64-linux.devloop-ingest-reconcile` (enormous, weekly) gains the C9 and C10 legs in its `reconcile` case (`reconcileCases`, `devloop-ingest.nix:1577`): `passes()` on the unmutated day, then `rejected()` (`:686-689`) with the exact failing clause set for a deleted `mq_event` row, a corrupted `reason` and an unshipped transition. C9 and C10 compare rows by key and every field; C3, by contrast, compares per-message counts (`devloop-collection.nix:632-652`).
- `checks.x86_64-linux.vm-test-evaluates-devloop-ingest-flow`: new, `testSizes.checks` on x86_64-linux with `class = "medium"; measured = false;`.
- `checks.x86_64-linux.fleet-alert` (existing): property-test equality of `events` and `firedAt` with the model, and fixtures for an info instance, a never-posted firing instance (both resolved by deletion at `transition.jq:128`), a pending instance that ends, and a frozen instance.
- `checks.x86_64-linux.devloop-queries` (existing): the `ci_build` query with `project` under the grants.
- `checks.x86_64-linux.perses-config` (existing): the renamed view lints, and the redirect location is accepted by the serving predicate while a redirect to another host is refused (mutant).
- The gitea-mq package build: the patch's Go test logs each message through `slog.NewTextHandler`, compares it with a golden line, and matches the receiver's exact grep against it.

### D8: Requirements and their world assumptions

| Requirement | Capability | Stratum | Discharged by | World assumptions |
|---|---|---|---|---|
| A person follows one change from its first build to every host running it | change-flow | behavioral | perses-greptimedb expectation case on `recent-changes`; operator's recorded walk of three landed PRs after deploy | A585, A586, A587 |
| Lead time, throughput, queue wait and batch size are shown per day | change-flow | behavioral | perses-greptimedb expectation case; devloop-ingest-flow `flowQueries` | A44, A585, A586 |
| Failure and retry rates, change failure rate and time to restore are shown per day | change-flow | behavioral | perses-greptimedb expectation case; fleet-alert property test | A586 |
| Every dev-loop event is recorded once and kept for a year (MODIFIED: builds' repository, queue entries, alert transitions) | devloop-collection | behavioral | devloop-ingest-flow `mqEvents`, `alertEvents`, `ciBuildProject`; C9, C10 | A43, A44, A46, A47, A65, A584 |
| A gap in the dev-loop history reaches a person within a day (MODIFIED: C9, C10) | devloop-collection | behavioral | devloop-ingest-reconcile C9/C10 legs | A33, A43, A48 |
| A deploy can be attributed to the commits that built it (MODIFIED: attribution entries only) | devloop-collection | behavioral | perses-greptimedb expectation case over hold, convergence, released, expired and never-activated holds, and an unattributed activation | A49, A586 |
| gitea-mq journals each queue entry's batch and exit | devloop-collection-interface | interface | the patch's Go test in the package build | A584 |
| The collector parses gitea-mq's queue messages from its journal | devloop-collection-interface | interface | devloop-ingest-flow `mqEvents` | A46, A584 |
| The build table records each build's repository | devloop-collection-interface | interface | devloop-queries; devloop-ingest-flow `ciBuildProject` | A43, A46 |
| A one-time classification writes the repository onto older builds | devloop-collection-interface | interface | perses-greptimedb classification run and skipped-classification mutant; operator's null count after the run | A46 |
| The build table records what classifies each build's lane | devloop-collection-interface | interface | devloop-queries lane-column clause; devloop-ingest-flow `ciBuildProject`; perses-greptimedb ci_attribute bound, skipped lane classification and lane mutants | A43, A46 |
| Alert transitions are shipped from the evaluator's transition file | devloop-collection-interface | interface | devloop-ingest-flow `alertEvents` | A46 |
| devloop-reconcile compares queue events and alert transitions with their sources every day | devloop-collection-interface | interface | devloop-ingest-reconcile C9/C10 legs | A48 |
| A deploy's commit is read only from an attribution entry | devloop-collection-interface | interface | perses-greptimedb expectation case | A586 |
| An activation is attributed through a convergence only before the host's next activation | devloop-collection-interface | interface | perses-greptimedb expectation case and its convergence mutants | A586 |
| devloop-ingest-flow shows the queue and alert collection paths | devloop-collection-interface | interface | the test's own cases and its `MUTANTS` table | — |
| The reconcile's queue and alert legs run in devloop-ingest-reconcile | devloop-collection-interface | interface | the test's own cases | — |
| The queue and alert collection states its own trust boundary | devloop-collection-interface | interface | none (statement) | — |
| The evaluator computes an alert transition for every instance that fires or resolves | fleet-alerting-interface | interface | fleet-alert property test and fixtures | — |
| The evaluator appends its alert transitions before posting | fleet-alerting-interface | interface | fleet-alert evaluator case | — |
| The dev-loop view's old address reaches the change-flow view for 90 days | fleet-dashboard | behavioral | operator's recorded request after deploy | A58 |
| An admitted person views the fleet's signals and the dev-loop history by host (MODIFIED: change-flow view) | fleet-dashboard | behavioral | lint; perses-greptimedb views and expectation cases | A58 |
| The change-flow view file replaces the dev-loop view file | fleet-dashboard-interface | interface | perses-config lint; perses-greptimedb views case | — |
| The dev-loop view's address redirects to the change-flow view | fleet-dashboard-interface | interface | perses-config predicate and redirect mutant | A58 |
| Every panel query returns its fixture's expected values | fleet-dashboard-interface | interface | perses-greptimedb expectation case | — |
### D9: Lanes are classified from `ci_build`, not `ci_attribute`

- **Choice**: `ci_build` gains `commit_sha` (`b.commit_sha`) and `merged_pr_number` (`b.merged_pr_number`), both granted to the collector. The lane rule of D6 and the build-to-PR join of D2 read `pr_number` and `merged_pr_number` on any of the build's rows, and `commit_sha` against `mq_event`'s `enqueued PR` heads, joined when the panel runs. No panel query reads `ci_attribute` except `failing-checks`, and that one only between `$__from` and `$__to`; `perses-greptimedb` asserts this over the view file.
- **Why the panels do not read `ci_attribute`**: GreptimeDB's `scan_memory_limit` (512 MB, `fail`, ADR-007) counts every batch a scan produces until its query ends, and every running query shares it. The classification subquery read all of `ci_attribute` (on 2026-12-03, 721,607 rows and 511 MiB of scan output) in nine panel queries, and Perses sends a section's queries together, so loading the view failed. The result is small: 316 builds carried a pull-request number only on attribute rows or built a queued head, against 3,871 `ci_build` rows.
- **Why the columns give the attribute rule's lanes**: an attribute row's `pr_number` is nixbot's `builds.pr_number` at the row's export. The only writer of `merged_pr_number` is nixbot's `get_or_create_build` (`Mic92/nixbot@f15752b7:nixbot/nixbot/db.py:66-76`, called from `orchestrator.py:329`), through `DetachBuildFromPr` (`queries/builds.sql:13-22`): when a push (to `main` or a batch branch) reuses a pull request's build for an identical tree, it clears `pr_number`, copies it to `merged_pr_number` and replaces `branch`; another pull request's event clears both. A cancelled build is never reused (`queries/builds.sql:8-11`), and `merged_pr_number` only ever copies `pr_number`, so it never marks a build that no pull request built. A push to `main` that reuses a pull request's build is in the pull-request lane under both rules. Of the 320 builds with a number only on attribute rows or a queued head at 05:30 on 2026-12-03, 289 are on `main`, in the pull-request lane only through them: pull-request builds a push took over after their attributes were exported, whose `ci_build` rows D4's re-read wrote afterwards; the other 31 are merge-queue builds, in that lane under both rules. A build's commit never changes, so its `commit_sha` is its attribute rows'. A queue entry stored after the build counts, because the head join runs with the panel.
- **Bound**: nixbot keeps no number when another pull request's event with the same tree clears `pr_number` (`merged_pr_number` stays null). Such a build, exported after that, stays in the pull-request lane while it carries the second number or its commit is a queued head, and otherwise falls to the main lane's residue; the first pull request loses it as a first build. By 2026-12-03, 14 builds carry two numbers, all re-attached to the second pull request, so their lane is unchanged. [inference] When a push to `main` takes over a pull request's build while it still runs, its attribute rows export with no number: the attribute rule put it in the main lane, these columns put it in the pull-request lane. This is rare, and the new lane is the right one.
- **One-time classification**: any edit of the build query restarts its cursor (D4), so the re-read writes the columns onto the builds nixbot keeps, from nixbot's current state, which keeps no number another pull request's event cleared. `devloop-classify-builds` therefore runs once after each deploy that changes the build query, with the view closed: from each build's attribute rows it fills `commit_sha` where it is null and `merged_pr_number` where the row has neither number, beside `project`, and leaves `pr_number` nixbot's, which `PullRequestQueueWaitBurn` reads. Read-only over the store on 2026-12-03, with those writes simulated, every one of the 3,871 `ci_build` rows has the lane the attribute rule gives (629 main, 966 merge queue, 2,276 pull request), all 316 attribute-only builds are in the pull-request lane, and all 1,385 pull requests keep their first build.
- **Scan**: each query scans `ci_build` whole, once (3,871 rows, 388 KiB), and the `enqueued PR` heads of `mq_event`: 3,877 rows for `queue-wait` and `ci-failure-ratio`, 4,743 for `lead-build-to-land`, and 8,734 for `recent-changes` with its batch and deploy reads, against 726,000 to 1,400,000 rows and 511 to 522 MiB before. `ci_build` grows by about 40 rows a day.
- **Alternatives**:
  - a per-build table written from the attribute export: exact on the bound above, but a seventh table with its own receiver query, exporter queue and reconcile clause;
  - a GreptimeDB flow over `ci_attribute`: in 1.2.1 a batching flow without a time window re-reads its source, and a streaming flow keeps its state in memory;
  - bounding the subquery by the panel range: still 202,000 rows and 116 MiB per query over 7 days;
  - one query per panel drawing several series: the GreptimeDB plugin (0.2.1, `lib/queries/greptimedb-time-series-query/get-greptimedb-data.js`) takes one value column and turns every other column into labels, so a wide query draws one series; `queue-wait` and `lead-build-to-land` keep a query per measure.
- **`failing-checks`**: it lists attributes, so it reads `ci_attribute`, within the range. GreptimeDB 1.2.1 applies its `status` and `project` filters above the scan (a `FilterExec` over `SeqScan`, for `=`, `OR` and `IN` alike), so its scan output is every attribute row of the range: 201,633 rows and 68.2 MiB over 7 days, and 470,298 rows and 120.8 MiB over 30 days, on 2026-12-03. A 30-day view passes 100 MiB from this panel alone; the next step is to write failing attribute rows to a small table at collection, as the lanes are.


## Risks / Trade-offs

- [Risk] gitea-mq is bumped and the patch no longer applies, or upstream adds an exit path → Mitigation: the package build fails at the patch; A584's violation scenario names the void requirements, and C9 reports a day with batches but no `pr dequeued` rows.
- [Risk] gitea-mq stops between the `SaveBatch` or `Dequeue` that deletes an entry and the patch's line → accepted: that exit is lost, and C9 cannot see it because the journal never held it. The trust-boundary requirement states it.
- [Risk] a stack landing's commit is the forge's own, which no line announces → Mitigation: deploys of such commits are attributed but count for no lead time; the `deploys-off-landing` panel counts them, so the gap is visible rather than silent.
- [Trade-off] builds older than nixbot's retention would keep a null `project` after the re-read. The data rules out hoping they predate ironstar: `sciexp/ironstar`'s first build in the store is 2026-08-28T19:41Z, the same day as vanixiets' first, and on 2026-12-02 29 ironstar builds of 22 PRs (to 2026-09-03) lay beyond nixbot's 90 days (`just obs sql`, `ci_attribute` joined to `ci_build`). The one-time classification (D4) assigns them by their attribute rows. What it cannot classify becomes `unknown` and leaves the per-repository panels, so `queue-wait` loses only those builds, and `build-repositories` shows how many. On 2026-12-02, 933 `ci_build` build ids of any age had no attribute rows; those in nixbot's keeping get `project` from the re-read instead.
- [Risk] attribution misses deploys made outside the deployer and comin (`clan machines update` from a development join) → Mitigation: they are counted as unattributed, never guessed. The count itself shows how much of the fleet's deploying bypasses the record.
- [Risk] the first-build proxy for pull-request opening is wrong for a PR opened long before its first push → Mitigation: A587's monitoring scenario compares the proxy with the forge's opening time for a sample of PRs at acceptance.
- [Risk] the `ci_build` cursor restart re-reads nixbot's retained builds in one burst → Mitigation: about 4,000 rows over 60 s polls of 10,000. The ingest is bounded by the existing `memory_limiter`, and the reconcile accepts re-written rows.
- [Trade-off] a primary key cannot change once the table exists. `(pr, msg)` and `(rule, instance)` are fixed at first deploy → accepted: both keep distinct events apart by `ts`. The fixture case writes two events of one key in one second.
- [Trade-off] the transition file grows without rotation → accepted for now: about 20 transitions a day. A close-out task adds a size bound if C10's sample shows otherwise.
- [Risk] large joins across `mq_event`, `batch_event` and `deploy_record` exceed the 512 MiB query limit → Mitigation: every panel is bounded by `$__from`/`$__to`. The view's default range stays 7 days, and the acceptance task records each panel's time and memory over 30 days.

## Migration Plan

1. Land the world-assumptions delta, then the schema (two tables, `ci_build.project`) with the receivers, the gitea-mq patch, the transition file and C9/C10. Run `vmTests.x86_64-linux.devloop-ingest-flow` and `devloop-ingest` on pyrite, each announced with its expected duration (under 5 min), and `devloop-ingest-reconcile`, announced as enormous (its script ran 1,490.54 s on 2026-11-24, and the C9/C10 legs add their own receiver polls).
2. Deploy magnetite. `greptimedb-schema` creates `mq_event` and `alert_event` (`CREATE TABLE IF NOT EXISTS`) and adds `ci_build.project` (`ALTER`). The collector starts the two receivers, the `ci_build` cursor restarts, and the evaluator starts appending. Only magnetite is affected; no other host's closure changes.
2a. As soon as the re-read has caught up (the receiver's cursor has passed the newest build), run `devloop-classify-builds` once on magnetite (D4); until then the per-repository panels omit every build older than nixbot's keeping. Deploying step 2 early matters for the same reason: each day it waits, one more day of builds falls out of nixbot's keeping before the re-read can reach them, and those are classified only by their attribute rows or as `unknown`. It runs once more, the same way and with the view closed, after each deploy that changes the build export query (D9), such as the one adding `ci_build.commit_sha` and `merged_pr_number`.
3. Land the renamed view and the nginx redirect. Run `vmTests.x86_64-linux.perses-greptimedb` on pyrite. Deploy magnetite.
4. After one day, the reconcile's C9 and C10 pass. After a week, the operator walks three landed PRs through `recent-changes` and records the times against the journal and the deploy record.

Sequencing with `converge-fleet-to-main-by-pull`: this change's designation `attribution entry` uses that change's terms `development hold` and `convergence`, and its attribution rule reads that change's hold and convergence lines. This change archives after that change's `world-assumptions` delta is in the corpus. Its lead-time-to-deploy panels show hosts as not having run a change until that change writes those lines on them. That change's task 6.5 links its view from this view's deploys panel; this commit renames the target there.

Rollback: revert the commits and deploy magnetite.
- The two tables and the added column stay in the store, unused, until a person drops them (`DROP TABLE` as admin). Their rows expire with the database's TTL.
- Reverting the patch stops the new lines, and the receiver idles on its grep.
- Reverting the view restores `devloop`, and `change-flow` is removed at the next provisioning.
- Nothing is backfilled: `mq_event` holds `enqueued PR` lines from the retained journal (A48: at least 2 days), and the patched lines only from the deploy onward.

## Open Questions

1. Redirect or hard cutover for `/projects/fleet/dashboards/devloop`? If redirect, is 90 days right?
2. Change failure, as now defined: a warning or critical instance starting to fire on the host within 2 h of a closure-changing deploy, blaming only the most recent such deploy, ignoring instances that fired in the 24 h before it and the alerting-path rules, or a rejection. Is that the definition you want?
3. Should the two gitea-mq lines be proposed upstream to Mic92/gitea-mq, which would end the local patch?
4. Pull-request opening and review times need the forge (GitHub webhooks or API) and a credential. Decided 2026-12-02: a later change. Its reason is A587's evidence: 11 of the last 20 merged pull requests were first built more than 10 minutes after opening, up to 83 minutes, so first CI build to landed understates lead time from opening and no correction is applied here.
5. Should `alert_event` live in `devloop` (365 d, chosen here) or in a database of its own?
6. `devloop-ingest` is at 89% of its medium limit. Is a separate `devloop-ingest-flow` test preferred, or should `devloop-ingest` be reclassed large?
