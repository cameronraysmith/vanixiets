## ADDED Requirements

### Requirement: This capability states its own trust boundary

The properties in this capability SHALL be read as guarantees only about what the repository declares, what evaluation of the flake and the checks named in its scenarios accept, what the effects `advance-deploy` and `advance-waves` do when nixbot runs them on magnetite, and what `fleet-converge-gate` and `fleet-converge-health` do on a converging host. None of these properties is an end-to-end guarantee.

#### Scenario: a harmful commit is merged
- **WHEN** a commit that breaks a service lands on `main` through the merge queue and is vetted
- **THEN** this capability is not violated, because the merge gate is outside its boundary; the first host to converge fails its health check, rolls back, and halts later waves

### Requirement: What lies outside the trust boundary is named

This capability SHALL claim nothing about:
- root on magnetite, which can read `DEPLOY_SIGNING_KEY` and the App key;
- a collaborator or merge gate admitting a harmful commit;
- GitHub enforcing the ruleset on `deploy`;
- comin's fetch, commit selection, signature verification, evaluation and activation beyond the settings and hooks declared here;
- the binary cache's content beyond Nix's own signature check;
- a host's behaviour after activation beyond what the health check reads.

#### Scenario: the ruleset is removed on GitHub
- **WHEN** someone with admin rights on the repository removes the ruleset and pushes a signed-looking head to `deploy`
- **THEN** this capability is not violated; comin still refuses any head not signed by the deploy signing key

### Requirement: Only advance-deploy holds the deploy signing key

`flake.herculesCI` SHALL declare `advance-deploy` as an onPush effect for `main` only, with lock `advance-deploy` and the secrets `DEPLOY_SIGNING_KEY`, `FLAKE_UPDATER_APP_ID` and `FLAKE_UPDATER_PRIVATE_KEY`. No other effect SHALL declare `DEPLOY_SIGNING_KEY`.

#### Scenario: a second effect names the signing key
- **WHEN** an effect other than `advance-deploy` lists `DEPLOY_SIGNING_KEY`
- **THEN** evaluation of `flake.herculesCI` fails naming that effect

### Requirement: Only the advance effect moves the deploy branch, and only forward

Run for a pushed commit *C*, `advance-deploy` SHALL exit non-zero and push nothing unless *C* descends from or equals the commit named by the `Main:` trailer of the current `deploy` head. It SHALL push without force.

#### Scenario: a restarted old build
- **WHEN** `checks.advance-deploy-rehearsal` runs the program for an ancestor of the current `Main:` commit
- **THEN** it exits non-zero and `deploy` is unchanged

### Requirement: Each deploy commit carries main's tree and names its main commit

Each commit `advance-deploy` pushes for *C* SHALL have *C*'s tree, the current `deploy` head as first parent, *C* as second parent, and the trailer `Main: <C>`.

#### Scenario: a forward push
- **WHEN** `checks.advance-deploy-rehearsal` runs the program for a descendant of the current `Main:` commit
- **THEN** `deploy` advances to a commit with that tree, those parents and that trailer

### Requirement: Needs-Push trailers name the hosts whose push-only secrets changed

`advance-deploy` SHALL add one `Needs-Push: <host>` trailer for each converging host whose activation-phase or partitioning-phase vars or machine key differ between the previous `Main:` commit and *C*, and none for any other host.

#### Scenario: pyrite's activation var changes
- **WHEN** the rehearsal's fixture changes one of pyrite's activation-phase vars
- **THEN** the pushed commit carries `Needs-Push: pyrite` and no other `Needs-Push` trailer

### Requirement: The deploy head is signed by the deploy signing key and nothing else is accepted

`advance-deploy` SHALL sign each commit it pushes with `DEPLOY_SIGNING_KEY` as an SSH signature in namespace `git`. `flake.lib.fleetConvergence.signer` SHALL hold that key's public half. On every converging host, `services.comin.sshAllowedSignersPath` SHALL name a file whose only line is `deploy@vanixiets namespaces="git" <signer>`, and `services.comin.gpgPublicKeyPaths` SHALL be empty.

#### Scenario: a second signer is admitted
- **WHEN** a converging host's allowed-signers file carries any line besides the deploy signer's
- **THEN** that host's machine check fails with a `fleetConvergence` message naming the host

### Requirement: Each converging host runs comin on the deploy branch and builds nothing

`flake.lib.fleetConvergence.hosts` SHALL be `flake.lib.fleetDeployer.targets` without `magnetite`. `services.comin` SHALL be enabled on each such host and on no other host.

