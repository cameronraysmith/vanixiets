## ADDED Requirements

### Requirement: A converging host comes to run the newest vetted commit by itself

After a merged commit becomes a vetted commit, every converging host that is reachable, not under a development hold and not waiting for a push SHALL come to run that commit's configuration by convergence, without the operator or any requester deploying it, once its wave is open. Today the converging hosts are cinnabar, pyrite, rosegold and argentum.

**Discharged by**: `fleet-convergence-interface` requirements `Only the advance effect moves the deploy branch, and only forward`, `Each converging host runs comin on the deploy branch and builds nothing` and `The gate accepts a generation only when every rule holds`.

#### Scenario: a merge reaches pyrite without a deploy
- **WHEN** a pull request merges, the build service builds every host's configuration at the merged commit, and pyrite is awake and unheld in an open wave
- **THEN** pyrite runs that commit's configuration within one poll interval plus its evaluation and settle period, and its deploy record attributes the commit to convergence

### Requirement: Only vetted commits are converged to

A converging host SHALL take a configuration by convergence only from a vetted commit, and SHALL refuse a commit that the deploy signing key did not vouch for, or whose configuration for that host the build service did not build under the required checks.

**Discharged by**: `fleet-convergence-interface` requirements `Only the advance effect moves the deploy branch, and only forward` and `The deploy head is signed by the deploy signing key and nothing else is accepted`.

#### Scenario: an unsigned commit appears where hosts look
- **WHEN** a commit not vouched for by the deploy signing key becomes the newest commit hosts follow
- **THEN** no converging host takes its configuration, and the refusal is announced

#### Scenario: a merge whose build failed
- **WHEN** a merged commit's build fails for any host
- **THEN** that commit never becomes a vetted commit, and no host converges to it

### Requirement: A host never converges to an older commit than the one it runs

A converging host SHALL NOT take by convergence a commit that the commit it last ran, by convergence or by a deploy through the deployer, already contains in its history.

**Discharged by**: `fleet-convergence-interface` requirements `The gate accepts a generation only when every rule holds` and `The gate refuses a backward commit`.

#### Scenario: a session deployed a newer merged commit
- **WHEN** a requester has deployed cinnabar at a merged commit newer than the newest vetted commit, and the hold has been released
- **THEN** cinnabar keeps that configuration until a vetted commit containing that commit exists

### Requirement: A host builds nothing to converge

A converging host SHALL take its configuration only from the binary cache, and SHALL stop and announce the stop when a part of that configuration is missing there, rather than build it.

**Discharged by**: `fleet-convergence-interface` requirements `Each converging host runs comin on the deploy branch and builds nothing` and `comin's builds cannot compile`.

#### Scenario: the binary cache lacks a part
- **WHEN** a vetted commit's configuration for rosegold needs a build output the binary cache does not hold
- **THEN** rosegold keeps its configuration, builds nothing, and the stop is announced naming rosegold

### Requirement: A development hold pauses convergence on its host

While a development hold on a host is neither released nor expired, that host SHALL NOT change configuration by convergence. Every held host SHALL be reported once a day with the person who set the hold, the commit they deployed and when the hold expires.

**Discharged by**: `fleet-convergence-interface` requirements `The hold and convergence lines in the deploy record`, `The gate refuses during an active hold` and `Outcomes are posted to fleet-converge`.

#### Scenario: a session holds pyrite during development
- **WHEN** a requester deploys pyrite through the deployer, which sets a development hold expiring in 24 hours, and a vetted commit appears an hour later
- **THEN** pyrite keeps the requester's configuration, and the daily report lists pyrite as held by that requester

#### Scenario: the hold expires
- **WHEN** that hold expires without being released
- **THEN** pyrite converges to the newest vetted commit it may take, as if never held

### Requirement: A host that was away converges when it returns

A converging host that was unreachable while one or more vetted commits appeared SHALL converge to the newest of them once it is reachable again, without anyone deploying it.

**Discharged by**: `fleet-convergence-interface` requirement `Each converging host runs comin on the deploy branch and builds nothing`, resting on the world assumption that laptops are often unreachable.

#### Scenario: argentum wakes after three merges
- **WHEN** argentum wakes after being suspended across three vetted commits
- **THEN** argentum converges once, to the newest of them, and not to the two older ones

### Requirement: A laptop's configuration is not changed under a person using it

