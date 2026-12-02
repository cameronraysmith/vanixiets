## ADDED Requirements

### Requirement: A person follows one change from its first build to every host running it

An admitted person SHALL be able to read, for each pull request landed in a chosen range, one row of the change-flow view giving each stage of its flow, from its first build to the attributed deploys of commits containing it, all from the dev-loop history.
A host with no attributed deploy of a commit containing the change SHALL be shown as not having run it, never estimated from closures.

**Discharged by**: `fleet-dashboard-interface` requirement `Every panel query returns its fixture's expected values` and `devloop-collection-interface` requirement `The collector parses gitea-mq's queue messages from its journal`, resting on world assumptions `A585 — gitea-mq journals a fast-forward landing's commit before it ends the queue entries that landing landed`, `A586 — The main branch moves only forward` and `A587 — The build service builds each pull request's head commit, at times long after its opening`; the container test's expectation case and the operator's recorded walk of three landed pull requests one week after deploy discharge it.

#### Scenario: A row is read

- **WHEN** a person reads the row of a landed pull request
- **THEN** it gives the pull request's first build, the start of its last queue entry, its batch and the batch's formation, its landing and landed commit, the first attributed deploy on each host of a commit containing it, and the time by which every host with an attributed deploy in the range ran a commit containing it

#### Scenario: Two pull requests land in one batch

- **WHEN** two pull requests are batched together, the batch lands once, and a host's attribution entry later names the landed commit
- **THEN** both rows show the same batch, landed commit and deploy on that host, each with its own first build and queue entry

#### Scenario: A bisected batch lands in two parts

- **WHEN** a batch is bisected and lands its first half, then its second half
- **THEN** each pull request's row shows the landed commit of the part that landed it

#### Scenario: A pull request's first build carries no pull request number

- **WHEN** the build service built a pull request's head commit with no pull request number on the build or its attribute outcomes, and the merge queue later recorded that commit as the pull request's head at enqueue
- **THEN** the row's first build is that build, and it reads as when the build service first built the pull request, not when the pull request was opened

#### Scenario: A host deploys a later commit

- **WHEN** a host's first attributed deploy after a change's landing is of a commit landed later
- **THEN** that deploy counts as the host running the change

#### Scenario: The change does not alter a host's closure

- **WHEN** a landed change leaves a host's closure as it was
- **THEN** its landing-to-deploy on that host runs until that host's next attributed deploy of a commit landed at or after it, which a person reads as the time until the host next took any change, not as time spent deploying this one

#### Scenario: A host deploys a commit no landing announced

- **WHEN** a host's attributed deploy is of a commit that no fast-forward landing announced, such as the forge's commit for a stack merge or a commit pushed to the main branch directly
- **THEN** that deploy counts for no change's lead time, and the view counts it per day among attributed deploys whose commit is not a landed commit

#### Scenario: A host deploys without an attribution entry

- **WHEN** a host's closure changes with no attribution entry tying the deploy to a commit
- **THEN** the change's row does not count that host as running it, and the deploy is counted among the unattributed deploys

### Requirement: Lead time, throughput, queue wait and batch size are shown per day

The change-flow view SHALL show, per day of a chosen range and counting only this repository's builds, the throughput, lead time, queue wait and batch size of changes.

**Discharged by**: `fleet-dashboard-interface` requirement `Every panel query returns its fixture's expected values` and `devloop-collection-interface` requirement `The build table records each build's repository`, resting on world assumptions `A44 — gitea-mq announces each batch transition in one of five exact journal messages`, `A585 — gitea-mq journals a fast-forward landing's commit before it ends the queue entries that landing landed` and `A586 — The main branch moves only forward`.

#### Scenario: The measures are read

