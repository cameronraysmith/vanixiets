## ADDED Requirements

### Requirement: A converging host comes to run the newest vetted commit by itself

After the operator releases a merged commit, which makes it a vetted commit, every converging host that is reachable, not under a development hold, not waiting for a push deploy and holding the machine key that commit names for it SHALL come to run that commit's configuration by convergence, without the operator or any requester deploying it to that host, once its wave is open.

**Scope**: five hosts are planned to converge: pyrite, cinnabar, magnetite, argentum and rosegold. This change's work ends when the first three converge, in that order. argentum and rosegold are enrolled later, if the operator decides so, and until then they are not converging hosts.

**Discharged by**: `fleet-convergence-interface` requirements `Only the advance effect moves the deploy branch, and only forward`, `Each converging host runs comin on the deploy branch and builds nothing` and `The gate accepts a generation only when every rule holds`.

#### Scenario: a release reaches pyrite without a deploy
- **WHEN** a pull request merges, the build service builds every host's configuration at the merged commit, the operator releases that commit, and pyrite is awake and unheld in an open wave
- **THEN** pyrite runs that commit's configuration within one poll interval plus its evaluation and settle period, and its deploy record attributes the commit to convergence

### Requirement: A merge alone changes no host

A merge to `main` SHALL NOT by itself run as root on any host: a host SHALL take a merged commit by convergence only after a release, an act of the operator that a session of a workstation account cannot perform. No host SHALL converge from `main` unattended, and this requirement names no host as an exception.

**Reason**: the operator decided this on 2026-12-17 as a ceiling, a rule with no stated exception. A test host could later be named as one; naming it is a change to this requirement. On 2026-12-23 he decided that the rule also covers a deploy through the deployer, which the `fleet-deploy-delegation` requirement `The deployer deploys only what the operator has released` states. The operator's own hand deploy, made under a root key, is his act and no exception.

**Limit**: the act is entering the PIN of a steering key. The release command also asks for a touch of the security key, but comin at the locked revision does not check that a signature was made with one (A401), so a release could probably be signed by whoever holds the PIN while the key is plugged in. That follows from reading the source and was not tried on the operator's keys. Whether every host should check for the touch is undecided and the operator's.

**Discharged by**: `fleet-convergence-interface` requirements `comin accepts only heads signed by the operator's steering keys`, `No effect holds a signing key`, `A release is one steering-key signature on one deploy commit` and `Only the advance effect moves the deploy branch, and only forward`, resting on the world assumption that a steering key signs only with its security key's PIN (A731).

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

A converging host SHALL NOT take by convergence a commit that the commit it last ran, by convergence, by a deploy through the deployer or by the operator's hand deploy, already contains in its history. A converging host whose deploy record ties it to no merged commit SHALL take none by convergence until a push deploy ties it to one, and SHALL be reported as waiting for a push deploy.

**Discharged by**: `fleet-convergence-interface` requirements `The gate accepts a generation only when every rule holds`, `The gate refuses a backward commit`, `The gate refuses a host with no attributed commit until a push deploy attributes one` and `The daily list says what each waiting host waits for`.

#### Scenario: the operator deployed a newer merged commit by hand
- **WHEN** the operator has deployed cinnabar by hand at a merged commit newer than the newest vetted commit
- **THEN** cinnabar keeps that configuration until a vetted commit containing that commit exists, and then converges to it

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

**Discharged by**: `fleet-convergence-interface` requirements `The deploy record's line kinds`, `Hold, release and waiting lines`, `The gate refuses during an active hold` and `Outcomes are posted to the topic the operator follows`.

#### Scenario: a session holds pyrite during development
- **WHEN** a requester deploys pyrite through the deployer, which sets a development hold expiring in 24 hours, and a vetted commit appears an hour later
- **THEN** pyrite keeps the requester's configuration, and the daily report lists pyrite as held by that requester

#### Scenario: the hold expires
- **WHEN** that hold expires without being released
- **THEN** pyrite converges to the newest vetted commit it may take, as if never held

### Requirement: A hold lasts a day unless asked for longer, and ends only on release or expiry

A development hold SHALL last 24 hours unless its requester asks for up to 72. It SHALL end only by a release from the requesting session or the person steering, or by expiry; a merged commit SHALL NOT end it, since a merge does not mean the person is done on that host. The operator's hand deploy SHALL hold its host only while it runs, and no agent session SHALL deploy a host while a hand deploy of it runs.

**Reason**: until 2026-12-23 a hand deploy held its host for 24 hours, so that the next convergence would not undo it. A hand deploy deploys only the main branch's newest commit, and a host never converges to a commit older than the one it runs, so that hold protected nothing; it was dropped on that day as a default the operator can overrule.

