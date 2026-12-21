## ADDED Requirements

### Requirement: A converging host comes to run the newest vetted commit by itself

After the operator releases a merged commit, which makes it a vetted commit, every converging host that is reachable, not under a development hold, not waiting for a push deploy and holding the machine key that commit names for it SHALL come to run that commit's configuration by convergence, without the operator or any requester deploying it to that host, once its wave is open. Today the converging hosts are cinnabar, pyrite, rosegold, argentum and magnetite.

**Discharged by**: `fleet-convergence-interface` requirements `Only the advance effect moves the deploy branch, and only forward`, `Each converging host runs comin on the deploy branch and builds nothing` and `The gate accepts a generation only when every rule holds`.

#### Scenario: a release reaches pyrite without a deploy
- **WHEN** a pull request merges, the build service builds every host's configuration at the merged commit, the operator releases that commit, and pyrite is awake and unheld in an open wave
- **THEN** pyrite runs that commit's configuration within one poll interval plus its evaluation and settle period, and its deploy record attributes the commit to convergence

### Requirement: A merge alone changes no host

A merge to `main` SHALL NOT by itself run as root on any host: a host SHALL take a merged commit by convergence only after a release, an act of the operator that a session of a workstation account cannot perform. No host SHALL converge from `main` unattended, and this requirement names no host as an exception.

**Reason**: the operator decided this on 2026-12-17 as a ceiling, a rule with no stated exception. A test host could later be named as one; naming it is a change to this requirement.

**Discharged by**: `fleet-convergence-interface` requirements `comin accepts only heads signed by the operator's steering keys`, `No effect holds a signing key`, `A release is one steering-key signature on one deploy commit` and `Only the advance effect moves the deploy branch, and only forward`, resting on the world assumption that a steering key signs only with its security key's PIN and a touch (A731).

#### Scenario: merges that nobody releases
- **WHEN** three pull requests merge and the build service builds every host's configuration at each, and the operator releases none of them
- **THEN** no converging host changes configuration by convergence, however long it waits, and no host is reported as left behind

#### Scenario: a session pushes a commit of its own
- **WHEN** a session of a workstation account, holding that account's files and forge credentials, pushes a commit that no steering key signed to a branch hosts follow or to the branch releases are handed in on
- **THEN** no converging host takes its configuration

### Requirement: Only vetted commits are converged to

A converging host SHALL take a configuration by convergence only from a vetted commit, and SHALL refuse a commit that no steering key of the operator signed, or whose configuration for that host the build service did not build under the required checks.

**Discharged by**: `fleet-convergence-interface` requirements `Only the advance effect moves the deploy branch, and only forward`, `advance-deploy proposes each built main commit, unsigned`, `comin accepts only heads signed by the operator's steering keys` and `A head on deploy that is no release raises a warning`.

#### Scenario: an unsigned commit appears where hosts look
- **WHEN** a commit that no steering key of the operator signed becomes the newest commit hosts follow
- **THEN** no converging host takes its configuration, each keeps the configuration it runs, and a warning names that commit

#### Scenario: a merge whose build failed
- **WHEN** a merged commit's build fails for any host
- **THEN** that commit never becomes a vetted commit, and no host converges to it

### Requirement: A host never converges to an older commit than the one it runs

A converging host SHALL NOT take by convergence a commit that the commit it last ran, by convergence or by a deploy through the deployer, already contains in its history. A converging host whose deploy record ties it to no merged commit SHALL take none by convergence until a push deploy ties it to one, and SHALL be reported as waiting for a push deploy.

**Discharged by**: `fleet-convergence-interface` requirements `The gate accepts a generation only when every rule holds`, `The gate refuses a backward commit`, `The gate refuses a host with no attributed commit until a push deploy attributes one` and `The daily list says what each waiting host waits for`.

#### Scenario: a session deployed a newer merged commit
- **WHEN** a requester has deployed cinnabar at a merged commit newer than the newest vetted commit, and the hold has been released
- **THEN** cinnabar keeps that configuration until a vetted commit containing that commit exists

#### Scenario: pyrite is reinstalled
- **WHEN** pyrite is reinstalled, so that its deploy record ties it to no merged commit, and a vetted commit appears
- **THEN** pyrite keeps its configuration and is reported as waiting for a push deploy, until a push deploy of pyrite

### Requirement: A host builds nothing to converge

A converging host SHALL take its configuration only from the binary cache, and SHALL stop and announce the stop when a part of that configuration is missing there, rather than build it.

**Discharged by**: `fleet-convergence-interface` requirements `Each converging host runs comin on the deploy branch and builds nothing` and `comin's builds cannot compile`.

#### Scenario: the binary cache lacks a part
- **WHEN** a vetted commit's configuration for rosegold needs a build output the binary cache does not hold
- **THEN** rosegold keeps its configuration and builds nothing, and once its holding time has passed the alert for a host left behind names rosegold

