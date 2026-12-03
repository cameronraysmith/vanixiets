## ADDED Requirements

### Requirement: gitea-mq journals each queue entry's batch and exit

magnetite's gitea-mq package SHALL carry `modules/nixos/gitea-mq-queue-records.patch`, applied after `gitea-mq-batch-settle.patch` and `gitea-mq-mirror-while-testing.patch`. It SHALL add the head commit as `head` to `msg="enqueued PR"`, journal `msg="pr batched"` (`batch`, `pr`) per member after `FormBatch` commits, and journal `msg="pr dequeued"` (`pr`, `reason`, `batch` if any) per exit, only after the `SaveBatch` or `Dequeue` that deletes the entry succeeds.

**Discharged by**: the patch's Go test, run by the gitea-mq package build, resting on world assumption `A584 — gitea-mq accepts each queue entry with one exact line, and all but two of its exit paths pass one function with a reason`.

#### Scenario: A pull request is enqueued

- **WHEN** a new queue entry is created for a pull request whose head is commit C
- **THEN** the `enqueued PR` line carries `pr`, `position` and `head=C`, which the patch's Go test shows; nothing else the dev-loop history collects names a pull request's commit

#### Scenario: An entry leaves inside a batch

- **WHEN** an entry of batch 7 lands
- **THEN** after the `SaveBatch` succeeds the line carries `pr`, `reason=merged` and `batch=7`, which the patch's Go test shows

#### Scenario: An entry leaves outside a batch

- **WHEN** the poller removes an entry that is in no batch
- **THEN** after the `Dequeue` succeeds the line carries `pr` and `reason` and no `batch` key, which the patch's Go test shows

#### Scenario: A member is held back by an open dependency

- **WHEN** `holdBlocked` takes a member out of its batch, which upstream does without `metrics.Dequeued` and without a line
- **THEN** after the next `SaveBatch` succeeds the patch journals `pr dequeued` with `reason=blocked` and the batch

#### Scenario: An ejection's save fails

- **WHEN** an ejection's `SaveBatch` fails
- **THEN** no `pr dequeued` line is journalled for that entry, although upstream has already called `metrics.Dequeued` for it

#### Scenario: The line matches the receiver

- **WHEN** the patch's Go test logs each message through `slog.NewTextHandler`, as `cmd/gitea-mq/main.go:53` does
- **THEN** each line equals its golden line, and the receiver's exact `grep` expression matches it; the container test's stub prints the same golden lines

### Requirement: The collector parses gitea-mq's queue messages from its journal

The collector on magnetite SHALL run `journald/gitea-mq-queue` over `gitea-mq.service` with `journald/gitea-mq`'s all-boots wrapper, start, storage and retry settings and `grep = 'msg="(enqueued PR|pr batched|pr dequeued)"'`, keeping `pr`, `msg`, `position`, `head`, `batch` and `reason`, into `devloop.mq_event`, whose time index `ts` is the journal timestamp and whose primary key is `(pr, msg)`.

**Discharged by**: `vmTests.x86_64-linux.devloop-ingest-flow`'s `mqEvents` case, resting on world assumptions `A46 — GreptimeDB 1.2.1 keeps one row per key and time in a pre-created non-append table` and `A584 — gitea-mq accepts each queue entry with one exact line, and all but two of its exit paths pass one function with a reason`.

#### Scenario: The stub prints the four golden lines and the poller's line

- **WHEN** the stub `gitea-mq.service` prints the patch test's four golden lines, an `enqueued PR`, a `pr batched`, a `pr dequeued` with a batch and a `pr dequeued` without one, and one `enqueued PR from api` line
- **THEN** `devloop.mq_event` holds exactly four rows, field for field, the batchless exit with a null `batch`, and none for the poller's line

### Requirement: The build table records each build's repository

`devloop.ci_build` SHALL carry `project`, selected by the build export query as `p.owner || '/' || p.name` over `builds b JOIN projects p ON p.id = b.project_id`, under the collector's existing column grants.

**Discharged by**: `checks.x86_64-linux.devloop-queries` over the nixbot input's migrations, and `vmTests.x86_64-linux.devloop-ingest-flow`'s `ciBuildProject` case, resting on world assumptions `A43 — nixbot's migrations create the build and attribute columns the dev-loop copy reads, and finish times are transaction start times` and `A46 — GreptimeDB 1.2.1 keeps one row per key and time in a pre-created non-append table`.