**Discharged by**: `fleet-convergence-interface` requirements `A hold lasts 24 hours unless its requester asks for up to 72`, `Only the requesting session or the person steering releases a hold`, `A merged commit does not release a hold`, `A hand deploy holds its host only while it runs` and `A deploy that finds an older unfinished hold gives way`.

#### Scenario: a merge during a session's hold
- **WHEN** a session holds pyrite and a vetted commit containing the session's work appears
- **THEN** pyrite keeps the session's configuration until the session releases the hold or it expires

#### Scenario: another session tries to release
- **WHEN** a second session of the same person asks to release that hold
- **THEN** the hold stays

#### Scenario: the operator deploys by hand
- **WHEN** the operator deploys cinnabar by hand and the deploy ends
- **THEN** cinnabar is under no hold, and its deploy record ties it to the commit he deployed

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

The converging hosts SHALL be ordered in waves: pyrite and argentum, then cinnabar, then rosegold, then magnetite. A host SHALL converge to a vetted commit only after every reachable host of the earlier waves converged to it and passed its health check, not counting an observing host or a host not yet enrolled. A laptop of an earlier wave that was switched off since before the release SHALL delay later waves only until it has been silent for 24 hours. Any other silent host of an earlier wave SHALL hold the later waves until a person acts, and `ConvergenceBehind` SHALL then name the servers that wait. A failed health check in any wave SHALL stop the commit reaching later waves. A release that its signer sent to all servers at once is not held by the waves, and `just release` sends every release so.

**Commentary**: the waves order convergence only. A deploy through the deployer is not held by them, and after a release it is the normal route for a server that is awake; the waves then serve a release that nobody pushes. What that gives up is the order: a pushed release reaches magnetite with no other host having taken it first, protected by that deploy's own health check and rollback alone.

**Discharged by**: `fleet-convergence-interface` requirements `Waves are refs advanced by a scheduled effect`, `A release goes to every server at once`, `Only a laptop that was off since before a release is skipped`, `The wave observations are written on magnetite from the store`, `The waves are pyrite and argentum, cinnabar, rosegold, magnetite`, `magnetite is alone in the last wave` and `An observe-only host neither holds its wave nor raises ConvergenceBehind`.

#### Scenario: pyrite fails its health check
- **WHEN** pyrite, in the first wave, converges to a vetted commit and fails its health check
- **THEN** cinnabar, rosegold and magnetite do not converge to that commit, and pyrite's rejection is announced at high priority

#### Scenario: cinnabar waits for both platforms
- **WHEN** argentum converged to a vetted commit and pyrite, reachable, has not
- **THEN** cinnabar does not converge to it until pyrite converged and passed its health check

#### Scenario: argentum sleeps through a merge
- **WHEN** pyrite converged to a vetted commit, and argentum has been suspended since before the commit appeared
- **THEN** cinnabar converges to it no later than 25 hours after pyrite converged, and argentum is reported as unreachable

#### Scenario: argentum is an observing host
- **WHEN** pyrite converged to a vetted commit and passed its health check, and argentum is an observing host
- **THEN** cinnabar converges to it without waiting for argentum

#### Scenario: magnetite comes last
- **WHEN** a vetted commit appears and every other converging host converged to it and passed its health check
- **THEN** only then may magnetite converge to it

#### Scenario: the Macs are not enrolled
- **WHEN** pyrite, cinnabar and magnetite converge and argentum and rosegold are not enrolled, and pyrite converged to a vetted commit and passed its health check
- **THEN** cinnabar converges to it without waiting for argentum, and magnetite converges to it once cinnabar has converged and passed its health check, without waiting for rosegold

#### Scenario: a release is pushed to magnetite
- **WHEN** the operator has released a merged commit and a requester has the deployer deploy it to magnetite before pyrite or cinnabar converged to it
- **THEN** magnetite runs it at once, and no wave is violated, because the waves order convergence and not deploys

### Requirement: The build host does not change configuration under running builds

magnetite, where the build service runs, SHALL NOT change configuration by convergence while the build service has builds pending or running.

**Discharged by**: `fleet-convergence-interface` requirement `The gate on magnetite refuses while nixbot has builds pending or running`.

#### Scenario: a merge queue batch is building
- **WHEN** magnetite's wave is open for a vetted commit while the build service is building the next batch
- **THEN** magnetite keeps its configuration until the build service has nothing pending or running, and then converges

### Requirement: A host that fails its health check after converging returns to its previous configuration

When a converging host fails its health check after a convergence, when its host agent records that convergence as failed, or when the host stops answering before the check confirms it, it SHALL return to the configuration it ran before, without a person, and SHALL NOT converge to that commit again.