### Requirement: A development hold pauses convergence on its host

While a development hold on a host is neither released nor expired, that host SHALL NOT change configuration by convergence. Every held host SHALL be reported once a day with the person who set the hold, the commit they deployed and when the hold expires.

**Discharged by**: `fleet-convergence-interface` requirements `The deploy record's line kinds`, `Hold, release and waiting lines`, `The gate refuses during an active hold` and `Outcomes are posted to fleet-converge`.

#### Scenario: a session holds pyrite during development
- **WHEN** a requester deploys pyrite through the deployer, which sets a development hold expiring in 24 hours, and a vetted commit appears an hour later
- **THEN** pyrite keeps the requester's configuration, and the daily report lists pyrite as held by that requester

#### Scenario: the hold expires
- **WHEN** that hold expires without being released
- **THEN** pyrite converges to the newest vetted commit it may take, as if never held

### Requirement: A hold lasts a day unless asked for longer, and ends only on release or expiry

A development hold SHALL last 24 hours unless its requester asks for up to 72. It SHALL end only by a release from the requesting session or the person steering, or by expiry; a merged commit SHALL NOT end it, since a merge does not mean the person is done on that host. A person's hand deploy SHALL set a 24-hour hold that only the steering key, its expiry, or that deploy failing without activating ends, and that no agent session SHALL deploy over.

**Discharged by**: `fleet-convergence-interface` requirements `A hold lasts 24 hours unless its requester asks for up to 72`, `Only the requesting session or the person steering releases a hold`, `A deploy waits out a hand hold`, `A merged commit does not release a hold`, `A hand deploy holds its host` and `A failed hand deploy releases its hold unless it activated`.

#### Scenario: a merge during a session's hold
- **WHEN** a session holds pyrite and a vetted commit containing the session's work appears
- **THEN** pyrite keeps the session's configuration until the session releases the hold or it expires

#### Scenario: another session tries to release
- **WHEN** a second session of the same person asks to release that hold
- **THEN** the hold stays

#### Scenario: the person steering deploys by hand
- **WHEN** the person steering deploys cinnabar by hand from a workstation
- **THEN** cinnabar keeps that configuration for 24 hours unless released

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

The converging hosts SHALL be ordered in waves: pyrite and argentum, then cinnabar, then rosegold, then magnetite. A host SHALL converge to a vetted commit only after every reachable host of the earlier waves converged to it and stayed healthy for 2 hours, not counting an observing host. An unreachable host of an earlier wave SHALL delay later waves for at most 24 hours. A failed health check in any wave SHALL stop the commit reaching later waves.

**Discharged by**: `fleet-convergence-interface` requirements `Waves are refs advanced by a scheduled effect`, `The wave observations are written on magnetite from the store`, `The waves are pyrite and argentum, cinnabar, rosegold, magnetite`, `magnetite is alone in the last wave` and `An observe-only host neither holds its wave nor raises ConvergenceBehind`.

#### Scenario: pyrite fails its health check
- **WHEN** pyrite, in the first wave, converges to a vetted commit and fails its health check
- **THEN** cinnabar, rosegold and magnetite do not converge to that commit, and pyrite's rejection is announced at high priority

#### Scenario: cinnabar waits for both platforms
- **WHEN** pyrite converged to a vetted commit an hour ago and argentum converged to it three hours ago
- **THEN** cinnabar does not converge to it until pyrite has stayed healthy for 2 hours

#### Scenario: argentum sleeps through a merge
- **WHEN** pyrite converged to a vetted commit and stayed healthy, and argentum has been suspended since before the commit appeared
- **THEN** cinnabar converges to it no later than 24 hours after pyrite's soak ended, and argentum is reported as unreachable

#### Scenario: argentum is an observing host
- **WHEN** pyrite converged to a vetted commit and stayed healthy for 2 hours, and argentum is an observing host
- **THEN** cinnabar converges to it without waiting for argentum

#### Scenario: magnetite comes last
- **WHEN** a vetted commit appears and every other converging host converged to it and stayed healthy for 2 hours
- **THEN** only then may magnetite converge to it

### Requirement: The build host does not change configuration under running builds

magnetite, where the build service runs, SHALL NOT change configuration by convergence while the build service has builds pending or running.

**Discharged by**: `fleet-convergence-interface` requirement `The gate on magnetite refuses while nixbot has builds pending or running`.

#### Scenario: a merge queue batch is building
- **WHEN** magnetite's wave is open for a vetted commit while the build service is building the next batch
- **THEN** magnetite keeps its configuration until the build service has nothing pending or running, and then converges

### Requirement: A host that fails its health check after converging returns to its previous configuration

When a converging host fails its health check after a convergence, or stops answering before the check confirms it, it SHALL return to the configuration it ran before, without a person, and SHALL NOT converge to that commit again.