#### Scenario: a mutant enables comin on magnetite
- **WHEN** `checks.x86_64-linux.fleet-convergence-obligations` judges a fixture in which magnetite enables comin
- **THEN** it yields exactly one problem naming magnetite

### Requirement: comin follows one public remote on its wave's branch behind a manual confirmer

On each converging host, comin SHALL have exactly one remote, `https://github.com/cameronraysmith/vanixiets.git`, with no credential; `branches.main.name` SHALL be `deploy` in the first wave and `deploy-wave-<k>` in wave *k*; `deployConfirmer.mode` SHALL be `manual`; `postBuildCommand` SHALL run `fleet-converge-gate` and `postDeploymentCommand` SHALL run `fleet-converge-health`.

#### Scenario: a second remote is declared
- **WHEN** the obligations check judges a fixture host with a second comin remote, or with the confirmer not manual
- **THEN** each mutant yields exactly one problem naming the host

### Requirement: comin's builds cannot compile

On each converging host, comin's process environment SHALL carry `NIX_CONFIG` setting `max-jobs = 0` and an empty `builders`.

#### Scenario: comin's environment allows builds
- **WHEN** a converging host's comin environment lacks `max-jobs = 0`
- **THEN** that host's machine check fails with a `fleetConvergence` message naming the host

### Requirement: comin evaluates behind the host's evaluation lock on NixOS

On a NixOS converging host, the `nix` first on comin's `PATH` SHALL be the host's evaluation-lock wrapper.

#### Scenario: an unwrapped nix
- **WHEN** the obligations check judges a NixOS fixture host whose comin `PATH` starts with an unwrapped `nix`
- **THEN** it yields exactly one problem naming the host

### Requirement: A converging host's configuration revision is unset

Every converging host's `system.configurationRevision` SHALL be null, on NixOS and on darwin.

#### Scenario: a host sets its configuration revision
- **WHEN** a converging host's configuration sets `system.configurationRevision`
- **THEN** that host's machine check fails with a `fleetConvergence` message naming the option

### Requirement: The gate accepts a generation only when every rule holds

`fleet-converge-gate` SHALL arm the watcher and then run `comin confirmation accept` for the pending generation only when none of the gate's refusal rules in this capability applies. Otherwise it SHALL leave the generation pending and append nothing to the deploy record.

#### Scenario: the accepting fixture
- **WHEN** `checks.x86_64-linux.fleet-converge-gate` judges a fixture with no hold, a forward commit, no `Needs-Push`, no rejection and a server host
- **THEN** the gate accepts

### Requirement: The gate refuses during an active hold

The gate SHALL refuse while the host's deploy record has a hold line whose `until` lies ahead and no later release line names it.

#### Scenario: holds over fixtures
- **WHEN** the gate check judges an active hold, an expired hold and a released hold
- **THEN** it refuses the first and accepts the other two

### Requirement: The gate refuses a backward commit

The gate SHALL refuse unless the generation's `Main:` commit descends from or equals the newest commit attributed to the host by a convergence line or a hold line, or, when there is none, equals the current `deploy` head's `Main:`.

#### Scenario: a backward commit
- **WHEN** the gate check judges a generation whose `Main:` commit is an ancestor of the host's newest attributed commit
- **THEN** the gate refuses

### Requirement: The gate refuses a commit that needs a push until one happened

The gate SHALL refuse a generation whose `Needs-Push:` trailer names the host, unless the deploy record has a line without a hold that is newer than the commit's time.

#### Scenario: needs-push without a later push
- **WHEN** the gate check judges a `Needs-Push` for the host with no later push line, and then with one
- **THEN** it refuses the first and accepts the second

### Requirement: The gate refuses a rejected commit

The gate SHALL refuse a generation whose `Main:` commit a rejected line on the host names.

#### Scenario: a rejected commit
- **WHEN** the gate check judges a generation whose `Main:` commit has a rejected line
- **THEN** the gate refuses

### Requirement: The gate accepts on a laptop only when idle on AC power

On a host tagged `laptop`, the gate SHALL refuse unless the console has been idle for at least 1800 s and the host is on AC power.

#### Scenario: laptop conditions over fixtures
- **WHEN** the gate check judges a laptop active 60 s ago, and a laptop idle for 2000 s on battery
- **THEN** it refuses both

### Requirement: The hold and convergence lines in the deploy record

Besides activation lines, the deploy record SHALL admit exactly these appended JSON lines:
- hold: `{"host","hold","by","commit","until","ts"}`;
- release: `{"host","release","by","ts"}`;
- convergence: `{"host","converged","main","closure","ts"}`;
- rejection: `{"host","rejected","reason","ts"}`.

The gate SHALL refuse when it reads any other line kind.

