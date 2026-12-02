## ADDED Requirements

### Requirement: Designations for change flow

The corpus SHALL provide one designation record for each term that the `change-flow` requirements and the modified `devloop-collection` requirements introduce. Each record SHALL give the term, the phenomenon it denotes, and whether that phenomenon is world-only, shared or machine-only. These records are in addition to those of the requirement `Grounded vocabulary for behavioral requirements`.

#### Scenario: The added designation records are read

- **WHEN** the designation records this requirement adds are read
- **THEN** they are the rows of this table

| Term | Sense | Phenomenon it denotes | Status |
|---|---|---|---|
| queue entry | — | one pull request's stay in the merge queue, from the merge queue accepting it until the pull request leaves the queue | shared |
| exit reason | — | why a queue entry ended, from the merge queue's fixed set: landed, closed, retargeted, pushed, cancelled, made a draft, blocked, failed a check, timed out, conflicted, or failed with an error | shared |
| landing | — | the merge queue moving the main branch to include one or more pull requests of a batch, either by fast-forwarding it to the batch's tested commit or by asking the forge to merge a stack of pull requests; a bisected batch lands more than once | shared |
| landed commit | — | for a fast-forward landing, the commit the main branch points to after it; a stack merge through the forge makes a commit of the forge's own, which the merge queue does not announce, so such a landing has no landed commit in the dev-loop history; a commit pushed to the main branch directly, outside the merge queue, is not a landed commit either | shared |
| attribution entry | — | an entry in a host's deploy record that names a commit together with the closure it produces for that host: a development hold followed by a deploy of its closure, or the host recording that it converged to the commit | shared |
| attributed deploy | — | a deploy that changed a host's closure and that an attribution entry ties to one commit | shared |
| unattributed deploy | — | a deploy that changed a host's closure and that no attribution entry ties to a commit | shared |
| lead time | change flow | the interval from one stage of a change to a later stage, such as the change's first build to its landing, or its landing to the first attributed deploy of a commit containing it on a host | shared |
| throughput | change flow | how many pull requests, batches, landed commits or deploys complete per day | shared |
| alert transition | — | an alert instance starting to fire or resolving, as the evaluator decides it on one pass | shared |
| rejection | deploy | a host's rollback watcher returning the host to its previous closure after a deploy and recording which commit it rejected | shared |
| change failure | — | a deploy that changed a host's closure and is the most recent such deploy on that host before either a rejection on that host within two hours of it, or a warning or critical alert instance on that host starting to fire within two hours of it whose same rule and labels had not fired in the 24 hours before it; the alert rules that report the alerting path itself (a missing signal, a silent evaluator, a store not answering) are not counted | shared |
| time to restore | — | for one change failure by an alert instance, the interval from the instance starting to fire to its resolving | shared |
| first build | pull request | the earliest build the build service accepted of a pull request, found by commit: a build of a head commit the merge queue recorded for the pull request, or a build that the build service recorded with the pull request's number; it marks when the build service first built the pull request, which can be more than an hour after the pull request was opened | shared |
| head commit | pull request | the commit a pull request's branch points to when the merge queue accepts the pull request into a queue entry | shared |
| lane | build | which of three kinds a build is: a pull request's, the main branch's, or a merge-queue batch's | shared |
| change-flow view | — | the dashboard service's view that follows changes from first build to the hosts running them, replacing the dev-loop view | shared |

#### Scenario: A term resolves to two phenomena

- **WHEN** a term in this table is found to denote two phenomena in the repository's vocabulary
- **THEN** it is split into two rows with senses, as the requirement `Grounded vocabulary for behavioral requirements` requires

### Requirement: A584 — gitea-mq accepts each queue entry with one exact line, and all but two of its exit paths pass one function with a reason

It is true of gitea-mq at `Mic92/gitea-mq@e9704aa9` that it journals `msg="enqueued PR"` with `pr` and `position` once per new queue entry, that every removal of an entry passes `metrics.Dequeued` with a reason except a member held back by an open dependency and a repository's removal, and that `FormBatch` holds each member's pull-request number.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: `internal/queue/queue.go:93` (`enqueued PR`, new entries only, through the text handler of `cmd/gitea-mq/main.go:53`); `internal/poller/poller.go:368` (the separate `enqueued PR from <source>`); `metrics.Dequeued` on the fast-forward landing (`internal/batch/batch.go:438-444`, after `SaveBatch`), the stack landing (`:525-529`), an ejection (`:765-788`, called before the `SaveBatch` that deletes the entry), the poller's removal for every reason (`internal/poller/poller.go:105-109`, `:995`), a single pull request (`internal/merge/merge.go:58`, `:78`) and the monitor (`internal/monitor/monitor.go:214`); the exceptions: `holdBlocked` (`internal/batch/batch.go:874-909`) appends to `EjectedIds` with no call and no line, and repository removal (`internal/registry/registry.go:236-241`) runs `CancelLiveBatches` and `DequeueAll` with no reason; `internal/queue/batch.go:19-61`; all read 2026-12-02 at `e9704aa9` (`flake.lock:571`).

#### Scenario: Read at the source

- **WHEN** the files above are read at the pinned revision
- **THEN** the line, the calls, their order relative to `SaveBatch`, the two exceptions and the transaction are as stated

#### Scenario: gitea-mq gains an exit path or renames the line

- **WHEN** a gitea-mq revision removes a queue entry on a path other than those above, renames or re-keys `enqueued PR`, or forms a batch without its members' pull-request numbers in hand
- **THEN** this assumption is void, and the `devloop-collection` requirement `Every dev-loop event is recorded once and kept for a year` loses its discharge for queue entries until the patch and the parser are revised