**Discharged by**: `fleet-convergence-interface` requirements `The watcher is armed before every convergence and confirmed only by a passing health check`, `The watcher takes one local verdict, from root, for the id it watches`, `The health check reads the running closure, failed units, the forge, the cache and the collector`, `A failed health check rolls the host back and rejects the commit` and `The gate refuses a rejected commit`.

#### Scenario: a service fails on cinnabar after converging
- **WHEN** a service on cinnabar has failed at the end of the settle period after a convergence
- **THEN** cinnabar returns to its previous configuration, its deploy record says so, the rollback is announced at high priority, and cinnabar takes the next vetted commit only

### Requirement: A host does not converge to a commit that names a machine key it does not hold

A converging host SHALL NOT take by convergence a vetted commit that names for it a machine key it does not hold. It SHALL be reported as waiting for its machine key, and SHALL converge without a deploy once the operator has installed that key on it. Convergence SHALL send a host no secret and no key.

**Discharged by**: `fleet-convergence-interface` requirements `The gate refuses a commit naming a machine key the host does not hold`, `The machine-key rule reads only the key file and the commit`, `No converging host declares a secret that only an upload delivers` and `The daily list says what each waiting host waits for`, resting on `world-assumptions` A593.

#### Scenario: cinnabar's machine key is replaced
- **WHEN** the operator replaces cinnabar's machine key, so that cinnabar holds the new key beside the earlier one before the commit that names the new key is merged, and that commit becomes a vetted commit
- **THEN** cinnabar converges to it as to any other vetted commit, with no wait and no deploy

#### Scenario: a commit names a key rosegold does not hold
- **WHEN** a vetted commit names for rosegold a machine key that rosegold does not hold
- **THEN** rosegold keeps its configuration and is reported as waiting for its machine key until the operator installs that key on rosegold, and rosegold then converges

#### Scenario: pyrite's disk key changes
- **WHEN** a vetted commit changes pyrite's disk encryption key
- **THEN** pyrite converges to it as to any other vetted commit, since no deploy sends that key and pyrite's disk takes it at install only

### Requirement: Every convergence outcome is recorded and announced

Every convergence, refusal lasting over an hour, rollback, hold, wait for a push deploy and wait for a machine key SHALL be recorded on its host and posted to the notification service.

**Discharged by**: `fleet-convergence-interface` requirements `The deploy record's line kinds`, `The telemetry store keeps every field of the deploy record` and `Outcomes are posted to fleet-converge`.

#### Scenario: a rollback is announced
- **WHEN** cinnabar rolls back after a convergence
- **THEN** its deploy record holds the rejection, and the notification service carries one high-priority post naming cinnabar and the commit

### Requirement: Each host's convergence is shown in one place

Each converging host's running configuration, the merged commit it matches, how many merges it is behind, its hold, any wait for a push deploy or for its machine key and its host agent's last results SHALL be shown in one place.

**Discharged by**: `fleet-convergence-interface` requirements `The activation line names the system profile generation`, `The commit a host runs is read from its deploy record and nixbot's build outputs`, `A host's main pushes behind are counted from nixbot's build outputs`, `The fleet collector scrapes comin on loopback` and `The fleet-convergence dashboard shows each host's convergence`.

#### Scenario: rosegold is two merges behind
- **WHEN** rosegold runs the configuration of a merged commit and two later merges have been built since
- **THEN** the one place shows rosegold, that commit, two merges behind, and rosegold's hold and agent results

### Requirement: A host left behind raises an alert

A converging host that reports to the telemetry store, is neither held nor waiting for a push deploy or for its machine key, and does not run the configuration of the newest vetted commit its wave has had time to take SHALL raise an alert, after 2 hours per wave if it is not a laptop, or after 24 hours of reporting if it is a laptop.

**Discharged by**: `fleet-convergence-interface` requirements `ConvergenceBehind fires for a reporting, unheld host whose system is behind its wave's target` and `ConvergenceBehind's target follows the host's wave`.

#### Scenario: cinnabar is stuck
- **WHEN** cinnabar, in the second wave, reports to the telemetry store, is unheld, and has not converged to a vetted commit made 5 hours earlier
- **THEN** an alert names cinnabar and the vetted commit it lacks

#### Scenario: built merges await a release
- **WHEN** every converging host runs the configuration of the newest vetted commit, and two later merges were built 30 hours ago and not released
- **THEN** no alert names a host

### Requirement: Convergence and a push deploy of the same host never overlap

A converging host SHALL NOT change configuration by convergence while a deploy of it through the deployer is in progress, and the deployer SHALL NOT start activating a host while that host is converging.

**Discharged by**: `fleet-convergence-interface` requirements `The gate and the deployer exclude each other on a host` and `A hand deploy waits for comin to be idle`.

#### Scenario: a request arrives while pyrite is converging
- **WHEN** a requester asks for pyrite while pyrite is part way through a convergence
- **THEN** the deploy begins only after the convergence ended, and pyrite then stays held
