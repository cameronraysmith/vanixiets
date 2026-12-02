## ADDED Requirements

### Requirement: The change-flow view file replaces the dev-loop view file

`modules/nixos/perses/resources/` SHALL hold `dashboard-change-flow.json`, with `metadata.name: change-flow`, `metadata.project: fleet` and display name "Change flow", and SHALL NOT hold `dashboard-devloop.json`.

**Discharged by**: `checks.x86_64-linux.perses-config`'s lint of the renamed view and `vmTests.x86_64-linux.perses-greptimedb`'s views case, which finds the provisioned set exactly the committed views.

#### Scenario: The old view is provisioned again

- **WHEN** a mutant restores `dashboard-devloop.json` beside the new file
- **THEN** the container test's provisioned-set case fails

### Requirement: The dev-loop view's address redirects to the change-flow view

magnetite's dashboard vhost SHALL hold one location, `= /projects/fleet/dashboards/devloop`, returning 301 to `/projects/fleet/dashboards/change-flow$is_args$args` on the same host. The serving predicate in `modules/nixos/perses.nix` SHALL accept that location and refuse any other location returning a redirect.

**Discharged by**: `checks.x86_64-linux.perses-config`, its predicate cases and redirect mutant, resting on world assumption `A58 — Perses 0.55.1 removes its write routes in read-only mode, proxies with the stored credential and fixed headers, and refreshes a session without depending on the identity provider's answer`.

#### Scenario: A redirect to another host is configured

- **WHEN** the predicate is evaluated over a vhost whose `devloop` location redirects to another hostname
- **THEN** it returns a failure naming the location

#### Scenario: The old address is requested after deploy

- **WHEN** the operator requests `/projects/fleet/dashboards/devloop` on magnetite's dashboard hostname
- **THEN** the answer is 301 with `Location` naming `/projects/fleet/dashboards/change-flow`

### Requirement: Every panel query returns its fixture's expected values

`vmTests.x86_64-linux.perses-greptimedb` SHALL write a `devloop` fixture and compare each change-flow query's rows, run through `greptimedb-sql` with `$__from` and `$__to` substituted, with an `expected` map rendered beside the fixture and keyed by `<panel>/<query index>`. A query without an entry SHALL fail evaluation, and the test SHALL stay in class `small`.

**Discharged by**: the test, run on demand on pyrite before magnetite's deployment; it does not gate, so it is evidence only when run.

#### Scenario: The fixture covers every query

- **WHEN** the fixture is written
- **THEN** every query of the change-flow view returns at least one row, and every query binned with `date_bin` returns at least two bins

#### Scenario: The fixture tells the joins apart

- **WHEN** the fixture's rows are read
- **THEN** pull-request numbers and batch numbers come from disjoint ranges; an `sciexp/ironstar` build carries the same `pr_number` as a vanixiets pull request at an earlier time; a pull-request build carrying no number is found through its queued head, and a merge-queue build builds a queued head; after a landing S, a host deploys an earlier landing's commit and never S's own commit, and then a later landing's commit; a converging host takes only the earliest landing, so later pull requests are not on every converging host; a host deploys a stack merge's commit that no landing announced; a bisected batch lands in two parts; there are two closure-changing deploys on one host within two hours, an alert on another host, one 2 h + 1 s after a deploy, one before a deploy, an info alert, one that fired in the 24 h before the deploy, and one from `RuleSignalMissing`; one day has two restored alerts of different durations; a hold is released, one expires, and one is never followed by its activation; a host converges on a closure it activated before another activation; and a convergence line carries no commit

#### Scenario: A query's join is broken

- **WHEN** a mutant in the case's `MUTANTS` table, one per join or predicate in `devloop-ingest.nix`'s form, replaces that join or predicate, such as joining `mq_event` to `batch_event` on the oldest landing instead of the newest at or before the exit
- **THEN** that mutant's rows differ from the expected rows of its query, such as `lead-build-to-land/0`, and the case reports it rejected; a mutant whose rows equal the expected rows fails the case as accepted

#### Scenario: A panel gains a query without an expectation

- **WHEN** a query is added to the view without an entry in `expected`
- **THEN** the test fails to evaluate, naming the query

#### Scenario: A guarantee about rendering is sought

- **WHEN** someone asks whether a passing case shows that a chart draws the expected values
- **THEN** the answer is no: the case reads the datasource, not the chart, and production rows may have shapes the fixture lacks