#### Scenario: The query is checked against the migrations

- **WHEN** `devloop-queries` runs the build query under the rendered grants
- **THEN** its result columns equal `ci_build`'s allow-list, `project` included

#### Scenario: The query edit restarts the cursor

- **WHEN** the edited query first runs on magnetite
- **THEN** the receiver re-reads every build nixbot holds, and each stored row with the same `build_id` and `finished_at` is rewritten with `project` filled and no second row added

### Requirement: A one-time classification writes the repository onto older builds

Once, after the receiver's re-read has written `project` onto the builds nixbot still keeps, `devloop-classify-builds` SHALL rewrite every `devloop.ci_build` row whose `project` is null with the `project` of that `build_id`'s `devloop.ci_attribute` rows, or `unknown` when it has none, keeping its `build_id`, `finished_at` and other columns. Change-flow panels SHALL count only rows whose `project` names a repository.

**Discharged by**: `vmTests.x86_64-linux.perses-greptimedb`, which runs the classification over its fixture before the expectation case, and its skipped-classification mutant, and the operator's count of null rows after the run, resting on world assumption `A46 — GreptimeDB 1.2.1 keeps one row per key and time in a pre-created non-append table`.

#### Scenario: An old build of another repository

- **WHEN** a `ci_build` row has a null `project` and its `build_id`'s attribute rows name `sciexp/ironstar`
- **THEN** after the classification it carries `sciexp/ironstar`, and no vanixiets panel counts it

#### Scenario: An old build with no attribute rows

- **WHEN** a `ci_build` row has a null `project` and no attribute rows
- **THEN** after the classification it carries `unknown`, is left out of every per-repository panel, and is counted in the `build-repositories` panel

#### Scenario: The classification is skipped

- **WHEN** the test's mutant skips the classification, leaving the fixture's null-`project` row with `sciexp/ironstar` attribute rows unclassified
- **THEN** the `build-repositories` panel's rows differ from the expected rows, which count that build under `sciexp/ironstar`, and the case reports the mutant rejected

#### Scenario: The run is checked

- **WHEN** the classification has run on magnetite
- **THEN** `SELECT count(*) FROM "devloop"."ci_build" WHERE "project" IS NULL` returns 0, and the operator records the count of `unknown` rows

### Requirement: The build table records what classifies each build's lane

`devloop.ci_build` SHALL carry `commit_sha` and `merged_pr_number`, selected by the build export query as `b.commit_sha` and `b.merged_pr_number` under the collector's column grants. Once after each deploy that changes the build export query, when the receiver's re-read has written the columns onto the builds nixbot still keeps, `devloop-classify-builds` SHALL fill, from each `build_id`'s `devloop.ci_attribute` rows, `commit_sha` where it is null and `merged_pr_number` where `pr_number` and `merged_pr_number` are both null, keeping `pr_number` and every other column. No change-flow panel query SHALL read `devloop.ci_attribute` except `failing-checks/0`, and that one only between the range's start and end; the documented queue-wait question SHALL use the panels' lane rule.

**Discharged by**: `checks.x86_64-linux.devloop-queries` over the nixbot input's migrations, `vmTests.x86_64-linux.devloop-ingest-flow`'s `ciBuildProject` case, `vmTests.x86_64-linux.devloop-ingest`'s `documentedQueries` case, and `vmTests.x86_64-linux.perses-greptimedb`'s ci_attribute bound, skipped lane classification and lane mutants, resting on world assumptions `A43 — nixbot's migrations create the build and attribute columns the dev-loop copy reads, and finish times are transaction start times` and `A46 — GreptimeDB 1.2.1 keeps one row per key and time in a pre-created non-append table`.

#### Scenario: A push took over a pull request's build

- **WHEN** nixbot reuses a pull request's build for a push to `main`, clearing `pr_number` and keeping the number in `merged_pr_number`
- **THEN** the build's `ci_build` row carries that number in `merged_pr_number`, and the change-flow view puts the build in the pull-request lane

#### Scenario: A queued head stored after the build

- **WHEN** an `enqueued PR` row whose `head` is a build's `commit_sha` is stored after the build's row
- **THEN** the next panel query puts the build in the pull-request lane, because the head join runs with the query

#### Scenario: The lane classification is skipped