#### Scenario: an unknown line kind is read
- **WHEN** the gate check reads a deploy record containing a line with an unknown key set
- **THEN** the gate refuses and names the line, rather than ignoring it

### Requirement: A convergence line follows only a passing health check

`fleet-converge-health` SHALL append a convergence line only after a passing health check.

#### Scenario: a failed health check writes no convergence line
- **WHEN** the on-demand VM test converges a host whose new generation contains a failing unit
- **THEN** the host's deploy record gains no convergence line for that commit

### Requirement: The gate and the deployer exclude each other on a host

The gate SHALL treat a hold line as starting a deploy through the deployer, and SHALL NOT accept while comin reports a deployment in progress.

#### Scenario: a request arrives mid-convergence
- **WHEN** the VM test sends a deploy request while comin is activating a generation
- **THEN** the deployer's activation starts only after comin's deployment ended, and the gate accepts nothing while the hold is active

### Requirement: The watcher is armed before every convergence and confirmed only by a passing health check

`fleet-converge-gate` SHALL arm `fleet-deploy-watch <id> 7200 300` before `comin confirmation accept`. `fleet-converge-health` SHALL confirm that watcher locally only after a passing health check, run after a 60 s settle.

#### Scenario: a convergence that cuts the host off
- **WHEN** the VM test converges a host to a generation that drops its network
- **THEN** the watcher returns the host to its previous closure within 360 s of activation

### Requirement: The health check reads the running closure, failed units, the forge, the cache and the collector

`fleet-converge-health` SHALL pass only when:
- `readlink -f /run/current-system` equals the generation comin deployed;
- `systemctl --failed` is empty (NixOS), or every `org.nixos.*` launchd job last exited 0 (darwin);
- the forge and `https://cache.scientistexperience.net` answer;
- the host's collector unit runs.

#### Scenario: the health check over fixtures
- **WHEN** the health script is run over fixtures for a pass, a failed unit, a wrong closure and an unreachable cache
- **THEN** only the first passes

### Requirement: A failed health check rolls the host back and rejects the commit

On a failed health check, `fleet-converge-health` SHALL set the system profile to the previous generation, activate it, append a rejected line naming the `Main:` commit and post at high priority.

#### Scenario: a failing unit after converging
- **WHEN** the on-demand VM test converges a host whose new generation contains a failing unit
- **THEN** within 120 s of activation the host runs its previous closure, the deploy record holds a rejected line naming the commit, and the gate refuses that commit afterwards

### Requirement: Waves are refs advanced by a scheduled effect

`flake.lib.fleetConvergence.waves` SHALL list every converging host in exactly one wave. `advance-waves`, scheduled every 15 minutes, SHALL fast-forward `deploy-wave-<k>` only to a `deploy` commit that every wave *k*-1 host reporting to the telemetry store has a convergence line for, older than the soak period, with no rejected line for it in any wave. It SHALL skip and report hosts silent for 24 hours, push no new commit, and never move a wave ref backwards.

#### Scenario: a rejection in the first wave
- **WHEN** the telemetry store holds a rejected line from pyrite for the `Main:` commit of `deploy`'s head
- **THEN** `advance-waves` leaves every later wave ref where it was and posts the halt

### Requirement: Outcomes are posted to fleet-converge

Every rejected line, the daily list of held hosts and hosts needing a push, and every gate refusal older than an hour SHALL be posted to the ntfy topic `fleet-converge` through the alerter token, at high priority for rejections.

#### Scenario: a rejection is posted
- **WHEN** a converging host appends a rejected line in the VM test
- **THEN** one high-priority post naming the host and the commit reaches `fleet-converge`

### Requirement: advance-deploy records the deploy head in the telemetry store

After each push, `advance-deploy` SHALL write the new `deploy` head's `Main:` commit and its time to the telemetry store.

#### Scenario: the head is readable
- **WHEN** `deploy` has advanced on `main`
- **THEN** a query of the telemetry store returns the new `Main:` commit and its time

### Requirement: ConvergenceBehind fires for a reporting, unheld host behind deploy

The fleet-alert rule `ConvergenceBehind` SHALL fire for a converging host whose collector reported in the last 10 minutes, with no active hold and no pending needs-push, whose newest convergence or hold commit is not the current `Main:` after 2 h for a host not tagged `laptop`, or after 24 h of reporting for a laptop.

#### Scenario: the rule is replayed
- **WHEN** the fleet-alert replay check runs `ConvergenceBehind` over canned answers for a server 3 h behind, a held server, a laptop 3 h behind and a server waiting for a push
- **THEN** exactly the first fires