A converging laptop SHALL change configuration by convergence only after an inactivity of at least 30 minutes while drawing from mains power, and SHALL NOT change it while a person is operating it. A converging host that is not a laptop SHALL switch as soon as its other rules allow.

**Discharged by**: `fleet-convergence-interface` requirement `The gate accepts on a laptop only when idle on AC power`.

#### Scenario: janettesmith is working on rosegold
- **WHEN** a vetted commit appears while janettesmith is typing at rosegold
- **THEN** rosegold keeps its configuration until it has seen 30 minutes of inactivity on mains power

#### Scenario: cinnabar
- **WHEN** a vetted commit appears and cinnabar's wave is open
- **THEN** cinnabar switches without waiting for inactivity

### Requirement: Convergence proceeds in waves and halts on a failure

The converging hosts SHALL be ordered in waves, and a host SHALL converge to a vetted commit only after every reachable host of the earlier waves converged to it and stayed healthy for the soak period. A host of an earlier wave that is unreachable SHALL delay later waves for at most 24 hours. A failed health check in any wave SHALL stop the commit reaching later waves.

**Discharged by**: `fleet-convergence-interface` requirement `Waves are refs advanced by a scheduled effect`.

#### Scenario: pyrite fails its health check
- **WHEN** pyrite, in the first wave, converges to a vetted commit and fails its health check
- **THEN** cinnabar, rosegold and argentum do not converge to that commit, and the halt is announced at high priority

### Requirement: A host that fails its health check after converging returns to its previous configuration

When a converging host fails its health check after a convergence, or stops answering before the check confirms it, it SHALL return to the configuration it ran before, without a person, and SHALL NOT converge to that commit again.

**Discharged by**: `fleet-convergence-interface` requirements `The watcher is armed before every convergence and confirmed only by a passing health check`, `The health check reads the running closure, failed units, the forge, the cache and the collector`, `A failed health check rolls the host back and rejects the commit` and `The gate refuses a rejected commit`.

#### Scenario: a service fails on cinnabar after converging
- **WHEN** a service on cinnabar has failed at the end of the settle period after a convergence
- **THEN** cinnabar returns to its previous configuration, its deploy record says so, the rollback is announced at high priority, and cinnabar takes the next vetted commit only

### Requirement: A commit that needs a host's secrets sent first waits for a push deploy

When a vetted commit changes a secret of a converging host that only a deploy by the operator's tooling sends, that host SHALL NOT converge to it until such a deploy of that host has happened after the commit, and SHALL be reported as waiting for one.

**Discharged by**: `fleet-convergence-interface` requirements `Needs-Push trailers name the hosts whose push-only secrets changed` and `The gate refuses a commit that needs a push until one happened`.

#### Scenario: pyrite's disk key changes
- **WHEN** a vetted commit changes pyrite's disk encryption key
- **THEN** pyrite keeps its configuration and is reported as waiting for a push, until the operator deploys pyrite

### Requirement: Every convergence outcome is recorded and announced, and a host left behind raises an alert

Every convergence, refusal lasting over an hour, rollback, hold and wait for a push SHALL be recorded on its host and posted to the notification service. A converging host that reports to the telemetry store, is neither held nor waiting for a push, and has not converged to the newest vetted commit SHALL raise an alert after 2 hours if it is not a laptop, or after 24 hours of reporting if it is a laptop.

**Discharged by**: `fleet-convergence-interface` requirements `The hold and convergence lines in the deploy record`, `Outcomes are posted to fleet-converge`, `advance-deploy records the deploy head in the telemetry store` and `ConvergenceBehind fires for a reporting, unheld host behind deploy`.

#### Scenario: cinnabar is stuck
- **WHEN** cinnabar reports to the telemetry store, is unheld, and has not converged to a vetted commit made 3 hours earlier
- **THEN** an alert names cinnabar and the vetted commit it lacks

### Requirement: Convergence and a push deploy of the same host never overlap

A converging host SHALL NOT change configuration by convergence while a deploy of it through the deployer is in progress, and the deployer SHALL NOT start activating a host while that host is converging.

**Discharged by**: `fleet-convergence-interface` requirement `The gate and the deployer exclude each other on a host`.

#### Scenario: a request arrives while pyrite is converging
- **WHEN** a requester asks for pyrite while pyrite is part way through a convergence
- **THEN** the deploy begins only after the convergence ended, and pyrite then stays held