- **WHEN** the test reads the view before `devloop-classify-builds` has filled the fixture's two builds stored without the columns
- **THEN** the `ci-failure-ratio` panel's rows differ from the expected rows, and the case reports the mutant rejected

### Requirement: Alert transitions are shipped from the evaluator's transition file

On a host that runs `fleet-alert.service`, `modules/nixos/fleet-alert.nix` SHALL set `vanixiets.otelCollector.devloopRecordFiles.alert-transition` to `/var/log/fleet-alert/transitions.jsonl` with table `alert_event`. `devloop.alert_event` SHALL have the columns `rule`, `instance`, `host`, `severity`, `state`, `fired_at` and time index `ts`, with primary key `(rule, instance)`.

**Discharged by**: `vmTests.x86_64-linux.devloop-ingest-flow`'s `alertEvents` case, resting on world assumption `A46 — GreptimeDB 1.2.1 keeps one row per key and time in a pre-created non-append table`.

#### Scenario: Two lines are appended

- **WHEN** a `fired` line and, a minute later, a `resolved` line for the same rule and instance are appended to the transition file
- **THEN** `devloop.alert_event` holds both rows, field for field

#### Scenario: Two transitions of one key share a second

- **WHEN** two lines of the same rule and instance with different `ts` in one second are appended
- **THEN** both rows are stored

### Requirement: devloop-reconcile compares queue events and alert transitions with their sources every day

`devloop-reconcile` SHALL compare, for the previous UTC day, as C9 the `gitea-mq.service` journal lines matching the queue receiver's grep with `devloop.mq_event` row for row by `pr`, `msg`, `ts`, `position`, `head`, `batch` and `reason`, and as C10 the lines of `/var/log/fleet-alert/transitions.jsonl` with `devloop.alert_event` row for row by every column, each failing with samples of the missing and extra rows.