**Discharged by**: `fleet-convergence-interface` requirements `The watcher is armed before every convergence and confirmed only by a passing health check`, `The watcher takes one local verdict, from root, for the id it watches`, `The health check reads the running closure, failed units, the forge, the cache and the collector`, `The health check rejects a deployment comin records as failed`, `A failed health check rolls the host back and rejects the commit` and `The gate refuses a rejected commit`.

#### Scenario: a service fails on cinnabar after converging
- **WHEN** a service on cinnabar has failed at the end of the settle period after a convergence
- **THEN** cinnabar returns to its previous configuration, its deploy record says so, the rollback is announced at high priority, and cinnabar takes the next vetted commit only

#### Scenario: a vetted commit's secrets cannot be installed on pyrite
- **WHEN** pyrite converges to a vetted commit whose secrets fail to install there, so that its host agent records the convergence as failed although no service has failed
- **THEN** pyrite returns to its previous configuration and the rollback is announced at high priority

### Requirement: A host does not converge to a commit that names a machine key it does not hold

A converging host SHALL NOT take by convergence a vetted commit that names for it a machine key it does not hold. A warning SHALL name it as waiting for its machine key, and it SHALL converge without a deploy once the operator has installed that key on it. Convergence SHALL send a host no secret and no key.

**Discharged by**: `fleet-convergence-interface` requirements `The gate refuses a commit naming a machine key the host does not hold`, `The machine-key rule reads only the key file and the commit`, `No converging host declares a secret that only an upload delivers`, `A host waiting for its machine key raises a warning` and `The daily list says what each waiting host waits for`, resting on `world-assumptions` A593.

#### Scenario: cinnabar's machine key is replaced
- **WHEN** the operator replaces cinnabar's machine key, so that cinnabar holds the new key beside the earlier one before the commit that names the new key is merged, and that commit becomes a vetted commit
- **THEN** cinnabar converges to it as to any other vetted commit, with no wait and no deploy

#### Scenario: a commit names a key rosegold does not hold
- **WHEN** a vetted commit names for rosegold a machine key that rosegold does not hold
- **THEN** rosegold keeps its configuration and a warning names it as waiting for its machine key until the operator installs that key on rosegold, and rosegold then converges

#### Scenario: pyrite's disk key changes
- **WHEN** a vetted commit changes pyrite's disk encryption key
- **THEN** pyrite converges to it as to any other vetted commit, since no deploy sends that key and pyrite's disk takes it at install only

### Requirement: Every convergence outcome is recorded and announced

Every convergence, refusal lasting over an hour, release refused for other files than its commit's, rollback, hold, wait for a push deploy and wait for a machine key SHALL be recorded on its host and posted to the notification service.

**Discharged by**: `fleet-convergence-interface` requirements `The deploy record's line kinds`, `The telemetry store keeps every field of the deploy record`, `Outcomes are posted to the topic the operator follows` and `A host waiting for its machine key raises a warning`.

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

### Requirement: A host's ordinary rollback goes back one release

On a NixOS converging host, the system's ordinary rollback command SHALL return the host to the configuration of the vetted commit it converged to before the one it runs, or to the configuration a deploy gave it if that deploy came later, and SHALL NOT return it to a configuration the host rejected after converging.

**Reason**: decided on 2026-12-23 as a default the operator can overrule. In the runtime test of 2026-12-22 the ordinary rollback went back past every convergence, to the configuration of the last deploy, which on a host not deployed for months is months old.

**Commentary**: a rollback made by hand lasts until the next vetted commit, since the host's deploy record still ties it to the commit it converged to. A configuration from before one of the host's earlier machine keys was removed stays reachable this way and from the boot menu: it starts, but it cannot open the host's secrets.

**Discharged by**: `fleet-convergence-interface` requirement `A release becomes the system a host starts from only after it is confirmed`.

#### Scenario: two releases, then a rollback
- **WHEN** pyrite converged to one vetted commit and then to the next, and the operator runs the system's ordinary rollback command on pyrite
- **THEN** pyrite runs the configuration of the first of the two

#### Scenario: a rejected commit is no rollback target
- **WHEN** cinnabar converged to a vetted commit, rejected the next one after its health check, and the operator then runs the system's ordinary rollback command
- **THEN** cinnabar runs the configuration it ran before the first of them, and never the one it rejected

### Requirement: A host restarted before a release is confirmed starts its last confirmed configuration

A NixOS converging host that restarts, for whatever reason, after it began to run a vetted commit's configuration by convergence and before its health check confirmed that configuration SHALL start the configuration it last ran confirmed, and SHALL NOT start the unconfirmed one.

