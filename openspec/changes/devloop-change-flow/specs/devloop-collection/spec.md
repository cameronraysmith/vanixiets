## MODIFIED Requirements

### Requirement: Every dev-loop event is recorded once and kept for a year

Every attribute outcome the build service records, every build it finishes with its repository, every batch event the merge queue announces, every queue entry's start, batching and end with its exit reason, every alert transition, and every deploy on a collected host SHALL be kept in the dev-loop history as one dev-loop record per event, for 365 days, however often the collector reads it.
A restarted attribute's earlier outcome SHALL stay as its own dev-loop record beside the new one.

**Discharged by**: `devloop-collection-interface` requirements `The collector reads nixbot's builds and attributes through two cursor queries`, `The build table records each build's repository`, `gitea-mq's five batch messages are parsed from its journal`, `gitea-mq journals each queue entry's batch and exit`, `The collector parses gitea-mq's queue messages from its journal`, `Alert transitions are shipped from the evaluator's transition file`, `Each activation appends one deploy record`, `Each agent host's collector ships its own deploy records`, `The devloop tables are pre-created with keys, a time index and deduplication` and `Dev-loop sources are stamped and routed to their table`, resting on world assumptions `A43 — nixbot's migrations create the build and attribute columns the dev-loop copy reads, and finish times are transaction start times`, `A44 — gitea-mq announces each batch transition in one of five exact journal messages`, `A46 — GreptimeDB 1.2.1 keeps one row per key and time in a pre-created non-append table`, `A47 — The collector's sqlquery receiver resumes logs queries from the last row's tracking value`, `A65 — A store-built binary on stibnite reaches the ingress over ZeroTier` and `A584 — gitea-mq accepts each queue entry with one exact line, and all but two of its exit paths pass one function with a reason`; the daily reconcile, the on-demand container tests' overlap, delivery, queue-message and alert-transition cases, the darwin collector check's validation of stibnite's rendered collector configuration, and the operator's comparison at each collected host's first deploy or activation discharge it.

#### Scenario: The collector reads the same attribute outcome five times

- **WHEN** an attribute outcome is read on each of five consecutive reads while it is less than five minutes old
- **THEN** the dev-loop history holds one dev-loop record for it, which the container test's overlap case shows and the daily reconcile confirms on magnetite

#### Scenario: An attribute is restarted

- **WHEN** an attribute that finished yesterday is restarted today and finishes again
- **THEN** the dev-loop history holds both outcomes, and the reconcile accepts yesterday's record although the build service now keeps only the later one

#### Scenario: The build service prunes a build

- **WHEN** the build service deletes a build 90 days after it finished
- **THEN** its dev-loop records stay in the dev-loop history until they are 365 days old

#### Scenario: A host other than magnetite becomes a collected host

- **WHEN** cinnabar, and later pyrite, is first deployed with its own collector
- **THEN** the dev-loop history holds one dev-loop record for each deploy record that host had written, and the operator records that the count of its deploy records equals the count of its dev-loop records

#### Scenario: stibnite becomes a collected host

- **WHEN** stibnite is first activated with its own collector
- **THEN** the dev-loop history holds one dev-loop record for each deploy record stibnite had written, including those written before it had a collector, and the operator records that the count of its deploy records equals the count of its dev-loop records

#### Scenario: A pull request enters the queue twice

- **WHEN** a pull request enters the merge queue, leaves it because it was pushed, and enters it again
- **THEN** the dev-loop history holds two starts and one end with the exit reason pushed for it, each its own dev-loop record

#### Scenario: An info alert instance stops holding

- **WHEN** an info alert instance, which posts no resolution, stops holding long enough to end
- **THEN** the dev-loop history holds both its start and its end as alert transitions

#### Scenario: A pull request is held back by an open dependency

- **WHEN** the merge queue takes a member out of its batch because it depends on an open pull request
- **THEN** the dev-loop history holds that queue entry's end with the exit reason blocked

### Requirement: A gap in the dev-loop history reaches a person within a day

When the dev-loop history lacks a record for an event of the previous UTC day that its source on magnetite still holds, or holds a record such a source cannot account for, a failure notice SHALL reach a person by 03:00 UTC of the following day.
When the build service built a merge-queue batch on a day for which the dev-loop history holds no batch event announcing a build, a failure notice SHALL reach a person the same way.

