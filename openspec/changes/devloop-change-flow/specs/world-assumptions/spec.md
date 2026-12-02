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
| landed commit | — | for a fast-forward landing, the commit the main branch points to after it; a stack merge through the forge makes a commit of the forge's own, which the merge queue does not announce, so such a landing has no landed commit in the dev-loop history | shared |
| attribution entry | — | an entry in a host's deploy record that names a commit together with the closure it produces for that host: a development hold followed by a deploy of its closure, or the host recording that it converged to the commit | shared |
| attributed deploy | — | a deploy that changed a host's closure and that an attribution entry ties to one commit | shared |
| unattributed deploy | — | a deploy that changed a host's closure and that no attribution entry ties to a commit | shared |
| lead time | change flow | the interval from one stage of a change to a later stage, such as the change's first build to its landing, or its landing to the first attributed deploy of a commit containing it on a host | shared |
| throughput | change flow | how many pull requests, batches, landed commits or deploys complete per day | shared |
| alert transition | — | an alert instance starting to fire or resolving, as the evaluator decides it on one pass | shared |
| rejection | deploy | a host's rollback watcher returning the host to its previous closure after a deploy and recording which commit it rejected | shared |
| change failure | — | a deploy that changed a host's closure and is the most recent such deploy on that host before either a rejection on that host within two hours of it, or a warning or critical alert instance on that host starting to fire within two hours of it whose same rule and labels had not fired in the 24 hours before it; the alert rules that report the alerting path itself (a missing signal, a silent evaluator, a store not answering) are not counted | shared |
| time to restore | — | for one change failure by an alert instance, the interval from the instance starting to fire to its resolving | shared |
| first build | pull request | the earliest build the build service accepted for a pull request, which this fleet takes as the time the pull request was first offered for checking | shared |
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

### Requirement: A586 — The main branch moves only forward, and only through the merge queue

It is true of this repository's forge settings that only the merge queue moves the main branch, by fast-forward or by a stack merge the forge performs at its request, and never backwards; every later commit of the main branch therefore contains every earlier one.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: gitea-mq lands by fast-forward (`internal/batch/batch.go:430-444`) or by the forge's merge (`:520-529`, `internal/github/forge.go:516-523`), read 2026-12-02 at `e9704aa9`. That the main branch's ruleset lets nothing else move the branch has not been read yet; task 1.1 records it from `gh api repos/cameronraysmith/vanixiets/rulesets`.

#### Scenario: Observed on the forge

- **WHEN** the main branch's ruleset is read at task 1.1
- **THEN** it refuses force pushes and admits only the merge queue's application to move the branch

#### Scenario: Someone pushes to the main branch directly

- **WHEN** a commit reaches the main branch other than through the merge queue, or the branch is moved backwards
- **THEN** this assumption is void, and the `change-flow` requirements `A person follows one change from its first build to every host running it` and `Lead time, throughput, queue wait and batch size are shown per day` lose their discharge for lead time to deploy, which then may count a deploy of a commit that does not contain the change

### Requirement: A587 — The build service starts a pull request's first build within minutes of its opening

It is true of nixbot as this fleet runs it that the forge's notification of a newly opened pull request makes the build service accept a build of it within minutes. The first build is therefore a fair stand-in for the opening of a pull request that was opened with its commits.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: to be recorded at task 1.1, by comparing the forge's opening time with the first build's acceptance for the last 20 merged pull requests.

#### Scenario: Monitored at acceptance

- **WHEN** the operator compares the forge's opening time with the first build's acceptance for 20 recent merged pull requests
- **THEN** each difference is under 10 minutes, and the operator records the largest

#### Scenario: Pull requests are opened as drafts long before their first build

- **WHEN** the comparison shows a pull request whose first build came more than 10 minutes after its opening
- **THEN** this assumption is void for that pull request, and the `change-flow` lead time from first build understates its time from opening