**Reason**: the servers restart by themselves after a kernel panic, and what returns a host after a failed convergence does not outlast a restart. A vetted commit that crashed a host would otherwise come back at every start with nothing to undo it. Decided on 2026-12-23.

**Commentary**: such a host does not take that vetted commit again; it stays behind until the next one, and the alert for a host left behind reports it.

**Discharged by**: `fleet-convergence-interface` requirement `A release becomes the system a host starts from only after it is confirmed`.

#### Scenario: a vetted commit crashes cinnabar
- **WHEN** cinnabar converges to a vetted commit whose configuration crashes it within the settle period, and cinnabar restarts by itself
- **THEN** cinnabar starts the configuration it ran before that convergence and keeps it, and once its holding time has passed the alert for a host left behind names cinnabar

### Requirement: A change of steering keys is released with a key every host already accepts

A converging host SHALL judge a release by the steering keys of the configuration it runs, from the moment it runs that configuration. The release that adds or removes a steering key, and every release after it until each converging host has converged to that change, SHALL be signed with a key that every converging host accepted before the change.

**Reason**: the host agent reads the keys it accepts once, when it starts. In the runtime test of 2026-12-22 a removed key was still accepted, and an added key refused, until the agent restarted; a host that was away while a key was added refused a release signed with it, and a release signed with a key it knew brought it back.

**Discharged by**: `fleet-convergence-interface` requirement `comin restarts when its allowed signers change`, and the operator's procedure for changing a steering key, which no check enforces.

#### Scenario: a removed key is refused at once
- **WHEN** a release removes one of the operator's two steering keys, pyrite converges to it, and a commit signed with the removed key then becomes the newest commit hosts follow
- **THEN** pyrite does not take that commit

#### Scenario: a host was away while a key was added
- **WHEN** a release signed with a key pyrite accepts adds a steering key while pyrite is asleep, and the next release is signed with a key pyrite accepted before
- **THEN** pyrite, once awake, converges to that next release, and from then on takes a release signed with the added key

#### Scenario: the rule is not followed
- **WHEN** the release after the one that added a key is signed with the added key, and pyrite slept through the one that added it
- **THEN** pyrite refuses it and keeps its configuration until a release signed with a key it accepts appears

### Requirement: A change two hosts must agree on is released in two steps or deployed to all at once

A change to a configuration value that two or more hosts must hold alike to keep working together, a secret value they share among them, SHALL reach those hosts in one of two ways: in two releases, the first making each of them accept both the old value and the new, and the second dropping the old once each runs the first; or in one release that reaches every reachable one of them at once, signed for all servers at once or deployed by the deployer.

**Reason**: the waves keep hosts on different vetted commits for hours, and a host asleep keeps an older one for longer. Two hosts whose values disagree stop working together for that time; a first-wave host that can no longer report then counts as unreachable and delays the later waves. Decided on 2026-12-23 as a default the operator can overrule.

**Commentary**: under the second way a host that was unreachable takes the release when it returns and disagrees with the others until then. Where that is not acceptable, the first way is the one to use.

**Discharged by**: the operator's procedure for such a change, with a release to all servers at once or the deployer's deploy for the second way. No check enforces it.

#### Scenario: a shared secret value is replaced in two releases
- **WHEN** a secret value that cinnabar and magnetite share is replaced by a release after which both accept the old value and the new, and, once both run it, by a second release that drops the old value
- **THEN** at no time does one of the two hold only a value the other refuses

#### Scenario: a mesh setting is deployed to every host at once
- **WHEN** a release changes a setting of the overlay network that every host must hold alike, and a requester has the deployer deploy it to every reachable host as soon as it is released
- **THEN** the reachable hosts change within one deploy's time of each other, and no host waits for an earlier wave's 2 hours

### Requirement: The operator is told once a day of built merges that await a release

While one or more merged commits that the build service built for every host are newer than the newest vetted commit, the operator SHALL be told once a day, at low priority, how many there are and since when the oldest of them has waited. No alert SHALL fire for them.

**Reason**: nothing deploys until the operator releases, so without this line the fleet stops following the main branch without a sound. Decided on 2026-12-23 as a default the operator can overrule.

**Discharged by**: `fleet-convergence-interface` requirement `Built merges that await a release are reported once a day`.

#### Scenario: three merges have waited two days
- **WHEN** three merged commits were built since the newest vetted commit, the oldest of them two days ago
- **THEN** each morning one low-priority message says that three built merges await a release and since when

#### Scenario: nothing awaits a release
- **WHEN** the newest merged commit the build service built is the newest vetted commit
- **THEN** no such message is posted