### Requirement: A585 — gitea-mq journals a fast-forward landing's commit before it ends the queue entries that landing landed

It is true of gitea-mq at `Mic92/gitea-mq@e9704aa9` that on a fast-forward landing it journals `batch landed` with the main branch's new commit before it removes the entries that landing landed, with no other `batch landed` of the batch between; on a stack landing the `sha` it journals is the batch branch's, not the forge's merge commit.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: `internal/batch/batch.go:430-444` (`SaveBatch`, then `batch landed` with the fast-forwarded `sha`, then `metrics.Dequeued` per landed entry, under the batch's lock); `:520-529` (`landStack` logs `b.BranchSha`), while `internal/github/forge.go:516-523` merges through GitHub's `merge-async`, which writes its own commit; read 2026-12-02 at `e9704aa9`.

#### Scenario: Read at the source

- **WHEN** the landing paths are read at the pinned revision
- **THEN** the fast-forward path logs the main branch's new commit before the exits of the entries it landed, under the batch's lock, and the stack path logs the batch branch's commit

#### Scenario: The order or the logged commit changes

- **WHEN** a gitea-mq revision ends landed entries before it logs `batch landed`, logs a commit other than the main branch's new commit on a fast-forward landing, or lands one batch in two parts without releasing its lock between them
- **THEN** this assumption is void, and the `change-flow` requirement `A person follows one change from its first build to every host running it` loses its discharge for the landed commit, until the patch logs the commit on each exit

### Requirement: A586 — The main branch moves only forward

It is true of this repository's forge settings and their use that the main branch is never moved backwards, so every later commit of it contains every earlier one. Most commits reach it through the merge queue; the repository's owner also pushes fast-forward commits directly, which no `batch landed` line announces.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the default branch has no branch protection and two active rulesets, read 2026-12-02 with `gh api repos/cameronraysmith/vanixiets/rulesets`: 22700680 (`gitea-mq`) requires the `gitea-mq` status, and 16212553 (`nixbot`) refuses deletion and non-fast-forward updates and requires the nixbot statuses. Both let the forge's admin role and the gitea-mq application bypass them always, and neither restricts who may update the branch. The branch's activity log (3,210 events) holds 64 force pushes, all by the owner, the last on 2026-04-23, and 39 direct pushes by the owner since the `gitea-mq` ruleset was created on 2026-09-09, the latest on 2026-11-26 (`cd05d735`, a flake input update whose parent was the branch's previous head). gitea-mq lands by fast-forward (`internal/batch/batch.go:430-444`) or by the forge's merge (`:520-529`, `internal/github/forge.go:516-523`), read 2026-12-02 at `e9704aa9`.

#### Scenario: Observed on the forge

- **WHEN** the main branch's rulesets and activity log are read
- **THEN** the `nixbot` ruleset refuses non-fast-forward updates to every actor but the bypassing admin role and gitea-mq application, and the log shows no force push since 2026-04-23

#### Scenario: The owner pushes a commit directly

- **WHEN** the repository's owner pushes a fast-forward commit to the main branch outside the merge queue
- **THEN** no landing announces it, and a deploy of it is an attributed deploy whose commit is not a landed commit, which counts for no change's lead time

#### Scenario: The main branch is moved backwards

- **WHEN** the main branch is force-pushed, or deleted and re-created, so that a later commit of it does not contain an earlier one
- **THEN** this assumption is void, and the `change-flow` requirements `A person follows one change from its first build to every host running it` and `Lead time, throughput, queue wait and batch size are shown per day` lose their discharge for lead time to deploy, which then may count a deploy of a commit that does not contain the change

### Requirement: A587 — The build service builds each pull request's head commit, at times long after its opening

It is true of nixbot as this fleet runs it that it builds each pull request's head commit, names that commit on the build's attribute outcomes though not always the pull request's number, and may accept the first build up to about 83 minutes after the opening. The first build marks when the build service first built a pull request, not its opening.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the last 20 merged pull requests on 2026-12-02 (4711–4731 but 4717), each with one commit and no force push: the forge's opening time against the earliest `devloop.ci_build` `created_at` of a build whose `devloop.ci_attribute` rows name the pull request's head commit. 9 started within 10 minutes (6.5 s to 295 s), and 11 later, the largest 5,001 s (4718). nixbot's own `nixbot/nix-eval` check runs on the forge start equally late, so the delay is nixbot's acceptance, not the store's. The build's `pr_number` was null on the first build of 5 of the 20 (4712, 4713, 4715, 4719, 4731), and the commit join found all 20 first builds. nixbot records a pull request's build with the base branch `main`: of the 53 builds since 2026-12-01 with branch `main` and a null `pr_number`, 12 carry a pull request number on an attribute outcome and 41 build the head commit of a merged pull request, so none is left in the main lane's residue; the direct pushes of 2026-11-24 and 2026-11-26 (A586) were built with branch `main` and no number.

#### Scenario: Monitored at acceptance

- **WHEN** the operator compares the forge's opening time with the first build's acceptance for 20 recent merged pull requests, finding each first build by commit
- **THEN** every pull request has a first build, and the operator records the largest delay

#### Scenario: A landed pull request has no build of its head commit

- **WHEN** the comparison finds a landed pull request with no build of a head commit and none recorded with its number
- **THEN** this assumption is void, and the `change-flow` lead time from the first build omits that pull request until the join is revised