**Discharged by**: `vmTests.x86_64-linux.devloop-ingest-reconcile`'s C9 and C10 mutant legs, resting on world assumption `A48 — magnetite's journal keeps gitea-mq's lines for longer than the reconcile's window`.

#### Scenario: A stored queue row is deleted

- **WHEN** the reconcile leg deletes one `pr dequeued` row from `devloop.mq_event` and runs the reconcile
- **THEN** `rejected()` finds the reconcile exited 1 with exactly the failing clause set `{C9 queue-events}`, naming that row

#### Scenario: A stored queue row's field is corrupted

- **WHEN** the reconcile leg rewrites one stored `pr dequeued` row's `reason` and runs the reconcile
- **THEN** `rejected()` finds exactly `{C9 queue-events}`, naming both the journal's row and the stored one

#### Scenario: A transition is not shipped

- **WHEN** the reconcile leg appends a transition line while the collector is stopped, and runs the reconcile for that day
- **THEN** `rejected()` finds exactly `{C10 alert-transitions}`, naming that line

#### Scenario: The comparison is keyed, unlike C3

- **WHEN** C9 is compared with C3
- **THEN** C9 compares rows, while C3 compares per-message counts, so a corrupted batch event passes C3 and a corrupted queue event fails C9

### Requirement: A deploy's commit is read only from an attribution entry

Every query that ties a `devloop.deploy_record` activation row to a commit SHALL take the commit from a row of the same host with `converged` and `commit` set, at that row's `ts`, or from a row of the same host with `hold`, `commit` and `closure` set followed, before its `until` and before a release of it, by an activation row of the same host whose `closure` is the same store path, at the activation's `ts`. It SHALL NOT match closures across hosts or with `ci_attribute.outputs_out`.

**Discharged by**: `vmTests.x86_64-linux.perses-greptimedb`'s expectation case over a hold, a convergence, a released hold, an expired hold, a hold never followed by its activation and an activation with neither, resting on world assumption `A586 — The main branch moves only forward`.

#### Scenario: A hold is released before any activation

- **WHEN** the fixture holds a hold row naming a closure, a release of it, and then an activation of that closure
- **THEN** the activation is unattributed

#### Scenario: Two holds name one closure

- **WHEN** two holds name the same closure with different commits and one activation follows both
- **THEN** the activation is attributed to the newer hold's commit

### Requirement: An activation is attributed through a convergence only before the host's next activation

A query that decides whether an activation is attributed SHALL count a convergence row only with `commit` set, naming the activation's `closure`, at or after the activation and before the host's next activation.

**Discharged by**: `vmTests.x86_64-linux.perses-greptimedb`'s expectation case over a convergence after a rollback and a convergence without a commit, and its mutants dropping either condition, resting on world assumption `A586 — The main branch moves only forward`.

#### Scenario: A host converges on a closure after activating another

- **WHEN** a host activates closure C, then another closure, then C again, and records a convergence on C
- **THEN** only the last activation of C is attributed through that convergence, and the first is unattributed

#### Scenario: A convergence line carries no commit

- **WHEN** a convergence row names the activation's closure with a null `commit`
- **THEN** the activation is unattributed, as the lead-time panels, which read only convergences with a commit, also treat it

### Requirement: devloop-ingest-flow shows the queue and alert collection paths

`vmTests.x86_64-linux.devloop-ingest-flow` SHALL be built from `devloop-ingest`'s container module with only ingest cases (`firstStart`, `mqEvents`, `alertEvents`, `ciBuildProject`, `flowQueries`), class `medium` and `measured = false` until its first run is recorded. `flowQueries` SHALL compare each flow query's rows with named expected rows, and its mutant table, in `devloop-ingest.nix`'s `MUTANTS` form, SHALL hold one mutant per join or predicate.

**Discharged by**: the test's own cases; the record of each run in the change that triggers it.

#### Scenario: The cases are run

- **WHEN** the test runs
- **THEN** every case passes and every mutant's rows differ from the expected rows, within the medium limit of 300 s

#### Scenario: A join is weakened

- **WHEN** the mutant that joins a merged pull request's exit to its batch's oldest landing instead of the newest at or before the exit runs
- **THEN** its rows differ from the expected rows for the bisected batch's second part, and the case reports it rejected

#### Scenario: The evaluation check's size is declared

- **WHEN** `flake.lib.checkSizes` is read for x86_64-linux
- **THEN** `vm-test-evaluates-devloop-ingest-flow` has `class = "medium"` and `measured = false`

### Requirement: The reconcile's queue and alert legs run in devloop-ingest-reconcile

`vmTests.x86_64-linux.devloop-ingest-reconcile`, the enormous test, SHALL run the C9 and C10 legs within its `reconcile` case, after the existing legs, with `passes()` on the unmutated day and `rejected()` on each mutant.

**Discharged by**: the test's own cases, run weekly on pyrite and on demand after a run notice.

#### Scenario: The unmutated day passes

- **WHEN** the reconcile runs over a day whose queue lines and transitions all reached the store
- **THEN** `passes()` finds every clause ok, C9 and C10 included

### Requirement: The queue and alert collection states its own trust boundary

The requirements above SHALL be read as establishing only the following:
- the patch's lines, the queue receiver, the transition file, the `project` column and C9/C10 parse, store and compare what they state;
- the attribution rule reads only attribution entries.

They SHALL NOT be described as guaranteeing that every queue entry or alert transition reaches the store.

**Discharged by**: the requirement's own statement in the scenarios below; no regulator applies.

#### Scenario: A guarantee about the sources is sought

- **WHEN** someone asks whether a queue exit that gitea-mq never logs, or a transition the evaluator never computes, is detected
- **THEN** the answer is no: the reconcile compares the store with the journal and the file, not with gitea-mq's or the evaluator's internal state

#### Scenario: A guarantee about a hold's commit is sought

- **WHEN** someone asks whether the commit an attribution entry names is the commit the host's closure was built from
- **THEN** the answer is no: the entry is written by the deployer or the host's agent and trusted as written; the closure depends on the commit's tree, which two commits may share

#### Scenario: A guarantee about a killed evaluator run is sought

- **WHEN** someone asks whether a transition is recorded if the evaluator is killed between writing its state and appending the line
- **THEN** the answer is no: that transition is lost, and C10 cannot see it, because the file never held it

#### Scenario: A guarantee about a gitea-mq crash is sought

- **WHEN** someone asks whether an exit is recorded if gitea-mq stops between the `SaveBatch` or `Dequeue` that deletes an entry and the line the patch writes after it
- **THEN** the answer is no: the exit is lost, and C9 cannot see it, because the journal never held it

#### Scenario: A repository is removed from the merge queue

- **WHEN** someone asks whether the queue entries dropped when a repository stops being managed (`internal/registry/registry.go:236-241`) are recorded
- **THEN** the answer is no: that path is out of scope, because the merge queue manages this repository alone and dropping it would end the dev-loop history's merge-queue records altogether