**Discharged by**: `devloop-collection-interface` requirements `devloop-reconcile runs daily as its own reader`, `devloop-reconcile compares CI rows with nixbot every day`, `devloop-reconcile compares batch events with the journal every day`, `devloop-reconcile compares queue events and alert transitions with their sources every day` and `devloop-reconcile compares deploy records with the file and the current system`, and `telemetry-store-interface` requirement `Failure notices are posted to one topic`, resting on world assumptions `A33 — The fleet's notification service on cinnabar is reachable over ZeroTier and is the single delivery path`, `A43 — nixbot's migrations create the build and attribute columns the dev-loop copy reads, and finish times are transaction start times` and `A48 — magnetite's journal keeps gitea-mq's lines for longer than the reconcile's window`; the container tests' reconcile mutants and the operator's forced reconcile failure at deploy discharge it.

#### Scenario: A collector change stops copying cached outcomes

- **WHEN** the collector stops copying outcomes of attributes the build service took from a cache
- **THEN** the next morning's reconcile fails and a failure notice naming it and magnetite reaches a person, which the container test's cached-row mutant shows

#### Scenario: The merge queue renames a batch message

- **WHEN** the merge queue keeps building batches but no longer announces them in a message the collector reads
- **THEN** the next morning's reconcile fails on its liveness comparison, which the container test's silent-merge-queue case shows

#### Scenario: A queue entry's end is lost

- **WHEN** the merge queue's journal holds the end of a queue entry that the dev-loop history lacks
- **THEN** the next morning's reconcile fails naming the queue events, which the reconcile container test's deleted-row and corrupted-field legs show

#### Scenario: An alert transition is lost

- **WHEN** the evaluator recorded an alert transition that the dev-loop history lacks
- **THEN** the next morning's reconcile fails naming the alert transitions, which the reconcile container test's unshipped-transition leg shows

#### Scenario: Another host's deploy record is lost

- **WHEN** a deploy record that cinnabar or pyrite wrote never reaches the dev-loop history
- **THEN** no failure notice is posted, because the daily comparison samples magnetite's deploy records alone, and the gap is found only by comparing that host's deploy records with its dev-loop records

### Requirement: A deploy can be attributed to the commits that built it

Each deploy on a collected host SHALL leave a dev-loop record naming the host, the closure it activated, the closure it replaced, if any, and the time; a deploy whose closure the build service never passed SHALL be recognisable as such.
A deploy SHALL be tied to a commit only through an attribution entry, and a deploy that changed a closure with none SHALL be recognisable as an unattributed deploy.

**Discharged by**: `devloop-collection-interface` requirements `Each activation appends one deploy record`, `The x86_64-linux NixOS machine checks carry the deploy-record snippet` and `A deploy's commit is read only from an attribution entry`, resting on world assumptions `A49 — NixOS and nix-darwin run activation snippets before the current system is relinked` and `A586 — The main branch moves only forward, and only through the merge queue`; the machine-check obligation with its negative control, the reconcile's current-system comparison, the container test's switch case, and the dashboard container test's expectation case over a hold, a convergence and an unattributed activation discharge it.

#### Scenario: magnetite is deployed

- **WHEN** magnetite is deployed from a commit the build service passed
- **THEN** exactly one new dev-loop record names magnetite, the new closure and the replaced one, and joining its closure with the build service's passed outputs for magnetite's system yields that commit, which the operator records

#### Scenario: A machine's configuration loses the snippet

- **WHEN** the configuration of a machine whose build-time check the build service runs is evaluated without the deploy-record snippet
- **THEN** that machine's build-time check fails, which the obligation's negative control shows. This blocks a merge for the five x86_64-linux NixOS machines; for the others the snippet's presence is shown once, when it is introduced

#### Scenario: magnetite boots

- **WHEN** magnetite boots
- **THEN** a dev-loop record names magnetite and its closure with no replaced closure, which marks it as a boot rather than a deploy

#### Scenario: A deploy follows a development hold

- **WHEN** a host's deploy record holds a development hold naming a commit and a closure, and a later deploy on that host activates that closure before the hold ends
- **THEN** that deploy is attributed to the hold's commit

#### Scenario: Two commits share a closure

- **WHEN** two commits produce the same closure for a host and only one of them is named by an attribution entry
- **THEN** the deploy is attributed to the named commit only