- **WHEN** a person reads the view over a week
- **THEN** each day shows pull requests landed, batches, landed commits and deploys that changed a closure per host; the 50th and 90th percentiles of first build to landing, last queue entry to landing, landing to the first attributed deploy per host, and landing to the last converging host that took the change, with the pull requests not yet on every converging host counted beside them; the queue wait of pull-request-lane builds' first attempts against a one-hour objective, of queue entries until their batch formed, and formation-to-land; and the mean and largest batch at formation and the pull requests per landing

#### Scenario: A converging host has not taken a change

- **WHEN** a pull request landed after a converging host's last convergence in the range
- **THEN** its landing-to-last-host time is counted over the converging hosts that took it, and it is counted among the pull requests not yet on every converging host

#### Scenario: Another repository's pull request builds

- **WHEN** the build service builds a pull request of another repository, with a known repository, with the same number as one of this repository's pull requests
- **THEN** neither the queue wait nor any lead time counts that build

#### Scenario: A build whose repository was not recorded

- **WHEN** a build finished before the oldest build the build service still keeps, so its dev-loop record was stored without a repository
- **THEN** it is counted under the repository its attribute outcomes name, which the one-time classification wrote onto it; a build with no attribute outcome to name one is unknown, left out of every per-repository panel, and counted in the view's panel of builds per repository

#### Scenario: The classification has not run

- **WHEN** a build's dev-loop record still carries no repository
- **THEN** no per-repository panel counts it as this repository's

#### Scenario: A day without landings

- **WHEN** no batch landed on a day in the range
- **THEN** that day shows no lead-time bar rather than a zero

### Requirement: Failure and retry rates, change failure rate and time to restore are shown per day

The change-flow view SHALL show, per day of a chosen range, how often builds, queue entries, batches and deploys failed or were retried, the change failure rate over deploys that changed a closure, and the time to restore of those change failures.

**Discharged by**: `fleet-dashboard-interface` requirement `Every panel query returns its fixture's expected values` and `fleet-alerting-interface` requirement `The evaluator computes an alert transition for every instance that fires or resolves`, resting on world assumption `A586 — The main branch moves only forward`.

#### Scenario: The measures are read

- **WHEN** a person reads the view over a week
- **THEN** each day shows the share of finished builds that failed per lane without cancelled builds, the checks that failed with their build counts, builds rerun, pull requests that entered the queue more than once, queue entries ended per exit reason other than landing, batches bisected or flaky, rejections per host, the change failure rate, and the 50th percentile and largest time to restore

#### Scenario: An alert fires after a deploy

- **WHEN** a warning alert instance starts firing on a host 30 minutes after a deploy changed that host's closure, and resolves 20 minutes later
- **THEN** that day's change failure rate counts the deploy as a change failure, and the time to restore counts 20 minutes

#### Scenario: Two deploys precede one alert

- **WHEN** a host has two deploys that changed its closure 40 and 10 minutes before an alert instance starts firing there
- **THEN** only the later deploy counts as a change failure

#### Scenario: Alerts that do not count

- **WHEN** an alert instance starts firing on a host two hours and one second after its last deploy, or on another host, or is of info severity, or reports the alerting path itself, or had fired with the same rule and labels in the 24 hours before the deploy
- **THEN** no deploy counts as a change failure for it

#### Scenario: A rule with a long holding time

- **WHEN** an alert rule's holding time is two hours or more
- **THEN** no instance of it can count toward a change failure, because it cannot start firing within two hours of a deploy that preceded its condition

#### Scenario: The merge queue's own builds are cancelled

- **WHEN** the build service cancels merge-queue builds because the batch landed first
- **THEN** the failure share for the merge-queue lane does not count them

#### Scenario: A build's lane is decided

- **WHEN** a build builds a merge-queue batch, or else carries a pull request number on itself or on an attribute outcome, or builds a commit the merge queue recorded as a pull request's head, or none of these
- **THEN** it counts in the merge-queue lane, the pull-request lane, the pull-request lane, or the main lane respectively, so a batch build of a single pull request's head is a merge-queue build; the main lane holds direct pushes to the main branch and any pull-request build that carries no number and was never enqueued, which the panel's description names
