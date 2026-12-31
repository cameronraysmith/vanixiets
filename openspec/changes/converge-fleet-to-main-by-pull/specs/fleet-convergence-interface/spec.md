## ADDED Requirements

### Requirement: This capability states its own trust boundary

The properties in this capability SHALL be read as guarantees only about what the repository declares, what evaluation of the flake and the checks named in its scenarios accept, what the effect `advance-deploy` does when nixbot runs it on magnetite, what the release command does at the operator's workstation, and what `fleet-converge-gate` and `fleet-converge-health` do on a converging host. None of these properties is an end-to-end guarantee.

#### Scenario: a harmful commit is merged
- **WHEN** a commit that breaks a service lands on `main` through the merge queue and is released
- **THEN** this capability is not violated, because the merge gate is outside its boundary; the first host to converge fails its health check, and rolls back

### Requirement: What lies outside the trust boundary is named

This capability SHALL claim nothing about:
- root on magnetite, which holds the App key but no key comin accepts;
- a collaborator or merge gate admitting a harmful commit;
- GitHub enforcing its ruleset;
- comin's fetch, commit selection, signature verification, evaluation and activation beyond the settings and hooks declared here;
- the binary cache's content beyond Nix's own signature check;
- a host's behaviour after activation beyond what the health check reads.

#### Scenario: the ruleset is removed on GitHub
- **WHEN** someone with admin rights on the repository removes the ruleset and pushes a head of their own making to `deploy`
- **THEN** this capability is not violated; comin still refuses any head not signed by a steering key of the operator

### Requirement: No effect holds a signing key

`flake.herculesCI` SHALL declare `advance-deploy` under lock `advance-deploy`, as an onPush effect for `main` alone, with the secrets `FLAKE_UPDATER_APP_ID` and `FLAKE_UPDATER_PRIVATE_KEY` and no other. No effect SHALL declare a secret named `DEPLOY_SIGNING_KEY`, and `advance-deploy` SHALL NOT sign a commit.

**Reason**: a key that an effect holds signs without a person, so a merge would become a deploy, which the behavioral requirement `A merge alone changes no host` forbids. The secret `DEPLOY_SIGNING_KEY` was planned and never created.

#### Scenario: an effect names a signing key
- **WHEN** any effect, `advance-deploy` included, lists `DEPLOY_SIGNING_KEY` among its secrets
- **THEN** evaluation of `flake.herculesCI` fails naming that effect

#### Scenario: the effect runs with no private key
- **WHEN** `checks.advance-deploy-rehearsal` runs its program with no private key in the environment or on disk
- **THEN** every case passes, and no commit the program creates carries a signature

### Requirement: advance-deploy proposes each built main commit, unsigned

Run by its onPush trigger for a pushed commit *C*, `advance-deploy` SHALL push to `deploy-proposed`, unsigned and without force, a commit with *C*'s tree, the current `deploy-proposed` head as first parent, *C* as second parent and the trailer `Main: <C>` alone. It SHALL push nothing unless *C* descends from the `Main:` commit of that head; when *C* is that commit or an ancestor of it, it SHALL exit 0, and otherwise non-zero. It SHALL NOT move `deploy`.

**Reason**: `deploy-proposed` records, where only the effect's App writes, which `main` commits the build service built for every host (A399). No host follows it, and comin would refuse its head, which is unsigned.

#### Scenario: a restarted old build
- **WHEN** `checks.advance-deploy-rehearsal` runs the onPush program for an ancestor of the current `Main:` commit of `deploy-proposed`
- **THEN** it exits 0, says it is superseded by that commit, and `deploy-proposed` is unchanged

#### Scenario: a commit beside the proposed head's main commit
- **WHEN** `checks.advance-deploy-rehearsal` runs the onPush program for a commit on `main` that neither descends from nor precedes the current `Main:` commit of `deploy-proposed`
- **THEN** it exits non-zero and `deploy-proposed` is unchanged

#### Scenario: a proposal does not move deploy
- **WHEN** `checks.advance-deploy-rehearsal` runs the onPush program for a descendant of the current `Main:` commit of `deploy-proposed`
- **THEN** `deploy-proposed` advances by one unsigned commit with that tree, those parents and that trailer alone, and `deploy` is where it was

### Requirement: The release command moves the deploy branch, and only forward

The release command SHALL push the release commit it signed to `deploy`, with the person's own forge credentials, without any force, and only when `deploy` as it is then is an ancestor of that commit. Otherwise it SHALL push nothing and say why. No effect SHALL push to `deploy`.

**Reason**: the signature says who released, and each host's gate checks what the release is (`The gate refuses a release that is not a proposed commit of main`), so a program between the two protected nothing the hosts do not check themselves. A release takes effect at the touch, also while the build service is down.

#### Scenario: a release is pushed
- **WHEN** `checks.release-deploy-rehearsal` runs the command with a stand-in key for a proposed commit
- **THEN** `deploy` is at the signed release, and a second run releases nothing

#### Scenario: deploy moves while the key is awaited
- **WHEN** the rehearsal moves `deploy` between the printing and the push to a commit the release does not stand on, in a repository without a rule against force
- **THEN** the command pushes nothing and says so; a mutant that asks nothing and forces its push overwrites the branch and fails the check

#### Scenario: the forge refuses the push
- **WHEN** a rule of the repository refuses the push in the rehearsal
- **THEN** the command gives the forge's reason and says that nothing was released

#### Scenario: the command is stopped during the push
- **WHEN** the rehearsal stops the command once the forge holds the release and before git says so
- **THEN** the command does not say that nothing was released, and the next run says that the release is the current one

### Requirement: A proposal another run overtook is made once more

`advance-deploy` SHALL push a proposal without force, and SHALL try one whose push was refused once more on the head then read.

**Reason**: runs for two merges can overlap, and the proposal that lost may be the newer merge's, which nothing else would propose until the next merge.

#### Scenario: another run moves the branch just before the push
- **WHEN** `checks.x86_64-linux.advance-deploy-rehearsal` lets another run move `deploy-proposed` between a run's reading and its push
- **THEN** the proposal is made once more on the new head, and a mutant that forces its push fails the rehearsal

### Requirement: Only the operator and the effect's App may push to the deploy branch, and nobody back

The rulesets SHALL admit pushes to `deploy` from the operator and the effect's App alone, and to `deploy-proposed` from the App alone. They SHALL forbid force pushes and deletion of both, with no exception for anyone.

**Reason**: comin refuses a branch that was moved back or made anew, until it is started again on each host. An unsigned commit on top of `deploy` holds nothing up (`A commit on deploy that is no release holds up no release`), so what the operator's forge credential alone can do there is to be a nuisance, never to release.

#### Scenario: the operator's own push to deploy
- **WHEN** the operator's forge credentials push a commit on top of `deploy`, and then an older commit with force
- **THEN** the forge takes the first and refuses the second

### Requirement: The first proposal and the first release create their branches

When no `deploy-proposed` branch exists, `advance-deploy` run for a pushed commit *C* SHALL push it as a new branch whose only commit has *C*'s tree, *C* as its only parent and the trailer `Main: <C>`. When no `deploy` branch exists, the release command SHALL push it as a new branch at a release commit whose only parent is its `Main:` commit, under the same rules as any other release.

#### Scenario: the first runs
- **WHEN** `checks.advance-deploy-rehearsal` runs the onPush program against a bare repository with neither branch, and `checks.release-deploy-rehearsal` the release command against one with no `deploy`
- **THEN** `deploy-proposed` exists with one unsigned commit of *C*'s tree, parent *C* and trailer `Main: <C>`, and `deploy` exists at the signed release commit, whose only parent is *C*

### Requirement: Each deploy commit carries main's tree and names its main commit

A release commit for *C*, the only kind of commit the release command puts on `deploy`, SHALL have *C*'s tree, the current `deploy` head as first parent, *C* as second parent, and the trailer `Main: <C>`. The one trailer it MAY carry besides, after it, is `Servers: all at once`. The release command SHALL create no other shape.

#### Scenario: a forward release
- **WHEN** `checks.release-deploy-rehearsal` runs the release command for a proposed descendant of the current `Main:` commit
- **THEN** `deploy` advances to a commit with that tree, those parents and that trailer alone

### Requirement: A commit on deploy that is no release holds up no release

The newest release on `deploy` SHALL be the newest commit, along every parent and without `main`'s own commits, that verifies against `flake.lib.fleetConvergence.signers` and names one `Main:` commit. The release command, the fleet deployer and the record of releases SHALL pass by any other commit there, whatever it names and whichever of its parents comes first. The release command SHALL list the commits it passes by, and SHALL release on top of them, also when the newest release already names the same `main` commit. When no commit on `deploy` verifies, the release command SHALL say that it sees no release and cannot tell whether the commit is older than what the hosts run, and MAY release; the fleet deployer SHALL refuse.

**Reason**: comin refuses such a commit and takes the next release on top of it, without a restart. It refuses a branch that was moved back, so moving `deploy` back to be rid of the commit would do the harm the commit cannot. A release's tree is its `Main:` commit's, so it carries nothing of what it stands on.

#### Scenario: a stray commit hides the newer release behind an older one
- **WHEN** `deploy`'s head is an unsigned commit that names the newest commit of `main` and whose first parent is the older of two releases, its second the newer, and the rehearsals run the release command and the record of releases on it
- **THEN** each takes the newer release for the newest: a release of its commit or a later one goes on top, one of an earlier commit is refused, and the record holds each release once; mutants that believe the stray commit, or follow first parents alone, fail

#### Scenario: no commit verifies
- **WHEN** `deploy` holds only a commit signed by a key that is not listed, as after a steering key was replaced, and the rehearsal runs the release command
- **THEN** it warns in those words before it asks for `yes`, not with the list of stray commits; a mutant without the warning fails

#### Scenario: a stray commit during a deploy
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` deploys while an unsigned commit that names a newer `main` commit stands on the release
- **THEN** a request that names no commit deploys the release's commit, and one that names the newer commit is refused

### Requirement: A release goes to every server at once

Every converging host SHALL follow `deploy`, and the release command SHALL move no other branch. The release command SHALL name the converging hosts before it asks for `yes`. A release's message SHALL be `deploy: main <sha>` and the trailer `Main: <sha>` alone.

**Commentary**: a rejection by one host holds up no other. Every host keeps its own gate, health check and rollback, and what a fault in a release costs is that every host may meet it before one has shown it. `deploy` holds releases with a second trailer, `Servers: all at once`; the release command makes no new one, and releases on top of one.

#### Scenario: a release carries a second trailer
- **WHEN** `checks.release-deploy-rehearsal` runs the command while the newest release carries a second trailer
- **THEN** it takes that release for the current one and releases on top of it

### Requirement: A release is one steering-key signature on one deploy commit

A person at a workstation SHALL start the release command. It SHALL create a release commit only for a commit that `deploy-proposed` proposed, that is an ancestor of `main` as just fetched and that descends from the `Main:` commit of the newest release on `deploy`, sign that one commit with a steering key as an SSH signature in namespace `git`, verify it against `flake.lib.fleetConvergence.signers`, and push it to `deploy`. It SHALL first print the commit and the merges it adds.

**Reason**: one signature releases its `Main:` commit and every merge before it, to every host: not one per merge, and not one per host, since every host follows the same branch.

Given the commit the caller has worked out `main` must be at, the command SHALL refuse unless `main` is that commit or an ancestor of it, and SHALL list and accept only commits in that commit's history.

#### Scenario: main is not what the caller expects
- **WHEN** the rehearsal names a commit `main` stands beside, and then, with a proposal of a commit outside the named commit's history on top of a good one, `main`'s own
- **THEN** the first is refused, and the second passes the outside commit by, says so, and releases the good one; a mutant that does not compare `main` and one that offers the outside commit each fail

#### Scenario: one touch releases several merges
- **WHEN** three merges were proposed since the current release, and the operator runs the release command once and gives the PIN and one touch
- **THEN** one release commit exists, for the newest of the three, and its history contains all of them

#### Scenario: the command refuses what it may not release
- **WHEN** `checks.release-deploy-rehearsal` runs the command with a stand-in key for a `main` commit that was not proposed, for a proposed commit that is not an ancestor of `main`, for a proposed commit that does not descend from the current release, and with a key that is not among the signers
- **THEN** each is refused, and nothing is pushed; a mutant that does not compare with `main` signs the second and fails the check

#### Scenario: the touch is withheld
- **WHEN** the operator starts the release command and does not touch the security key, or gives a wrong PIN
- **THEN** no signature is made and nothing is pushed

### Requirement: No converging host declares a secret that only an upload delivers

For each host in `flake.lib.fleetConvergence.hosts`, the `fleetConvergence` obligation SHALL fail the host's machine check, naming the host and the file, when one of its `clan.core.vars.generators` declares a secret file whose `neededFor` is `activation`. It SHALL read each file's phase from that `neededFor` in the host's evaluated generators, and from no committed list. A file needed for `partitioning` SHALL NOT count: clan sends it at install only.

**Reason**: neither a convergence nor a deploy through the deployer uploads anything to a host, and clan sends an activation-phase file only at install, with `clan machines update` or with `clan vars upload`, so a converging host that declared one would activate configurations that changed a file it was never sent. Because the machine check evaluates the host's own generators, the source the retired list was derived from, the pull request that adds such a file fails the check with no list to update.

#### Scenario: a host declares an activation-phase secret
- **WHEN** the obligations check judges a fixture host one of whose generators declares a secret file needed for activation, and another whose only such file is needed for partitioning, as pyrite's ZFS key is
- **THEN** the first yields exactly one problem naming the host and the file, and the second yields none

#### Scenario: a pull request adds an activation-phase secret
- **WHEN** a commit gives one generator of a deploy target a secret file whose `neededFor` is `activation`, and changes nothing else
- **THEN** that host's machine check fails at that commit with a `fleetConvergence` message naming the host and the file

### Requirement: comin accepts only heads signed by the operator's steering keys

`flake.lib.fleetConvergence.signers` SHALL be the operator's `flake.users.<account>.meta.steeringKeys`. On every converging host, `services.comin.sshAllowedSignersPath` SHALL name a file with exactly one line per signer, `release@vanixiets namespaces="git" <key>`, and `services.comin.gpgPublicKeyPaths` SHALL be empty. The `fleetConvergence` obligation SHALL fail an enrolled host whose file holds no line, or a key that is not `sk-ssh-ed25519@openssh.com`.

**Reason**: a key of that type is held in a hardware security key, so no machine holds one and no session can use one without its PIN (A731). The steering keys are declared once, for the fleet deployer's hold-release command; this capability reads that declaration and keeps no second list.

**Limit**: comin checks which key signed a head, not how. Its verifier at the locked revision reads neither the touch flag nor the PIN flag of a security-key signature (A401), so that a release was made with a touch is not something a host checks.

#### Scenario: a second signer is admitted
- **WHEN** a converging host's allowed-signers file carries a line that is not one of the operator's steering keys
- **THEN** that host's machine check fails with a `fleetConvergence` message naming the host

#### Scenario: a key no security key holds is listed
- **WHEN** the obligations check judges a fixture host whose signers include an `ssh-ed25519` key, and one whose signers are empty
- **THEN** each yields exactly one problem naming the host

#### Scenario: the signers are the declaration
- **WHEN** `nix eval .#lib.fleetConvergence.signers` is compared with the operator's `steeringKeys`, and the obligations check judges a mutant that lists a signer apart from that declaration
- **THEN** the two are equal, and the mutant fails

### Requirement: comin restarts when its allowed signers change

On every converging host, an activation that changes the content of comin's allowed-signers file SHALL restart comin, so that comin verifies each later head against the signers of the configuration the host runs. An activation that changes anything else in comin's unit or launchd job, its health check and its configuration included, SHALL restart comin too. The restart SHALL wait until comin deploys nothing and no switch runs. On nix-darwin the activation SHALL leave comin's loaded job as it is, and `fleet-converge-signers` SHALL load the installed one.

**Reason**: comin reads that file once, when it starts (A401), and restarts itself after a switch only when its own unit changed; a change to the file's content changes neither the unit nor the path it names. In the runtime test of 2026-12-22 a head signed by a removed signer was accepted, and one signed by an added signer refused, until comin was restarted by hand.

**Commentary**: the restart comes after comin's post-deployment command, as its restart for a changed unit does, so the health check and the watcher's confirmation are not cut short.

#### Scenario: a release removes a signer
- **WHEN** `vmTests.x86_64-linux.fleet-convergence` converges its target to a release that removes one of two signers, and then makes a head signed by the removed key the newest on the followed branch, without restarting comin itself
- **THEN** comin refuses that head as not signed, and the target keeps its system

#### Scenario: a release adds a signer
- **WHEN** the same test converges its target to a release that adds a signer, and then makes a head signed by the added key the newest, without restarting comin itself
- **THEN** the target converges to that head

#### Scenario: a push deploy changes comin's unit
- **WHEN** `checks.x86_64-linux.fleet-converge-health` runs the restart's program beside a comin that carries another unit's identity or none, while comin deploys, while a switch holds its lock, and with neither
- **THEN** comin is restarted once, after the deployment and the switch have ended; a comin that carries the present identity is not restarted

#### Scenario: a release changes comin's job on a Mac
- **WHEN** `darwinVmTests.aarch64-darwin.fleet-convergence` releases a system whose comin job differs, and a mutant whose activation reloads the job as nix-darwin does
- **THEN** the Mac converges and comin then runs its new job; the mutant's activation ends with comin, which stays stopped

### Requirement: Each converging host runs comin on the deploy branch and builds nothing

`flake.lib.fleetConvergence.hosts` SHALL be `flake.lib.fleetDeployer.targets`, magnetite included, and stibnite, which the deployer leaves out. `flake.lib.fleetConvergence.enrolled` SHALL be a subset of `hosts`, empty until the first pilot starts. `services.comin` SHALL be enabled on each enrolled host and on no other host, and the `fleetConvergence` obligation SHALL be judged on enrolled hosts only.

#### Scenario: nothing enrolled
- **WHEN** every machine check evaluates with `enrolled` empty
- **THEN** each passes, and no host enables comin

#### Scenario: a mutant enables comin on magnetite without its bounds
- **WHEN** `checks.x86_64-linux.fleet-convergence-obligations` judges a fixture in which magnetite is enrolled and enables comin without the lock-wrapped `nix`, and another without `MemoryMax` on comin's unit
- **THEN** each mutant yields exactly one problem naming magnetite

### Requirement: comin follows one remote, the source setting's, on `deploy` behind a manual confirmer

On each converging host, comin SHALL have exactly one remote, the one `flake.lib.fleetConvergence.source` gives, with that setting's credential and no other; `branches.main.name` SHALL be `deploy`; `deployConfirmer.mode` SHALL be `manual`; `exporter.listen_address` SHALL be `127.0.0.1` and `exporter.port` 4243; `postBuildCommand` SHALL run `fleet-converge-gate` and `postDeploymentCommand` SHALL run `fleet-converge-health`.

**Commentary**: today the setting gives the public repository, `https://github.com/cameronraysmith/vanixiets.git`, with no credential, where releases are signed and which every host can reach without one. The operator confirmed that repository on 2026-12-23 and added that the setup must also work with one that refuses an anonymous read (`Every reader takes the source from one setting`). A credential here is a token or a deploy key. As built on 2026-12-23 the obligation holds comin's remote, its credential and its directory to the setting (task 2.11).

#### Scenario: a second remote is declared
- **WHEN** the obligations check judges a fixture host with a second comin remote, with the confirmer not manual, or with the exporter listening on every interface
- **THEN** each mutant yields exactly one problem naming the host

### Requirement: Every reader takes the source from one setting

`flake.lib.fleetConvergence.source` SHALL hold the repository's address, the directory in it that holds the flake, and the host path of a read credential or none. Every program that reads the releases or a commit to deploy SHALL take these from it: comin, the gate, the health check's probe, the deployer, the hand deploy, the advance effects, the release command and the release collection. Each path such a reader takes from the repository SHALL be relative to that directory.

**Reason**: the operator's requirement of 2026-12-23, that the setup also work with a repository that refuses an anonymous read and holds this flake in a subdirectory. The setting is not the whole of a switch of repository, which is not part of this change (design D4).

**Built**: task 2.11. The values stand in the setting itself, in `modules/lib/fleet-convergence.nix`, where the hand deploy reads them too. A credential is offered to the source's host alone, and a credential with a plain-http address fails evaluation. Today the values are the public repository, its top, and no credential.

**Outside it**: names of this repository for another purpose, which are the package and documentation releases, the build service's and the merge queue's own registration, and the telemetry views' static queries. Each has to be looked at when the source ever changes (task 2.12). Until 2026-12-23 this requirement said that nothing else under `modules` or `pkgs` names the repository.

**The deployer's side**: `delegate-fleet-deploys`, `The deployer takes the source from the convergence setting`.

#### Scenario: one value moves every reader
- **WHEN** a mutant changes the setting's address
- **THEN** comin's remote, the deployer's source and the effects' repository change together, and no reader named here holds the address apart from the setting

#### Scenario: a credential that would travel in the clear
- **WHEN** the setting names a credential and a plain-http address
- **THEN** evaluation fails

#### Scenario: a repository that refuses an anonymous read, with the flake in a subdirectory, over fixtures
- **WHEN** `checks.x86_64-linux.fleet-converge-gate` and `checks.x86_64-linux.fleet-converge-health` run against a fixture repository that refuses an anonymous read and holds the flake in a subdirectory
- **THEN** the gate finds the machine key under that directory and the probe counts the remote as answering; a mutant gate that reads from the repository's top and a mutant probe that presents no credential each fail the check

#### Scenario: a target converges from such a repository
- **WHEN** the runtime test's target follows a repository that refuses an anonymous read and holds the flake in a subdirectory, with the credential at the path the setting names, and a release is made there and a push deploy requested
- **THEN** the target converges to that release and writes one convergence line, and the push deploy activates the system that directory's flake gives

#### Scenario: a credential the setting does not name
- **WHEN** `checks.x86_64-linux.fleet-convergence-obligations` judges a fixture host whose comin remote carries a credential other than the setting's
- **THEN** the mutant yields exactly one problem naming the host

### Requirement: comin's builds cannot compile

On each converging host, comin's process environment SHALL carry `NIX_CONFIG` setting `max-jobs = 0` and an empty `builders`. On a NixOS converging host it SHALL also set `always-allow-substitutes = true`.

#### Scenario: comin's environment allows builds
- **WHEN** a converging host's comin environment lacks `max-jobs = 0`, or a NixOS converging host's lacks `always-allow-substitutes = true`
- **THEN** that host's machine check fails with a `fleetConvergence` message naming the host

#### Scenario: a NixOS host substitutes its whole system
- **WHEN** the on-demand VM test converges a NixOS host whose new system is entirely in the fixture cache
- **THEN** comin reports the generation already built and runs no build, the deployment substitutes the system from the fixture cache, and the host builds no derivation

#### Scenario: comin's own build on pyrite
- **WHEN** comin on pyrite builds a head whose system is entirely in the binary cache, and then one whose system has one uncached derivation
- **THEN** the first build substitutes the system with nothing built, and the second fails naming the missing path with nothing built

### Requirement: comin evaluates with the fleet's stock Nix

On each converging host, the `nix` comin runs SHALL evaluate with `flake.lib.fleetNix`, and SHALL NOT be iets or `flake.lib.nixClassic`.

#### Scenario: comin's nix is iets
- **WHEN** the obligations check judges a fixture host whose comin `nix` is `flake.lib.nixClassic` or an iets build
- **THEN** it yields exactly one problem naming the host

### Requirement: comin asks a Mac on mains power to stay awake while it evaluates and downloads

On a converging Mac, the `nix` comin runs SHALL hold the assertion of `caffeinate -s` until it ends. macOS honors that assertion on AC power only, so on battery a Mac sleeps as it would without comin.

**Reason**: on battery the gate accepts nothing, so an evaluation that goes on later delays no release. comin starts `nix` only for a new release, so the Mac sleeps as usual between two.

**Commentary**: this is a request to macOS and no guarantee that a Mac with its lid closed stays awake. A Mac that falls asleep in the middle still runs its earlier system, and the evaluation goes on when it wakes.

#### Scenario: a Mac whose comin runs another nix
- **WHEN** the obligations check judges a darwin fixture host whose comin runs the fleet's Nix without the assertion
- **THEN** it yields exactly one problem naming the host

#### Scenario: an evaluation in a guest
- **WHEN** `darwinVmTests.aarch64-darwin.fleet-convergence` evaluates with the `nix` of comin's job
- **THEN** `caffeinate` holds the assertion while the evaluation runs, and none after it

### Requirement: comin evaluates behind the host's evaluation lock and a memory limit on NixOS

On a NixOS converging host, the `nix` first on comin's unit `path` SHALL be the lock-wrapped `nix`, which takes the host evaluation lock for `nix derivation show` and `nix eval` and for no other subcommand, and comin's unit SHALL set `MemoryMax`.

#### Scenario: an unwrapped nix
- **WHEN** the obligations check judges a NixOS fixture host whose comin `path` starts with an unwrapped `nix`, and another whose comin unit has no `MemoryMax`
- **THEN** each mutant yields exactly one problem naming the host

#### Scenario: the wrapper locks evaluations only
- **WHEN** the lock wrapper's rehearsal runs `nix derivation show`, `nix eval` and `nix build` against a stub while another process holds the lock
- **THEN** the first two wait for the lock and the build runs at once

### Requirement: A converging host's configuration revision is unset

Every converging host's `system.configurationRevision` SHALL be null, on NixOS and on darwin.

#### Scenario: a host sets its configuration revision
- **WHEN** a converging host's configuration sets `system.configurationRevision`
- **THEN** that host's machine check fails with a `fleetConvergence` message naming the option

### Requirement: The gate accepts a generation only when every rule holds

`fleet-converge-gate` SHALL arm the watcher and then confirm to comin, by its id, the generation it judged only when none of the gate's refusal rules in this capability applies. Otherwise it SHALL leave the generation pending and append nothing to the deploy record, except the waiting line that its rule for a host with no attributed commit and its machine-key rule each require.

#### Scenario: the accepting fixture
- **WHEN** `checks.x86_64-linux.fleet-converge-gate` judges a fixture with no hold, a forward commit, a key file holding the machine key the commit names, no rejection and a server host
- **THEN** the gate accepts

#### Scenario: another release becomes pending while the gate arms
- **WHEN** the same check replaces the pending generation between the arming and the confirmation
- **THEN** comin deploys neither, the watcher armed for the judged generation is ended, comin's leftover confirmation is cleared, or the failure to clear it logged, the record gains no line, and the next run judges and accepts the newer generation. A mutant that confirms whatever is pending, one that leaves the watcher, and one that leaves the confirmation, fail the check

### Requirement: Run from comin's build, the gate hands off and returns at once

Run as comin's post-build command (`COMIN_PHASE=build`), `fleet-converge-gate` SHALL read no comin state: after a build whose `COMIN_STATUS` is not `failed` it SHALL hand the generation's id to its own systemd unit or launchd job, start that without waiting for it, and exit 0; after a failed build it SHALL exit 0 and start nothing.

#### Scenario: the post-build run
- **WHEN** `checks.x86_64-linux.fleet-converge-gate` runs the gate with `COMIN_PHASE=build` against a comin whose status never answers, after a built generation and after a failed build
- **THEN** each exits 0 within seconds; the first has written the generation's id and run `systemctl start --no-block fleet-converge-gate.service`, the second neither

#### Scenario: the first convergence in the VM test
- **WHEN** the on-demand VM test's comin builds its first generation, after the push deploy that enrols the host
- **THEN** the gate's own unit accepts it and the host converges, without the gate's timer running

### Requirement: The gate judges a handed generation only once comin submits it

The run a post-build hand-off starts SHALL read `comin status --json` until `deploy_confirmer.submitted` names the handed generation, or comin shows it as the generation it deployed last, for at most `submitWait` seconds, and only then judge whatever is pending, as the timer's run would; a wait that runs out SHALL be logged.

#### Scenario: the bounded wait
- **WHEN** the gate check runs the started gate against a comin that shows the generation submitted on the third read, and again against one that never submits it and has nothing else pending
- **THEN** the first accepts the generation within seconds, and the second logs that comin did not submit it within `submitWait` and accepts nothing

### Requirement: Every read of comin's status has a timeout

Every `comin status` call made by the gate, by `fleet-converge-health` and by the comin wait the deployer and `clan-update-ask` share (`comin-idle-wait`) SHALL have a timeout, so a comin holding its lock cannot hang the caller.

#### Scenario: comin's status hangs
- **WHEN** the gate check's comin stand-in never answers a status read inside the acceptance or during the start wait
- **THEN** the gate does not accept, or ends the wait with its log line, within seconds

#### Scenario: comin's status hangs during the health check or a deploy's comin wait
- **WHEN** `checks.x86_64-linux.fleet-converge-health` runs the health check with a fixture `cominTimeout` of 1 s, and `checks.x86_64-linux.fleet-deploy-request` deploys with a fixture `probeTimeout` of 1 s and `cominWait` of 12 s, each against a comin whose status read never answers
- **THEN** the health check rejects the generation with `comin status did not answer within 1 s` within 3 s, and the deploy ends busy with `an unanswered comin status`, its hold released, after the fixture's `probeTimeout` plus its `cominWait`, not 30 s after the probe

### Requirement: The gate refuses during an active hold

The gate SHALL refuse while the host's deploy record holds any hold line whose `until` lies ahead and that no later release line names, whether or not a newer hold line follows it.

#### Scenario: holds over fixtures
- **WHEN** the gate check judges an active hold, an expired hold and a released hold
- **THEN** it refuses the first and accepts the other two

#### Scenario: an older hold stands after a newer one was released
- **WHEN** the gate check judges a record with a session's active hold, a newer hold after it, and a release of the newer one
- **THEN** it refuses for the older hold; a mutant that reads only the newest hold accepts and fails the check

### Requirement: The gate refuses a backward commit

The gate SHALL refuse unless the generation's `Main:` commit descends from or equals the newest commit attributed to the host by a convergence line, or by a hold line whose `closure` an activation line after it names, or, when there is none, equals the current `deploy` head's `Main:`.

#### Scenario: a backward commit
- **WHEN** the gate check judges a generation whose `Main:` commit is an ancestor of the host's newest attributed commit
- **THEN** the gate refuses

#### Scenario: a hold whose deploy never activated
- **WHEN** the gate check judges a record whose newest hold names a commit, carries a closure no later activation line names, and has expired
- **THEN** the hold's commit is not the base of the backward rule, and the host, with no attributed commit, waits for a push

### Requirement: The gate refuses a host with no attributed commit until a push deploy attributes one

The gate SHALL refuse a generation when the host has no attributed commit: no convergence line, and no hold line whose `closure` an activation line after it names. On the first such refusal for a commit it SHALL append one waiting line naming the commit, with `waiting` equal to `needs-push`, and none later. Only a push deploy that attributes a commit SHALL end the wait; an activation line alone SHALL NOT.

#### Scenario: a host with no attributed commit
- **WHEN** the gate check judges cinnabar and then galena, neither attributed a commit by any line, each twice, and a host whose only line is an activation newer than the pending commit
- **THEN** it refuses each for needs-push with one waiting line per host, reading no trailer, since only a push deploy that attributes a commit ends the wait

#### Scenario: a push deploy attributes a commit
- **WHEN** the on-demand VM test's target, enrolled by a push deploy, has comin build its first generation
- **THEN** the gate does not refuse it for needs-push, and the target converges

### Requirement: The gate refuses a commit naming a machine key the host does not hold

The gate SHALL refuse a generation unless one identity in the host's machine key file, the file the host's configuration gives sops-nix as `sops.age.keyFile`, has as its public half a key that `sops/machines/<host>/key.json` lists at the generation's `Main:` commit in comin's repository. A missing key file holds no identity. On the first such refusal for a commit the gate SHALL append one waiting line naming the commit, with `waiting` equal to `machine-key`, and no second one for that wait.

**Two waits, two lines**: a commit that waits for a push deploy and for its machine key has one waiting line for each. A `key.json` that lists no key is refused with `machine-key`, as a key not held.

**Relies on**: `world-assumptions` A593.

**Commentary**: an identity is one private key in the key file. A replaced machine key leaves the file with two, the new one first and the earlier one second, and either counts.

#### Scenario: the commit names a key the host does not hold
- **WHEN** the gate check judges a host whose key file holds one identity, pending a head whose `Main:` commit lists another public key in the host's `key.json`, twice, and then, with no deploy in between, with that key's identity added to the key file
- **THEN** it refuses the first two for machine-key, appending one waiting line for the commit, and accepts the third

#### Scenario: a replaced key beside the earlier one
- **WHEN** the gate check judges a host whose key file holds a new identity followed by the earlier one, pending a head whose `Main:` commit still names the earlier key, and then a head whose `Main:` commit names the new one
- **THEN** it accepts both and appends nothing

### Requirement: The machine-key rule reads only the key file and the commit

The gate's machine-key rule SHALL read no list of paths, no diff between commits and no `Needs-Push:` trailer, and no deploy record line SHALL end its refusal. When the public halves of the key file's identities cannot be derived, or `key.json` is missing or cannot be read at the `Main:` commit in comin's repository, the gate SHALL refuse with `machine-key-unknown`, a reason in its log, and append nothing. The gate SHALL write public halves only, never an identity.

**No alert of its own**: `machine-key-unknown` writes no waiting line, so it reaches a person by the post for a refusal that has lasted over an hour. A `key.json` deleted on `main` ends there, and does not pass by itself.

#### Scenario: files that no deploy sends change
- **WHEN** the gate check judges pyrite pending a head whose `Main:` commit re-encrypts the stored copy of pyrite's machine key under `sops/secrets/pyrite-age.key` to other readers and changes pyrite's ZFS key file, with `sops/machines/pyrite/key.json` unchanged
- **THEN** it accepts and appends nothing

#### Scenario: a push deploy does not end the refusal
- **WHEN** the gate check judges a host refused for machine-key again after a hold line, an activation line naming that hold's closure and a release of the hold
- **THEN** it still refuses for machine-key and appends no second waiting line

#### Scenario: the key cannot be compared
- **WHEN** the public halves of the key file's identities cannot be derived, or comin's repository cannot show `sops/machines/<host>/key.json` at the `Main:` commit
- **THEN** the gate refuses with `machine-key-unknown`, a reason in its log, and appends nothing

### Requirement: A host's gate is enabled only with a gate that knows the machine-key wait

The `fleet-converge-gate` package SHALL state, as data that evaluation reads, the `waiting` values its record judge accepts, and the judge SHALL accept exactly those. The `fleetConvergence` obligation SHALL fail the machine check of an enrolled host outside `flake.lib.fleetConvergence.observeOnly` unless those values include `machine-key`.

**Reason**: a gate from before the value reads a record that holds a `machine-key` waiting line as unreadable and refuses everything. With this check no commit can enable a host's gate before the gate knows the value, so that order does not rest on a migration step.

#### Scenario: a gate enabled before the gate knows the value
- **WHEN** the obligations check judges a fixture host that is enrolled and not observe-only, with a gate package that states `needs-push` alone, and again with one that states `needs-push` and `machine-key`
- **THEN** the first yields exactly one problem naming the host, and the second yields none

#### Scenario: the stated values are the judge's own
- **WHEN** the gate check runs a mutant gate that states `machine-key` among its values while its judge refuses a record holding a `machine-key` waiting line
- **THEN** the check fails

### Requirement: The gate on magnetite holds a release only for the nixbot work it would cut off

On magnetite, the gate SHALL judge nixbot's work after every other rule, from nixbot's loopback metrics endpoint and from the units that the generation's own `switch-to-configuration dry-activate` says it would stop, restart, reload or start. It SHALL NOT run that program for a generation that another rule refuses, and it SHALL read the endpoint after the program has ended:

1. It SHALL refuse with `nixbot-step` while an effect run or a work item of the kinds `effect`, `effects`, `event-restart` or `scheduled` is pending or running (`nixbot_effects`, `nixbot_work_queue`), whatever the switch would touch.
2. Otherwise it SHALL accept when the switch would touch none of `flake.lib.fleetConvergence.buildNeeds`. The gate reads the lines of the dry activation that begin with `would `. One of these that it does not know, and an output without the line `would activate the configuration...`, SHALL count as a touched unit of that list; a line that begins otherwise, as those of the difference between the two systems do, says nothing.
3. Otherwise it SHALL refuse with `nixbot-busy` while a build is `evaluating` or `building` (`nixbot_builds`), for at most ten minutes from its first refusal of that generation with `nixbot-step` or `nixbot-busy`, whatever it refused for in between, and accept after it. Pending builds SHALL NOT hold a release.
4. It SHALL refuse with `nixbot-unknown` when the endpoint does not answer, a series named here is missing, or the dry activation fails. This refusal SHALL NOT end by itself.

`buildNeeds` SHALL name these units of magnetite: `nixbot.service`, `nixbot.socket`, `nix-daemon.service`, `nix-daemon.socket`, `postgresql.service`, `niks3.service`, `nginx.service`, `gitea-mq.service`, `dnsmasq.service`, `firewall.service`, the tincr daemon's unit and `sshd.service`. Evaluation SHALL fail when magnetite's configuration has no unit of one of these names, and when a unit that one of nixbot's units requires, wants or binds to is neither in the list nor in a second list that gives a reason for leaving it out.

**Reason**: nixbot takes its unfinished builds up again after a restart (`nixbot/recovery.py` at the locked revision), those that ran included. With `modules/nixos/nixbot-effects-claim.patch` it also takes up a finished build whose effects it had not yet written down, which no metric shows. It never runs an effect of a push again that had begun. So a cut effect is lost work, or half a publication, and a cut build only time. A build that fetches or a remote builder's connection can also fail when the name service, the network or the store's daemon restarts under it, and a failed build is not taken up again; that is what the wait for running builds protects. The ten minutes bound it, because evaluations run one after the other, and a long queue always has a build running.

#### Scenario: a release that touches nothing a build needs
- **WHEN** the gate check judges magnetite with 13 builds pending and one evaluating, no effect pending or running, and a dry activation that names `perses.service` alone
- **THEN** the gate accepts

#### Scenario: an effect under way
- **WHEN** the gate check judges the same generation with one effect running, and again with one `effect` work item pending
- **THEN** the gate refuses both with `nixbot-step`

#### Scenario: a release that restarts something a build needs
- **WHEN** the gate check judges, for each unit of `buildNeeds`, a dry activation that names it, with one build running, with builds pending alone, and with one build running and a first refusal 11 minutes old
- **THEN** the gate refuses the first with `nixbot-busy` and accepts the other two

#### Scenario: nixbot or the dry activation does not answer
- **WHEN** the gate check judges magnetite with the endpoint unanswered, with each named series missing, and with a dry activation that fails
- **THEN** the gate refuses each with `nixbot-unknown`, also after 11 minutes and after an hour

#### Scenario: refusals of several kinds
- **WHEN** the gate check judges one generation that would restart nixbot, with an effect running, then under a hold, then with a build running, and again with a build running 11 minutes after the first of these; and once more for a newer generation at that time
- **THEN** the gate refuses the first three with their own codes, accepts the fourth, and refuses the newer generation with `nixbot-busy`

#### Scenario: a dry activation prints an unknown line
- **WHEN** the gate check judges a dry activation that names `perses.service` alone and prints an unknown line that begins with `would `, with one build running, again when the first refusal is 11 minutes old, and once with an unknown line that begins otherwise
- **THEN** the gate refuses the first with `nixbot-busy` and accepts the other two

#### Scenario: a generation that another rule refuses
- **WHEN** the gate check judges a generation whose `Main:` commit a rejected line names, and whose `switch-to-configuration` would leave a file behind
- **THEN** the gate refuses it, and the file does not exist

#### Scenario: a merge's effects outlive a restart of nixbot
- **WHEN** the machine test restarts nixbot after the build of a push to the default branch has succeeded and before nixbot has written its effects down, once in the build's first run and once in the run that an earlier restart began
- **THEN** each push's effect runs afterwards, exactly once

#### Scenario: builds outlive a restart of nixbot
- **WHEN** a machine test restarts nixbot while one build runs, one is evaluated and one is pending
- **THEN** all three end with a verdict, without a new push

### Requirement: Why a host waits is a metric

At every run the gate SHALL write, for the host's textfile collector, at most one series `vanixiets_converge_waiting_since_timestamp_seconds{code="<refusal>",commit="<12 digits>"}`: the Unix time at which the wait for that code began, and the pending generation's `Main:` commit. It SHALL write none when it accepts, when no generation is pending, and when the host has converged. The gate SHALL write no deploy record line for it. The codes SHALL be one list in `flake.lib`, which the gate check compares with the gate's own, and the dashboard's words for them SHALL cover every code of that list. On a host without a textfile collector the dashboard SHALL say that the reason is not known.

**Reason**: the store can then say why a machine does not have a release yet. A new kind or value in the deploy record would make the whole record unreadable to an older gate, so a host that returns to its previous system would refuse everything, and `ConvergenceBehind` takes a waiting line for an excuse without an end.

#### Scenario: a reason that changes
- **WHEN** the gate check judges one generation three times, refusing with `nixbot-step`, then with `nixbot-busy`, and then accepting
- **THEN** the file holds one series for each refusal in turn and none at the end, and the deploy record has gained no `waiting` line

### Requirement: The gate refuses a rejected commit

The gate SHALL refuse a generation whose `Main:` commit a rejected line on the host names.

#### Scenario: a rejected commit
- **WHEN** the gate check judges a generation whose `Main:` commit has a rejected line
- **THEN** the gate refuses

### Requirement: The gate refuses a release that is not a proposed commit of main

The gate SHALL refuse a generation unless its deploy commit has exactly the files of its `Main:` commit, that commit is on the source's `main`, and the first-parent line of `deploy-proposed`, without `main`'s own commits, names it, each as comin's repository on the host shows it. When one of the three cannot be read there, the gate SHALL refuse with `unproven`. None of these refusals SHALL append a line to the deploy record, and the gate SHALL judge the generation again at its next run.

**Reason**: the signature says who released a commit, not what. These rules hold on the host whatever program made the release or moved the branch. comin fetches every branch at once, and a release is made only after its commit is on `main` and proposed, so all three arrive with the release; a branch that is behind looks like one without the commit, which is why no such refusal is final. A release with other files can never be accepted, but a rejected line would name its `Main:` commit, which is a good one and may be released again.

#### Scenario: a release with other files
- **WHEN** the gate check judges a deploy commit that carries another tree than its `Main:` commit
- **THEN** the gate refuses it with `other-files`; a mutant that does not compare the trees accepts and fails the check

#### Scenario: a branch that comin has not fetched far enough, or not at all
- **WHEN** the gate check judges a release whose commit `main`, or `deploy-proposed`, does not hold as last fetched, then with that branch missing, and again once the branch is there
- **THEN** it refuses with `off-main`, `unproposed` and `unproven`, writes nothing to the record, and accepts at the end; mutants that take the commit off `main`, the unproposed one or the unread branch, and one that records the refusal as a rejection, each fail the check

#### Scenario: a commit of main names a commit in its message
- **WHEN** a commit of `main` below the first proposal carries a `Main:` trailer that names an unproposed commit, and the gate check judges a release of that commit
- **THEN** the gate refuses with `unproposed`

#### Scenario: a release on a commit that is no release
- **WHEN** the gate check judges a release whose first parent is an unsigned commit on `deploy`
- **THEN** the gate accepts it as it would without that commit

#### Scenario: other files are posted at once
- **WHEN** the gate check judges a release with other files under a hold, then again five minutes and two hours later
- **THEN** the first judgement posts once at high priority, naming the release and its `Main:` commit, and the later ones post nothing; mutants that wait an hour, name the hold instead, or post at default priority fail the check

### Requirement: The gate accepts on a laptop only on AC power, and on a NixOS laptop only when idle

On a host tagged `laptop`, the gate SHALL refuse unless the host is on AC power. On a NixOS laptop it SHALL also refuse unless the console has been idle for at least 1800 s. On a Mac it SHALL read no idle time, and SHALL refuse with `no-session` while a user whose home declares a home-manager agent for the `gui` domain has no desktop session. A console SHALL count as idle at once while no session is active on it, while its active session is locked (logind's `LockedHint`), and while its active session is a login screen (`Class` `greeter`). Only the active session of the seat `seat0` SHALL be read, so a login over SSH neither keeps a locked desktop in use nor makes an unlocked one idle.

**Reason**: a desktop need not set logind's idle hint, and pyrite's does not, so a host that only read the hint would take no release while anyone is logged in. An activation of a Mac leaves the desktop's programs running, so an idle rule would only delay it. home-manager ends an activation in which such an agent cannot be loaded.

#### Scenario: laptop conditions over fixtures
- **WHEN** the gate check judges a laptop active 60 s ago, and a laptop idle for 2000 s on battery
- **THEN** it refuses both

#### Scenario: a Mac in use
- **WHEN** the gate check judges a Mac active 60 s ago on AC power, the same Mac on battery, and one whose home needs a desktop session that is missing
- **THEN** it accepts the first and refuses the other two, with `laptop-battery` and `no-session`

#### Scenario: a locked console and a login screen
- **WHEN** `checks.x86_64-linux.fleet-converge-gate` reads a console whose session is unlocked and has no idle hint, one whose session is locked, and one that shows a login screen
- **THEN** the first counts as in use and the other two as idle without bound, and a gate that ignores either of the two is rejected

### Requirement: The deploy record's line kinds

The deploy record SHALL admit exactly the activation, hold, release, convergence, rejection and waiting lines this capability defines, each carrying `kind` (`activation`, `hold`, `release`, `converged`, `rejected` or `waiting`), except activation lines written before this change, which carry none and are activations. The gate SHALL refuse when it reads any other line kind.

#### Scenario: an unknown line kind is read
- **WHEN** the gate check reads a deploy record containing a line with an unknown key set
- **THEN** the gate refuses and names the line, rather than ignoring it

### Requirement: Hold, release and waiting lines

A hold line SHALL be `{"host","kind","hold","by","session","commit","closure","until","ts"}`, where the deployer writes `closure` and `session` is present when the request named one, is `hand` on the hold a person's `clan-update-ask` writes and `repair <first 12 digits of the commit it built>` on the one a person's `fleet-repair` writes, whose `commit` is the newest commit attributed to the host and never its own, a release line `{"host","kind","release","by","steering","ts"}`, where `steering` is `true` and present only for a release by a steering key, and a waiting line `{"host","kind","waiting","commit","ts"}` whose `waiting` is `needs-push` or `machine-key`.

`deploy-record-append` SHALL refuse, appending nothing, a line of any kind whose `host` is no host name NixOS admits, and a call with more than one object. It SHALL refuse in the same way a hold or release line whose id is not 12 hexadecimal digits, or whose `by` or `session` is not 1 to 128 letters, digits, spaces or `.`, `_`, `@`, `+`, `-`. It SHALL also refuse in that way a hold or release line with a quote, a control character or another character a shell reads in any value. A host whose name it refuses SHALL fail to evaluate. `fleet-deploy-request` and `clan-update-ask` SHALL show no such character of a hold they read, and SHALL give no command for a hold whose id has another form.

**Reason**: a hold's id comes back in a command that a person is asked to paste as root, and its `by` and `session` in the text beside it, so a text of someone's choosing there would be read as the program's own. The activation line passes the same helper, and a refused line fails the activation, so nothing about it is judged that evaluation has not judged before. The reason of a rejection stays free text, since a refused rejection would let the gate take the release again.

#### Scenario: the gate reads each
- **WHEN** the gate check reads one fixture line of each of these kinds
- **THEN** it accepts each as known and reads its fields

#### Scenario: a planted text in the record
- **WHEN** `checks.x86_64-linux.deploy-record-order` appends every kind of line the programs write, and lines with a quote, a line break, a command substitution, an escape sequence or too many characters in the id, the host, `by` or `session`
- **THEN** every written line is appended unchanged and every planted one is refused; a mutant without each rule appends it

#### Scenario: a hold written past the helper
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` and `checks.x86_64-linux.clan-update-ask` give way to a hold whose id and `by` hold a quote, a line break and a command
- **THEN** each names the hold with those characters replaced, says that its id has a form no deploy program writes, and prints no command; mutants that give the command or show the texts as they stand fail

### Requirement: Convergence and rejection lines name the deploy commit and its main commit

A convergence line SHALL be `{"host","kind","converged","commit","closure","generation","ts"}` and a rejection line `{"host","kind","rejected","commit","reason","ts"}`, with `kind` `converged` and `rejected`; `converged` and `rejected` name the `deploy` commit and `commit` its `Main:` commit. `generation`, the N of the system profile link the health hook set for the release, SHALL be present only when that link's system is the deployed closure and the running system. `activated` SHALL be `false` on the line of a release that left the system as it was (`A release that leaves the system as it is gets a convergence line`) and absent on every other.

**Commentary**: until 2026-12-23 `generation` was the number in comin's own profile. comin sets no profile under the operation `test`, so the number is now the system profile's (`A release becomes the system a host starts from only after it is confirmed`); the check and the runtime test named as witnesses were written for comin's profile until task 5.12 lands.

#### Scenario: the hook writes a convergence line
- **WHEN** `fleet-converge-health` passes in the VM test
- **THEN** the appended line names the `deploy` commit, its `Main:` commit, the closure and the generation

### Requirement: The activation line names the system profile generation

The activation line SHALL be `{"host","kind","closure","previous_closure","generation","ts"}` with `kind` `activation`. Its `generation` SHALL be the number of the `/nix/var/nix/profiles/system-<N>-link` that `/nix/var/nix/profiles/system` names, read at activation, and SHALL be present only when that link resolves to the activated system. `previous_closure` SHALL be absent when no system was running.

**Commentary**: the activation line of a convergence carries no `generation`: comin activates with the operation `test`, which sets no profile, and the system profile is set only after the release is confirmed (`A release becomes the system a host starts from only after it is confirmed`).

#### Scenario: the activation line names its generation
- **WHEN** `checks.x86_64-linux.deploy-record-order` runs the record script with a system profile link `system-42-link` resolving to the activated system, and again with the link resolving to another system
- **THEN** the first line carries `"generation":"42"` and the second carries no `generation`

### Requirement: The telemetry store keeps every field of the deploy record

`devloop.deploy_record` SHALL keep `host` as its only primary key column and have the ordinary columns `kind`, `closure`, `previous_closure`, `generation`, `commit`, `hold`, `release`, `by`, `session`, `until`, `converged`, `rejected`, `reason`, `waiting`, `activated` and the time index `ts`. Its ingest pipeline SHALL read `ts` with or without milliseconds and SHALL set `kind` to `activation` for a line without one.

#### Scenario: one line of each kind is shipped
- **WHEN** `vmTests.x86_64-linux.devloop-ingest` appends one line of each kind to a host's deploy record within one second through the append helper
- **THEN** a query of `devloop.deploy_record` returns six rows for the host, each with its kind and every field the line carried

### Requirement: Every deploy record line of a host has a later timestamp than the one before

Every writer SHALL append to the deploy record through `deploy-record-append`, which holds an exclusive lock on `/var/log/deploy-record.jsonl.lock` while it reads the last line's `ts` and appends, stamps `ts` in UTC at millisecond precision, and stamps the last line's `ts` plus 1 ms when the clock is not later than it.

#### Scenario: two lines in one millisecond
- **WHEN** `checks.x86_64-linux.deploy-record-order` runs the helper twice with a clock fixed at one millisecond
- **THEN** the second line's `ts` is the first's plus 1 ms, and both lines are kept

#### Scenario: a clock that steps back
- **WHEN** the check runs the helper with the clock one second behind the last line
- **THEN** the new line's `ts` is the last line's plus 1 ms

### Requirement: Readers of the deploy record take the newest line with a closure

The deployer's health check and devloop-reconcile SHALL compare the running system with the newest deploy record line, and the newest stored row, that carries a `closure`, not with the last line or row.

#### Scenario: a hold line is last
- **WHEN** `checks.x86_64-linux.deploy-record-order` runs the readers' program over a record whose last lines are a hold and a release after an activation line naming the running system, and over a record of one hold line
- **THEN** it names the activation's closure for the first and no closure for the second, and `checks.x86_64-linux.fleet-deploy-request` deploys a host whose record ends in hold and release lines without reporting another closure

### Requirement: A convergence line follows only a passing health check

`fleet-converge-health` SHALL append a convergence line only after a passing health check and an accepted confirmation, and on NixOS only after the release was made the system the host starts from. The one line without a health check of its own is that of a release for which nothing was activated.

#### Scenario: a failed health check writes no convergence line
- **WHEN** the on-demand VM test converges a host whose new generation contains a failing unit
- **THEN** the host's deploy record gains no convergence line for that commit

### Requirement: No watcher is armed beside another activation

Just before it arms a watcher on a NixOS host, `fleet-converge-gate` SHALL try the lock that `switch-to-configuration` holds for its whole run, `/run/nixos/switch-to-configuration.lock`, drop it at once, and refuse with `activating` when another process holds it.

**Reason**: a watcher armed beside another activation is given that activation's system as the one the host runs, and would return the host to it. The lock is dropped at once because an activation that starts while it is held dies.

**The deployer's side**: `delegate-fleet-deploys`, `The deployer arms and switches only while no other activation runs`.

#### Scenario: an activation runs when the gate would arm
- **WHEN** `checks.x86_64-linux.fleet-converge-gate` judges a pending generation on a fixture host where another process holds the switch lock, and again once it is free
- **THEN** the first refuses with `activating` and arms nothing, and the second arms and accepts; a mutant that does not try the lock arms in the first case

### Requirement: The gate and the health check run with what their unit provides

`fleet-converge-gate` and `fleet-converge-health` SHALL find every program they run on the PATH their unit gives them, and their checks SHALL run them with exactly that PATH.

**Reason**: the first runtime run found the gate without a shell on its unit's PATH, so it refused every release, while the fixture checks, run with a fuller PATH, passed.

#### Scenario: the unit's PATH and no more
- **WHEN** `checks.x86_64-linux.fleet-converge-gate` and `checks.x86_64-linux.fleet-converge-health` run their programs with the PATH rendered for their unit
- **THEN** every case passes, and a mutant unit that lacks one program the gate runs fails the check

### Requirement: The gate and the deployer exclude each other on a host

The gate SHALL treat a hold line as starting a deploy through the deployer, and SHALL accept nothing while comin reports a deployment in progress or a rollback watcher other than the one it arms runs on the host. The deployer SHALL append the hold line before it activates. It SHALL start activating only once `comin status` on the target reports no evaluation, build or deployment in progress, no rollback watcher runs there and, on NixOS, no `switch-to-configuration` holds `/run/nixos/switch-to-configuration.lock`. It SHALL count a host without comin or without that file as idle. One read SHALL ask for the watchers, then comin, then the lock, which it SHALL NOT take.

**Reason**: reading comin as idle is not enough. comin can read idle for an instant while a release it accepted is under way, and it reads idle after a rejection while the watcher is still returning the host. The gate arms its watcher under the deploy record's lock before it accepts, so a running watcher marks a convergence that is not yet settled. A switch that hangs can outlast its watcher, and a deploy beside it would set the system profile and fail on the lock before the boot entry. Added on 2026-12-23; the wait is one program, `comin-idle-wait`, shared with the hand deploy. The deployer stops no running watcher when it arms its own (`delegate-fleet-deploys`).

#### Scenario: a request arrives mid-convergence
- **WHEN** the VM test sends a deploy request while comin is activating a generation
- **THEN** the deployer's activation starts only after comin's deployment ended, and the gate accepts nothing while the hold is active

#### Scenario: comin reads idle while a watcher runs
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` deploys to a fixture target whose comin reads idle while a rollback watcher runs there, and `checks.x86_64-linux.fleet-converge-gate` judges a pending generation on a host where another watcher runs
- **THEN** the deploy arms no watcher and activates nothing until that watcher has ended, ending busy when it outlasts the wait, and the gate accepts nothing

#### Scenario: a switch outlasts its watcher
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` and `checks.x86_64-linux.clan-update-ask` deploy to a fixture NixOS target where no watcher runs and comin reads idle while a switch holds its lock, once until a later read, once throughout, and once from the moment comin is read
- **THEN** the first deploy activates after the switch ended, the others activate nothing and end busy naming the switch's process. A lock on the same inode of another filesystem, a shared try of the lock and the file on a Mac hold up nothing. Mutants that read no switch, read it before comin, compare the inode alone or count a shared try fail

### Requirement: A hold lasts 24 hours unless its requester asks for up to 72

A hold's `until` SHALL be 24 h after its `ts` by default. `deploy <machine> [<commit>] --hold <hours>` SHALL set it to that many hours for 1 to 72 hours, and SHALL be refused above 72.

#### Scenario: hold lengths over fixtures
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` parses a request without `--hold`, with `--hold 72` and with `--hold 73`
- **THEN** the first two write holds of 24 h and 72 h, and the third is refused with status 3

### Requirement: Only the requesting session or the person steering releases a hold

`release <machine> [--session <id>]` SHALL append one release line for every active hold on the host that its caller may release. A session may release the holds its own requests set (same requester and `--session`). The person steering's own key may release every active hold but that of a hand deploy that has not finished. It SHALL be refused when there is none. No `release` SHALL end a hand deploy's active hold while no activation line after it names its closure: it is refused, naming that hold and its `until`. `hand` SHALL be a reserved session name no request may give.

**Reason for the exception**: with a hand deploy's hold gone while it still runs, a release or a deploy may activate at the same time as the hand deploy. A rejected release may then stay the running system, and the running and start-up systems may differ until the next deploy. That hold ends with the hand deploy, or at its `until`, at most 24 h after it was written. Once the activation line is there, a steering key releases the hold; the switch that wrote the line may still run then, and the gate refuses while it holds the switch lock.

#### Scenario: release over fixtures
- **WHEN** the check sends `release pyrite` from the holding session, from another session of the same requester, and with the person steering's own key
- **THEN** the first and third append a release line, and the second is refused

#### Scenario: release of a hand deploy's hold over fixtures
- **WHEN** the check sends `release beta` against an active hold whose session is `hand` without `--session`, with `--session s-1`, with `--session hand`, and with the steering key
- **THEN** each is refused, the steering key's naming the hold and its `until`, and nothing is appended; `deploy alpha --session hand` is refused too; a mutant whose steering key releases the hold fails the check

#### Scenario: more than one active hold
- **WHEN** the check sends `release pyrite` from a session that set two holds still active on pyrite beside another session's active hold, and then with the steering key
- **THEN** the first appends a release line for each of the session's two holds and none for the other session's, and the second releases that one; a mutant that releases only the newest hold fails the check

### Requirement: A deploy that finds an older unfinished hold gives way

`fleet-deploy-request` and `clan-update-ask` SHALL each append their hold first, then read the record. An older hold is unfinished when it is neither released nor expired and no later activation line names its closure. A hand deploy's hold is unfinished while it is active, whether an activation line follows it or not. When an older hold is unfinished, the newer SHALL release its own hold, activate nothing and end busy, naming the older hold and what ends it. Unless that hold is a hand deploy's, `clan-update-ask` SHALL also print the command that releases it on the host. For a hand deploy's hold both SHALL name its age and who set it, and, once an activation line after it names its closure, how to release it, on the condition that its run is known to have ended. A finished deploy's hold SHALL NOT stop a later one.

**Reason**: a deploy through the deployer and a hand deploy would otherwise activate at once. Until 2026-12-23 the deployer refused a `deploy` while a hand deploy's hold was the newest active one, reading the record before it appended its own hold, and the hand deploy read no hold. A model of the design found the order in which both activate. Appends go through the record's lock, so of two deploys that start together at least one finds the other's hold. A host that restarts into a hand deploy's system writes the activation line while that deploy can still switch from the workstation, so the line does not show its end; the release of its hold does.

**Built**: tasks 5.10 and 5.15, in the commit `feat(fleet-deployer): start only from a deploy that proved healthy`. A request that activates nothing, and a hand deploy at its end, release their own hold alone. A hold that carries no closure counts as unfinished; on 2026-12-23 every hold line in the records of pyrite, cinnabar and magnetite carried one.

**Printed by the hand deploy**: three things, in this order. First, how to tell whether the older deploy is dead (whether that request's watcher runs on the host, and how old its hold is). Second, the `deploy-record-append` command, which releases exactly that one hold, by its id, and whose release line names a person at the host in `by`. Third, that a deploy still under way would then no longer be kept apart from this one. When the older hold is a hand deploy's, its age and the person to ask are printed, and the command only once its system was activated.

#### Scenario: a session's deploy during a hand deploy
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` sends `deploy beta` while a hand deploy's hold on beta is active and no activation names its closure
- **THEN** the request appends its hold and a release of it, runs nothing on the target and exits 4 naming the hand deploy's hold, its age and who set it. A mutant that reads the record before it appends fails the check's case of two deploys that start together

#### Scenario: a hand deploy during a session's deploy
- **WHEN** `checks.x86_64-linux.clan-update-ask` runs against a target whose record holds a session's active hold with no activation of its closure
- **THEN** the program appends its hold and a release of it, does not update the host and exits 4 naming the session's hold; it prints, in this order, how to tell whether that deploy is dead, the `deploy-record-append` command that releases that one hold, by its id, on the host as root with a person at the host as `by`, and that a deploy still under way would then no longer be kept apart from this one; after that command is run, a second run updates the host; a mutant that reads no hold updates the host at once and fails the check. Against an older hand deploy's unfinished hold the program gives way in the same way and prints no command

#### Scenario: a hand deploy whose system was activated and whose hold is active
- **WHEN** both checks deploy to a target whose record holds an active hold with session `hand` followed by an activation of its closure, and again once that hold is released
- **THEN** the first of each activates nothing, exits 4 and names the hold, its age, who set it and how to release it once that run is known to have ended. The second goes ahead. Mutants that take the activation line for the hold's end deploy at once and fail

#### Scenario: a finished deploy's hold
- **WHEN** either check runs against a target whose record holds a session's active hold followed by an activation of its closure
- **THEN** the later deploy goes ahead, and when it releases its own hold the session's hold is the active one again

### Requirement: A merged commit does not release a hold

No component SHALL append a release line, or treat a hold as ended, because a commit was merged or `deploy` advanced. A hold SHALL end only by a release line or by its `until`.

#### Scenario: a merge during a hold
- **WHEN** the gate check judges an active, unreleased hold with a newer vetted commit than the hold's commit
- **THEN** the gate refuses

### Requirement: A hand deploy holds its host only while it runs

`clan-update-ask` (`just host update-ask`) SHALL append a hold before it waits for comin, with `by` the person running it as `flake.lib.personOf` maps the local account, `session` `hand`, the commit and closure it deploys and `until` 24 h after its `ts`. When its update ends, activated or not, it SHALL append a release of that hold. The hold line and an activation line after it that names its closure SHALL attribute the commit to the host, as a deployer's do.

**Reason**: the hold does two things while the hand deploy runs. The gate accepts nothing, so comin and the hand deploy do not activate at once, and the hold's commit and closure are what attribute the deployed commit to the host afterwards. It need not outlast the deploy: a hand deploy deploys only `main`'s newest commit, and the gate refuses anything older than what the host runs. The 24 h are a bound for a run that dies before it can release, not a pause. They must outlast every run: after the wait for comin, `clan machines update` evaluates, builds and switches in one command, and a hold that runs out before the switch lets the gate accept a release beside it.

**Commentary**: until 2026-12-23 this hold stayed for its 24 h after an update that activated, and could be released early only with a steering key, so the program stopped for a person without one. That stop went with the stay. A release the program cannot append, because the target no longer answers, is left to the hold's `until`. No `release` ends such a hold before then while the deploy has not activated, a steering key's included (`Only the requesting session or the person steering releases a hold`).

#### Scenario: the hold and its release
- **WHEN** `checks.x86_64-linux.clan-update-ask` runs the program against a fixture target as the alias account `crs58`, and `checks.x86_64-linux.fleet-converge-gate` judges the record it leaves
- **THEN** the record holds a hold line by `cameron` with session `hand` and `until` 24 h after its `ts`, then the activation line, then a release of that hold. The gate finds no active hold and takes the hold's commit as the host's attributed commit

#### Scenario: an update that fails
- **WHEN** the check's clan update fails before activating, in a second run after activating, and in a third on a target that cannot be reached afterwards
- **THEN** the first two records gain a release of the hold, the third keeps the hold until its `until` and the run says so, and every run exits with clan's status

### Requirement: A hand deploy waits for comin to be idle

`clan-update-ask` SHALL, after appending its hold and before `clan machines update`, wait until no watcher, no comin work and no switch keeps the target busy. It SHALL wait through the deployer's comin wait (`comin-idle-wait`, with `cominWait` and `probeTimeout` from `flake.lib.fleetDeployer.requestConfig`), and count a host without comin as idle. When the target is still busy after `cominWait`, it SHALL release its hold, activate nothing, and exit 4 with the deployer's message.

#### Scenario: comin idle, busy then idle, and absent
- **WHEN** `checks.x86_64-linux.clan-update-ask` runs against a target whose comin is idle, one whose comin is busy for one read and idle by the next within the fixture's `cominWait` of 6 s, and one without comin
- **THEN** each run appends its hold, then reads comin's status, and updates the host only after the last read

#### Scenario: comin busy past the wait
- **WHEN** the check runs against a target whose comin stays busy past the fixture's `cominWait`, and a mutant of the program that skips the wait against the same target
- **THEN** the program's record gains the hold and its release, the host is not updated, and the run exits 4 with `comin on beta had a build and a deployment in progress for 6 s; hold <id> is released`; the mutant updates the host and fails the check

### Requirement: The watcher is armed before every convergence and confirmed only by a passing health check

`fleet-converge-gate` SHALL arm `fleet-deploy-watch <id> 7200 300 <rejected line>` before it confirms the generation to comin, where the rejected line names the host, the `deploy` commit and its `Main:` commit. It SHALL pass the watcher the system the host runs and the system it starts from, both read at the arming. `fleet-converge-health` SHALL confirm that watcher locally (`fleet-deploy-watch --confirm <id>`) only after a passing health check, run after a 60 s settle.

**Return**: the watcher puts the running system and the start-up system back separately, each to what the arming read (`delegate-fleet-deploys`, `The rollback watcher returns the target to the systems it was armed with`). A switch that still runs when the return starts is waited for, and a host that is not back is posted as such (same requirement). On nix-darwin a rejection SHALL return the host also when the running system's link has not changed, unless the release is the system the host ran: nix-darwin moves that link last, so a failed activation leaves part of the release under the old one. The watcher SHALL hold a Mac awake on AC power until it ends.

**Reason**: a watcher that reads the running system after it has started takes a quicker activation's new system for the old one. And a watcher that makes the system it returns to the start-up system would, after a push that was confirmed, found unhealthy and left running, make that unhealthy system the start-up system when the next release fails. A model of the design found that order. Added on 2026-12-23 and built the same day (task 5.14).

A host that takes releases SHALL have what its gate needs to start the watcher, or its machine check fails: `fleet-deploy-watch` in the PATH of the gate's unit or job, and on nix-darwin the watcher's launchd job and its files under `/etc/fleet-deploy-watch`. When the watcher does not start, the gate SHALL accept nothing, keep nothing it wrote for that watcher, and log one line. It SHALL treat that as a refusal, `no-watcher`, which is posted once when it has lasted over an hour from the first failed start.

#### Scenario: an activation quicker than the watcher's start
- **WHEN** `checks.x86_64-linux.fleet-deploy-watch` arms a watcher naming system A on a fixture host that already runs system B when the watcher starts, and gives it no verdict
- **THEN** the watcher returns the host to A when its window ends

#### Scenario: a convergence that cuts the host off
- **WHEN** the VM test converges a host to a generation that drops its network
- **THEN** the watcher returns the host to its previous closure within 360 s of activation, and appends one rejected line

#### Scenario: a release fails on a host that runs an unhealthy push
- **WHEN** `checks.x86_64-linux.fleet-deploy-watch` arms a watcher on a fixture host that runs system U and starts from system P, a release R is activated, and the watcher is given a rejection
- **THEN** the host runs U again and still starts from P; a mutant that sets the start-up system to the system it returns to leaves the host starting from U and fails the check

#### Scenario: a Mac that the fleet deployer does not deploy
- **WHEN** `darwinVmTests.aarch64-darwin.fleet-convergence-stibnite` gives a guest named stibnite, with a person logged in, a good release and then one that fails its health check, and a mutant whose rollback watcher is not installed
- **THEN** the guest confirms the first and returns from the second to the first; the mutant takes no release

#### Scenario: the watcher does not start
- **WHEN** `checks.x86_64-linux.fleet-converge-gate` lets the start of the watcher fail, on NixOS and in the step of a Mac
- **THEN** no generation is accepted, neither `failed-at-arm.json` nor `unsettled` stays, and the log names the failure in one line

#### Scenario: the watcher does not start for an hour
- **WHEN** the same check judges an acceptable generation, with the arm step of a Mac and of a server, once with a failed start followed by a good one, and once with failed starts for over an hour, also after a hold that was posted
- **THEN** the first gives no post, and the second one post an hour after the first failed start

#### Scenario: a host that takes releases without a watcher
- **WHEN** `checks.x86_64-linux.fleet-convergence-obligations` judges a host whose gate does not find the watcher, or a Mac without the watcher's job or with a file of it missing
- **THEN** the obligation names the host and what is missing

### Requirement: The watcher takes one local verdict, from root, for the id it watches

The watcher SHALL take a local confirmation or rejection only from root and only for the id it watches. The first of a confirmation, a rejection and the end of its window SHALL win, and the others SHALL be refused. A watcher armed without a rejected line, as the deployer arms it, SHALL append none.

#### Scenario: local verdicts over fixtures
- **WHEN** `checks.x86_64-linux.fleet-deploy-watch` gives a watcher armed with a rejected line a local confirmation, a local rejection followed by a confirmation, a confirmation followed by a rejection, a verdict for another id, a verdict from a user other than root, and no verdict until its window ends, on NixOS and as the darwin job
- **THEN** the confirmation ends it without returning the host; the rejection returns the host at once with one rejected line carrying its reason and the confirmation after it is refused; the rejection after a confirmation, the other id's verdict and the other user's verdict are refused and nothing is returned; the window's end returns the host with one rejected line and a late confirmation is refused; and a watcher armed without a rejected line returns the host and appends nothing

### Requirement: The health check reads the running closure, failed units, the forge, the cache and the collector

`fleet-converge-health` SHALL pass only when:
- `readlink -f /run/current-system` equals the generation comin deployed, and the newest activation line of the deploy record names it;
- no unit (NixOS) or stopped `org.nixos.*` launchd job with a non-zero last exit (darwin) is failed unless the gate recorded it, a job with that exit, at the arm, or it is a login's unit that was killed at its end (`A login or logout during a switch does not reject a release`);
- the forge and `https://cache.scientistexperience.net` each answer at least once within the settle period;
- the host's collector unit runs.

#### Scenario: the health check over fixtures
- **WHEN** `checks.x86_64-linux.fleet-converge-health` runs the health script over fixtures for a pass, a failed unit, a wrong closure and an unreachable cache, beside the rollback watcher armed as the gate arms it
- **THEN** only the first passes, confirming the watcher and appending one convergence line; each other rejects the generation, the watcher returns the host, and the record gains one rejected line naming the failure and no convergence line

#### Scenario: a failure from before the arm
- **WHEN** `checks.x86_64-linux.fleet-converge-health` runs the health script on darwin with a stopped `org.nixos.*` job that last exited 78, and the gate's record of the arm holds that job with status 78, holds it with another status, holds only another job, or is missing
- **THEN** the first passes; each other rejects the generation naming the job, and a job the record holds with its status is not named; without a record for the watcher's id every failed unit or stopped job counts, on NixOS as on darwin

### Requirement: A failed health check rolls the host back and rejects the commit

On a failed health check, `fleet-converge-health` SHALL reject the generation to the watcher (`fleet-deploy-watch --reject <id> <reason>`). The watcher, in its own unit or job, SHALL then append the rejected line naming the `deploy` commit and its `Main:` commit, once, set the system profile to the previous generation and activate it. The rejected line SHALL be posted at high priority.

#### Scenario: a failing unit after converging
- **WHEN** the on-demand VM test converges a host whose new generation contains a failing unit
- **THEN** within 120 s of activation the host runs its previous closure, the deploy record holds a rejected line naming the commit, and the gate refuses that commit afterwards

### Requirement: The health check rejects a deployment comin records as failed

`fleet-converge-health` SHALL read the status comin gives its deployment of the generation being checked (`COMIN_STATUS`), and SHALL reject that generation to the watcher, with comin's error as the reason, when the status is anything but `done`, whatever its other checks find, with one exception on NixOS. A `failed` deployment whose error is the switch's exit status 4 SHALL be judged by the other checks when the output of that switch, read from the journal of the running comin, names at least one unit other than a target that failed to start, stop or restart, and speaks of no other failure. A line that says failed or error, or begins with `warning:`, and is neither such a unit nor one of the program's lists of units SHALL count as another failure; of the `systemctl status` output after the list of failed units only the program's own texts SHALL count. A unit that failed to stop SHALL reject the release while it still runs as before the switch, and SHALL not when it has stopped or started anew since. Each other named unit that had not failed at the arm SHALL work again within 90 s after the settle: it became active after the switch began and stayed so for 15 s, or its last run started after the switch began and succeeded, or it is an active target, or the release no longer has it and it does not run. What a login or logout during the switch made fail counts as no failure (next requirement).

**Reason**: an activation can fail and still leave the new system running with no failed unit. In the runtime test of 2026-12-22, with comin v0.15.0, a release whose secrets could not be installed ended its activation with exit status 2; comin recorded the deployment as failed, no unit failed, and the health check confirmed the host as converged, so nothing rolled back and the host ran without that secret. The exception is for a unit that fails only while the switch restarts something it needs, such as the network. Status 4 alone does not show that: `switch-to-configuration` also ends with 4 after a failed reload or user activation, and 4 replaces the status 2 of a failed activation script.

#### Scenario: units failed in the switch
- **WHEN** `checks.x86_64-linux.fleet-converge-health` runs the health script for a deployment comin records as failed with status 4, whose switch named units that all work again, a unit still waiting for its restart, one that fails after every start, one that never ran, one still active from before the switch, one that did not stop, a target alone, a failed activation script, reload or user activation or an unknown warning beside a recovered unit, or no unit, and without a journal of the switch or with messages left out of it
- **THEN** only the first is confirmed and gets a convergence line; each other is rejected with its cause

#### Scenario: a unit fails in the switch and recovers on a host
- **WHEN** `vmTests.x86_64-linux.fleet-convergence` converges its target to a release in whose switch a unit fails and works at its automatic restart, and then releases a commit that leaves the system as it is
- **THEN** comin records the deployment as failed, the target keeps the release and starts from it, and both releases get a convergence line

#### Scenario: comin's record is read over fixtures
- **WHEN** `checks.x86_64-linux.fleet-converge-health` runs the health script for a generation that passes every other check while comin gives its deployment the status `failed`, another value than `done`, or none
- **THEN** the script rejects the generation naming comin's error, the watcher returns the host, and the record gains one rejected line and no convergence line

#### Scenario: a release whose secrets cannot be installed
- **WHEN** `vmTests.x86_64-linux.fleet-convergence` converges its target to a release that carries a secret encrypted to a key the target does not hold
- **THEN** the target runs its previous system within 120 s of the activation, its deploy record holds a rejected line naming the commit and no convergence line, and the gate refuses that commit afterwards

### Requirement: A login or logout during a switch does not reject a release

On NixOS, `fleet-converge-health` SHALL leave out of a switch's output the failed activation as a user who does not linger, when that user's manager was not up for the whole of that activation. It SHALL read this from the newest start or stop, before the failure, that systemd logged of the manager or of the user's runtime directory. The manager was up when that is its own start, done before the activation began. A restart of the manager is neither a login nor a logout. A stop whose end systemd has not logged yet is taken for none either, since it may be the first half of a restart. systemd logs only the end of a stop that meets the manager while it reloads, as the activation makes it do. Such a stop SHALL be taken for a logout when the manager itself said before the failure that it was ending, and the end of that stop is the next that systemd logs of it.

The check SHALL leave out only failures that a login or logout explains: the bus or the directory is not there, or the ending manager refuses a job. The activation SHALL count when it names any other failure, and when journald left messages of comin out during it. Whether a user lingers SHALL be read from logind's files. A user of whom they cannot be read SHALL count as lingering.

It SHALL leave out a failed `session-*.scope`, and a failed `user@<uid>.service` of a user who does not linger, that had been up and whose result is `timeout`: it was killed because it did not stop in time.

Every other failure SHALL count as without a login or logout: a system service, the activation as a lingering user, that of a user whose manager was up and left only later, and that of one whose manager crashed.

**Reason**: a switch acts as every user who has a runtime directory, over the bus of that user's manager. The directory is there before the manager listens at a login, and still there after it closed its bus at a logout, 10 s after the user's last session ended. The switch then ends with status 4 for a cause that no release has.

**Commentary**: the check does not wait here, since the journal holds the answer when it looks. A user's failed services in such a manager go with it. A lingering user's manager runs without a login, and services of a host run in it, so neither a login nor a logout touches it.

#### Scenario: a login or logout during the switch over fixtures
- **WHEN** `checks.x86_64-linux.fleet-converge-health` gives the health check what `switch-to-configuration` prints as a user whose manager does not listen yet, has closed its bus or has not joined it, with the jobs of a login before or in the switch or of a logout before or in it, and a session or a user manager killed at its end
- **THEN** each release is confirmed; a health check that does not read the jobs rejects it

#### Scenario: a failure beside a login or logout
- **WHEN** the same check gives the same output for a user who stays, one who logs out only afterwards, one whose manager crashed, one who lingers, also while logind does not answer, one whose manager was restarted or has not ended yet, one with a failed, missing or malformed unit or with units that depend on each other in a ring, and one during whose activation journald left messages out, and a logout beside a failed service, activation script or target or another user's failed activation; and a session that ran out of memory, a user manager that did not start and a lingering user's that was killed
- **THEN** each release is rejected with its cause

#### Scenario: a person logs in and out on a host
- **WHEN** `vmTests.x86_64-linux.fleet-convergence-logins` has a person log in just before a switch, log out in the middle of the next, log out in the middle of one to a release with a broken service, and end a session that does not stop
- **THEN** the target keeps every release but the one with the broken service, and rejects that one naming the service alone

### Requirement: A release becomes the system a host starts from only after it is confirmed

On every converging host, comin's operation for its branch SHALL be `test`. After a passing health check `fleet-converge-health` SHALL confirm the watcher and, only when that confirmation was accepted, set `/nix/var/nix/profiles/system` to the release and, on NixOS, run the release's `switch-to-configuration boot`. When that step fails it SHALL post the failure to `fleet-alerts` at high priority and SHALL roll nothing back. On nix-darwin the gate SHALL note each release when it arms the watcher. When a later run finds a noted release without a verdict and without a watcher, it SHALL have `fleet-deploy-watch --return` activate the start-up system, but not during a hold or while comin deploys, and SHALL repeat this until it succeeded.

**Reason for the return**: a restarted Mac links the start-up system as the running one but keeps the release's launchd jobs and its files under `/etc`.

**Reason**: comin's `switch` makes a release the start-up system at once, the rollback watcher is a transient unit that a restart ends, and the servers restart by themselves after a kernel panic. A release that crashed a host would therefore come back at every start with nothing to undo it. Under `test` an activation writes no boot entry and sets no profile, so a restart before the verdict starts the last confirmed system. Decided on 2026-12-23.

**Order**: confirm first, then the start-up system, then the convergence line. If the watcher's window ended first, its verdict stands and it returns the host, and a start-up system set before a refused confirmation would start a rolled-back release at the next restart. A crash between the confirmation and the start-up step starts the previous confirmed system, which is safe and only older.

**Commentary**: when the start-up step fails the release is healthy and running, so nothing rolls back; the host writes no convergence line, and the post is what reports it, since `ConvergenceBehind` reads the running system and sees a current host. After a restart before the verdict comin counts the release as deployed and does not repeat it, so the host stays behind until the next release and `ConvergenceBehind` reports it. The system profile then holds one generation per confirmed release and per push deploy, so `nixos-rebuild switch --rollback` goes back one of them. Until it is confirmed a release is kept from garbage collection by comin's root for the generation it built last and, once activated, by the running system's root.

#### Scenario: a restart between the activation and the verdict
- **WHEN** `vmTests.x86_64-linux.fleet-convergence` restarts its target after comin activated a release and before the health check gave its verdict
- **THEN** the target starts the system it ran confirmed before, comin does not deploy that release again, and the record gains no convergence line for it

#### Scenario: a Mac restarts between the activation and the verdict
- **WHEN** `darwinVmTests.aarch64-darwin.fleet-convergence` restarts its guest after comin activated a release that adds a launchd job, before the verdict
- **THEN** the guest starts from the system before, and once the gate has run neither the job nor its file is there

#### Scenario: a confirmation refused after the window ended
- **WHEN** the same test, or `checks.x86_64-linux.fleet-converge-health` over fixtures, lets the watcher's window end before the health check tries to confirm
- **THEN** the confirmation is refused, `/nix/var/nix/profiles/system` and the boot entry are unchanged, the watcher returns the host, and no convergence line is appended

#### Scenario: the start-up step fails after an accepted confirmation
- **WHEN** `checks.x86_64-linux.fleet-converge-health` runs the health script with a passing check, an accepted confirmation and a start-up step that fails
- **THEN** one high-priority post names the host and the failure, no convergence line is appended, and the host keeps running the release

#### Scenario: the ordinary rollback after two convergences
- **WHEN** the VM test converges its target to one release and then to another, and runs `nixos-rebuild switch --rollback` on the target
- **THEN** after each convergence `/nix/var/nix/profiles/system` resolves to the converged closure, and after the rollback the target runs the first release's closure

#### Scenario: comin's operation is not test
- **WHEN** the obligations check judges a NixOS fixture host whose comin branch operation is `switch`
- **THEN** it yields exactly one problem naming the host

### Requirement: A release that leaves the system as it is gets a convergence line

When no generation is pending, `fleet-converge-gate` SHALL append, once, a convergence line with `"activated": false` for the release of comin's newest built generation, exactly when all of the following hold under the deploy record's lock, held from the first read to the write: comin built that generation, and its system is the one of comin's last deployment; that deployment has ended, as done or as failed, comin has no generation to deploy and deploys nothing, and of the record's converged and rejected lines for the deployment the newest is its convergence line; no verdict but a confirmation is on disk for a deployment recorded as failed, so that a failed deployment that nobody judged is taken as its last line says; the host runs that system and starts from it; no hold is active, and no rollback watcher and no activation runs; the record holds no convergence line for the release and no rejected line for its `Main:` commit; that commit descends from or equals the host's newest attributed commit; the host holds the machine key it names, or else it waits for that key as for a release that is pending; and the host is not observe-only. The rules that keep an activation away from a person at a laptop or from nixbot's builds SHALL NOT delay the line, and nothing SHALL be activated, confirmed or set to start. The running and the start-up system SHALL be read last, after the hold, the watcher and the activation and directly before the write: read first, they could be the ones from before an activation that then ended unseen.

**Reason**: comin does not submit a generation whose system equals its last deployment. Without a line for the release nothing would show that the host has it.

When only the running or the start-up system differs, because a push deploy or a rollback moved the host since, the gate SHALL log once per release that comin does not deploy it. `ConvergenceBehind` SHALL fire for a host that runs another system than its target release's, also when comin deployed that release's system before.

#### Scenario: a release after which the host stays as it is
- **WHEN** `checks.x86_64-linux.fleet-converge-gate` runs three passes over a fixture whose comin deployed one release and built the next one to the same system, and the VM test `fleet-convergence` releases a commit of main that leaves the target's system as it is
- **THEN** one convergence line names the release and carries `"activated": false`, and no activation line is appended

#### Scenario: a condition does not hold
- **WHEN** the same check runs the pass under an active hold, beside a watcher, beside an activation, with a rejected line for the release, with the last deployment rejected or not ended, with a build that failed or gave another system, with another running or start-up system, without the machine key, and with a newer attributed commit
- **THEN** no convergence line is appended, and for each of these a gate that leaves the condition out is rejected

#### Scenario: a push deploy moved the host since
- **WHEN** the same check runs two passes for each of two releases on a host that runs another system, and `vmTests.x86_64-linux.alert-rule-sql` runs `ConvergenceBehind` over a host that converged to one release, was moved by a push deploy whose hold is released, and whose target release has the first release's system
- **THEN** the log names each release once, no line is appended, and the alert fires for the host

### Requirement: The gate's timer run finishes an interrupted confirmation

At each timer run `fleet-converge-gate` SHALL finish an interrupted confirmation, only while no convergence line names the release. While an accepted verdict for the release is on disk and the host runs it, it SHALL repeat the start-up step and write the convergence line. After a restart it SHALL write that line when the running system, the start-up system and comin's last deployment, recorded as done, all name the release and no rejected line does. Otherwise it SHALL write nothing. The running and the start-up system SHALL be read last, after the hold, the watcher and the activation, and the running system again after the start-up step, directly before the line is written.

**Reason**: a host that stops between the start-up step and the convergence line runs a confirmed release that is its start-up system, with no line to say so, and nothing would report it, since `ConvergenceBehind` reads the running system. The start-up step and the line are safe to repeat.

**Built**: in the commit `feat(fleet-convergence): start only from a release that was confirmed`; task 5.12.

#### Scenario: the host stopped the hook after the start-up step
- **WHEN** `checks.x86_64-linux.fleet-converge-gate` runs the timer's pass over a fixture with an accepted verdict for the release on disk, the running system the release, and no convergence line
- **THEN** the start-up step runs again and one convergence line for the release is appended; a second pass appends nothing

#### Scenario: the host restarted after the start-up step
- **WHEN** the same check runs the pass over a fixture with no verdict on disk, whose running system, system profile and comin's last deployment, recorded as done, name the release, and whose record holds no convergence or rejected line for it
- **THEN** one convergence line for the release is appended

#### Scenario: the host restarted inside the start-up step
- **WHEN** the same check runs the pass over a fixture whose system profile names the release while the running system is the one before it
- **THEN** nothing is appended, and neither is anything for a release whose comin deployment is recorded as failed or which has a rejected line

### Requirement: The gate's timer run acts under the record's lock and only on a quiet host

A timer run of `fleet-converge-gate` that finishes an interrupted confirmation SHALL hold the deploy record's lock from its first read to its last write, and SHALL do nothing while a hold is active, a watcher runs or comin is deploying. Its start-up step SHALL be told to stop after 120 s and killed 60 s later, after which the run SHALL free the lock without appending. A writer that waits for the lock SHALL say once that it waits.

**Reason**: without the lock and these three conditions a timer run could act on a reading that a deploy had since overtaken, and set the start-up system back. A model of the design found that order.

**Built**: in the same commit; task 5.12. The step was measured at 1.0 s on cinnabar, 1.7 s on magnetite and 3.6 to 4.1 s on pyrite on their last deploys before 2026-12-23.

#### Scenario: a deploy overtakes the timer run
- **WHEN** `checks.x86_64-linux.fleet-converge-gate` runs the timer's pass while a hold is active, while a watcher runs, and while comin reports a deployment in progress, each over a fixture that would otherwise be finished
- **THEN** each pass runs no start-up step and appends nothing; a mutant that reads the record and then acts without the lock fails the case in which a hold is appended between its read and its write

#### Scenario: a start-up step that does not end
- **WHEN** the same check runs the pass with a start-up step that outlasts the fixture's bound, and `checks.x86_64-linux.deploy-record-order` appends a line while another process holds the lock
- **THEN** the step and its children are stopped, the lock is free and nothing was appended; the waiting writer says once on stderr that it waits, and appends when the lock is free

### Requirement: The gate ends a watcher left by a failed acceptance

When the gate armed a watcher for a release and comin's acceptance then failed, a later run of `fleet-converge-gate` SHALL end that watcher, under the deploy record's lock, once comin is not deploying, shows that release neither as its next nor as its last deployment, and the host still runs the system it ran when the watcher was armed. Until then the watcher SHALL stay. The gate SHALL end no watcher but the one it armed.

**Reason**: an acceptance whose answer was lost still activates under the watcher, so it must stay while that can happen. Left for good, it would wait out its activation wait, and every deploy and release with it.

#### Scenario: comin never took the release
- **WHEN** `checks.x86_64-linux.fleet-converge-gate` runs a pass over a fixture in which the gate's own watcher runs for a release whose acceptance failed, with comin idle and showing another deployment, and again with comin deploying, with comin showing that release as its next deployment, and with the running system changed since the arming
- **THEN** the first pass ends the watcher and logs it, and the other three leave it running; a watcher the gate did not arm is left in every case

### Requirement: An observe-only host takes no release and raises no ConvergenceBehind

On a host in `flake.lib.fleetConvergence.observeOnly`, `fleet-converge-gate` SHALL accept nothing. `ConvergenceBehind` SHALL NOT fire for it.

#### Scenario: an observing host behind main
- **WHEN** the `convergenceRule` case of `vmTests.x86_64-linux.devloop-ingest` runs `ConvergenceBehind`, rendered with an enrolled observe-only fixture host whose system is a `main` build 60 h old
- **THEN** the rule answers no row for that host

### Requirement: Outcomes are posted to the topic the operator follows

The watcher SHALL post each rejected line once to `fleet-alerts` after the return has ended: at high priority when the host is back on its previous system, and at urgent priority, naming what the host runs, when it is not. One fleet-alert rule SHALL post daily, at low priority, the converging hosts held or waiting, from `devloop.deploy_record`, and nothing for an empty list. The gate SHALL post a refusal lasting over an hour once per generation, from host state a reboot keeps. It SHALL post a refusal with `other-files` once per generation at the first judgment, at high priority, with the release's and its `Main:` commit's ids, whatever else refuses it. It SHALL post no refusal on an observe-only host, nor one for `laptop-active` or `laptop-battery` alone. Every post SHALL use the alerter token.

#### Scenario: a rejection is posted
- **WHEN** a converging host appends a rejected line in `vmTests.x86_64-linux.fleet-convergence`, with the recording `ntfy-send` on the target node
- **THEN** one high-priority post naming the host and the commit reaches `fleet-alerts`

#### Scenario: the daily list is posted
- **WHEN** the daily list rule runs over deploy record rows with one host held, one host waiting for a push deploy and one host waiting for its machine key, in `vmTests.x86_64-linux.alert-rule-sql` for its answer and in `checks.x86_64-linux.fleet-alert` for its post
- **THEN** one post to `fleet-alerts` lists the three hosts, the held one with its requester, commit and expiry, and each waiting one with what it waits for

#### Scenario: a lasting refusal is posted once
- **WHEN** `checks.x86_64-linux.fleet-converge-gate` runs the gate over one generation refused for over an hour across a restart that empties `/run`, runs it again, then accepts the generation, and runs the same refusal on an observe-only host
- **THEN** the first run after the hour posts once, naming the host and the generation, the second posts nothing, the acceptance clears the refusal state, and the observe-only host posts nothing

### Requirement: The daily list says what each waiting host waits for

The daily list rule, `ConvergenceHeldOrWaiting`, SHALL list each waiting host with what it waits for, read from the `waiting` value of its newest waiting line: a push deploy for `needs-push`, its machine key for `machine-key`. A wait SHALL end at a later convergence line. A wait for a push deploy SHALL also end at a later hold line followed by an activation line naming that hold's closure; a wait for a machine key SHALL NOT.

#### Scenario: a push deploy ends only the wait for one
- **WHEN** `vmTests.x86_64-linux.alert-rule-sql` runs the rule over rows for one host waiting for a push deploy and one waiting for its machine key, each followed by a hold line and an activation line naming that hold's closure
- **THEN** it lists only the second host, as waiting for its machine key

### Requirement: A host waiting for its machine key raises a warning

The fleet-alert rule `ConvergenceWaitingForKey`, at warning, SHALL answer a row labelled `host_name` for each converging host whose newest waiting line in `devloop.deploy_record` has `waiting` equal to `machine-key` and is followed by no convergence line. A hold, an activation or a push deploy SHALL NOT end it.

**Reason**: only the operator's key act ends that wait, and it means that a released commit names a key a host lacks. Until 2026-12-23 the wait was reported in the daily low-priority list alone; the warning was decided on that day as a default the operator can overrule. The daily list still names the host. The rule's name is provisional.

#### Scenario: only the machine-key wait warns
- **WHEN** `vmTests.x86_64-linux.alert-rule-sql` runs the rule over rows for a host waiting for its machine key whose waiting line is followed by a hold and an activation of that hold's closure, a host waiting for a push deploy, and a host whose machine-key waiting line is followed by a convergence line
- **THEN** it answers one row, for the first host, and `checks.x86_64-linux.fleet-alert` renders the rule at warning

### Requirement: Built merges that await a release are reported once a day

One fleet-alert rule, `ReleaseAwaited`, SHALL post to `fleet-alerts` once a day, at low priority, one line giving the number of commits on `main`'s first-parent line that no release contains and the commit time of the oldest of them, read from the newest row of `devloop.deploy_head` of the last day. It SHALL post nothing when there is none, and nothing before the first release.

**Counted in git**: the collection computes `unreleased` and `unreleased_since` at each reading of `deploy`. Until 2026-12-23 this requirement counted builds on `branch = 'main'`, which does not find `main`'s commits (`A build of main is a succeeded build of main or of a merge-queue batch`).

**Reason**: `ConvergenceBehind` takes a release as its target, so merges that await one raise nothing. The post goes to `fleet-alerts`, because only the operator's release ends the wait and his phone follows that topic. Decided on 2026-12-23 as a default the operator can overrule. The rule's name is provisional.

#### Scenario: three builds since the newest release
- **WHEN** `vmTests.x86_64-linux.alert-rule-sql` runs the rule over `deploy_head` rows whose newest gives three unreleased commits and the oldest one's commit time, again over rows whose newest gives none, and again over rows from before any release
- **THEN** the first answers one row giving three and that time, the other two answer no row, and `checks.x86_64-linux.fleet-alert` posts the first once in its daily window at low priority to `fleet-alerts`

### Requirement: A build of main is a succeeded build of main or of a merge-queue batch

Wherever a rule or a panel of this capability reads the builds of `main`, a build of `main` SHALL be a succeeded row of `devloop.ci_build` whose branch is `main` or a merge-queue batch's and which carries no pull-request number, and an attribute's row SHALL be joined to it on `build_id`.

**Reason**: a merge that lands in a batch shares the batch's build, whose branch stays `gitea-mq/batch/<n>`; the commits inside a batch have a cancelled build or none; and `branch = 'main'` also holds every pull request's build. Of `main`'s newest 13 first-parent commits on 2026-12-23, 11 stood under a batch branch, five of them cancelled. The push clears the pull-request number in `ci_build` only, hence the join.

#### Scenario: what counts as a build of main
- **WHEN** the `convergenceRule` case of `vmTests.x86_64-linux.devloop-ingest` runs `ConvergenceBehind` over fixture builds of `main`, of a merge-queue batch, of a pull request, of another branch, of another project, and a cancelled one
- **THEN** the rule counts the first two as builds of `main` and none of the others

### Requirement: The commit a host runs is read from its deploy record and nixbot's build outputs

A host's running `main` commit SHALL be the earliest build of `main` whose `devloop.ci_attribute` row for the host's machine check (`checks.x86_64-linux.nixos-<host>` or `checks.aarch64-darwin.darwin-<host>`) has `outputs_out` equal to the host's newest activation or convergence `closure` in `devloop.deploy_record`. No effect SHALL write the `deploy` head to the telemetry store.

#### Scenario: the per-host table over fixtures
- **WHEN** `vmTests.x86_64-linux.perses-greptimedb` queries the per-host table of `fleet-convergence` over fixture rows for a host at the tip and a host whose closure no `main` build made
- **THEN** it answers the tip commit for the first and no matching commit for the second

### Requirement: A host's main pushes behind are counted from nixbot's build outputs

A host SHALL be current when its newest closure equals the `outputs_out` of the newest build of `main` for its machine check, and its `main` pushes behind SHALL be the distinct `main` commits built after the newest such build matching its closure.

#### Scenario: two pushes behind
- **WHEN** `vmTests.x86_64-linux.perses-greptimedb` queries the per-host table of `fleet-convergence` over fixture rows for a host whose closure two later `main` builds changed
- **THEN** it answers two behind

### Requirement: ConvergenceBehind fires for a reporting, unheld host whose system is behind its target

The fleet-alert rule `ConvergenceBehind` SHALL be SQL over `devloop.deploy_record`, `devloop.ci_build` and `devloop.ci_attribute`, answering a row labelled `host_name` for a converging host with no active hold and no waiting line for a commit at or after its target, whose newest closure equals no machine-check output of a build of `main` at or after its target. The query SHALL NOT read reporting: fleet-alert holds a non-reporting host's instance.

#### Scenario: the rule runs on the store
- **WHEN** the `convergenceRule` case of `vmTests.x86_64-linux.devloop-ingest` runs `ConvergenceBehind`, rendered over fixture hosts, on GreptimeDB against fixture rows for cinnabar 5 h behind, a held server, a laptop 3 h behind after 26 h of reporting, and a server with a waiting line
- **THEN** of these exactly cinnabar fires, and the same rule rendered with nothing enrolled returns no row

### Requirement: ConvergenceBehind's target is the newest release older than the host's holding time

A host's target in `ConvergenceBehind` SHALL be the `Main:` commit of the newest release, by its `position`, older than its holding time: 4 h for a host not tagged `laptop`, and 24 h of reporting for a laptop. The rule SHALL read the releases and the host's own newest line, and no branch, so a host whose comin follows a branch nobody moves is behind like any other. A `main` build that no release contains SHALL be no host's target. When the store holds no build of the target, the rule SHALL keep that target and say that its build is unknown, never judging by an older release.

#### Scenario: the target's build is not stored
- **WHEN** `vmTests.x86_64-linux.alert-rule-sql` runs the rule over rows in which the newest release a host should have has no stored build
- **THEN** the rule answers a row for that host whose value says the build is unknown and the host may run the release already, and does not take the release before it as the target

#### Scenario: a host follows a branch nobody moves
- **WHEN** `vmTests.x86_64-linux.alert-rule-sql` runs the rule over a host whose newest convergence line is for the older release, while a newer one with a build for that host was released 48 h ago, with no hold and no wait
- **THEN** the rule answers a row for that host

#### Scenario: the holding times are rendered
- **WHEN** the `convergenceRenderClause` of `checks.x86_64-linux.fleet-alert` renders the rule for `flake.lib.fleetConvergence.hosts`
- **THEN** the rule's holding times are 4 h for cinnabar and magnetite, and 24 h of reporting for pyrite, argentum and rosegold, which are tagged `laptop`

#### Scenario: built merges await a release
- **WHEN** the `convergenceRule` case of `vmTests.x86_64-linux.devloop-ingest` runs the rule over fixture rows in which every host runs the newest release and two later `main` builds are 30 h old and in no release
- **THEN** the rule returns no row

### Requirement: The telemetry store records each release

The dev-loop collection on magnetite SHALL copy into `devloop.release` one row per commit of `deploy`, `main`'s own left out, that verifies against `flake.lib.fleetConvergence.signers`, holding the release commit, its `Main:` commit, its commit time and its `position`, the number of `deploy`'s own commits it holds along every parent, by which releases SHALL be ordered. It SHALL write no row for a commit that does not verify.

**Reason**: until the decision of 2026-12-17 a host's target was a `main` build, which the store already held. A release is made outside the build service, so the store needs its own record of it. Decided at the review of this revision on 2026-12-21.

#### Scenario: releases and an unsigned head
- **WHEN** `vmTests.x86_64-linux.devloop-ingest` runs the collection against a fixture repository whose `deploy` holds two release commits and, above them, an unsigned head
- **THEN** `devloop.release` holds two rows, each with its release commit, `Main:` commit and time, and none for the head

### Requirement: A head on deploy that is no release raises a warning

The dev-loop collection on magnetite SHALL record the head of `deploy` in `devloop.deploy_head` at each run. The fleet-alert rule `DeployHeadUnverified`, at warning, SHALL answer a row naming that head while the newest recorded head has no row in `devloop.release`.

**Reason**: the release command pushes only what it signed, so a head that is no release means that something else used the operator's forge credential or the App's key, or that the forge misbehaved. comin refuses such a head at fetch and no gate runs, so no host reports it. It ends with the next release, which goes on top of the commit. Decided at the review of this revision on 2026-12-21; it restores what the operator's approval of 2026-12-04 rested on, that an unsigned head on `deploy` is surfaced.

#### Scenario: an unsigned head above two releases
- **WHEN** `vmTests.x86_64-linux.devloop-ingest` runs the collection and then the rule against a fixture repository whose `deploy` holds two release commits and, above them, an unsigned head
- **THEN** the rule returns one row naming that head

#### Scenario: the head is a release
- **WHEN** the same test runs them against a fixture repository whose `deploy` head is the newer of two release commits
- **THEN** the rule returns no row

### Requirement: The fleet collector scrapes comin on loopback

On every converging host, the fleet collector SHALL scrape job `comin` at `127.0.0.1:4243`, keeping only series named `comin_*`, and on no other host.

#### Scenario: the scrape is rendered
- **WHEN** `checks.x86_64-linux.otel-collector-config` renders the collector of a converging NixOS host, a converging darwin host and a host without comin
- **THEN** the first two have the `comin` job at `127.0.0.1:4243` with that keep rule, and the third has none

### Requirement: The fleet-convergence dashboard shows each host's convergence

A Perses dashboard `fleet-convergence` SHALL be provisioned from `modules/nixos/perses/resources/` with one row per server: the release it runs, the release it should run and why they differ, the first `main` commit built to its system, builds behind, running since and generation. It SHALL also show the newest release with the merges it lacks, comin's last steps, and rejected releases. The change-flow view's deploys panel SHALL link to it.

**Built**: task 6.5, in the commit `feat(perses): show which release each server runs and why`. "Why" is a hold, a wait and what the server waits for, a rejection, or a turn that has not come. A Mac has a row once it is enrolled. It has not yet been seen in a browser.

**Left out on purpose**: hosts behind over time, which this requirement named until 2026-12-23; `ConvergenceBehind` posts a late server.

#### Scenario: the dashboard is served
- **WHEN** `vmTests.x86_64-linux.perses-greptimedb` provisions the resources and queries the servers table of `fleet-convergence` against fixture rows for fourteen servers, one per case
- **THEN** each server's row reads as expected, each of thirteen mutants of the query changes a row, and the deploys panel of the change-flow view carries the link

#### Scenario: the plan changes without the view
- **WHEN** `checks.x86_64-linux.perses-config` judges the view's list of servers against a plan with another enrolled host, another observe-only host or a dropped host
- **THEN** each is refused, and the check prints the text to put in the view

### Requirement: The darwin collector records memory pressure, swap-outs, compressed memory and swap used

On every nix-darwin converging host, the host probe SHALL write `vanixiets_memory_pressure_level`, `vanixiets_swapouts_total`, `vanixiets_compressor_bytes` and `vanixiets_swap_used_bytes` every 60 s, and `schema.darwinNodeExporterKeep` SHALL keep them.

#### Scenario: the probe's output is judged
- **WHEN** `checks.x86_64-linux.otel-collector-darwin` runs the probe's formatting over recorded `sysctl` and `vm_stat` output for a normal and a critical pressure level
- **THEN** the four series carry the recorded values, the level reads 1 and 4, and the keep-list holds all four names

### Requirement: The fleet-convergence dashboard shows the nix-darwin hosts' memory and disk

For each nix-darwin converging host, the `fleet-convergence` dashboard SHALL show its memory pressure level, swap-out rate, compressed memory, swap used and free space on `/System/Volumes/Data`.

**Not built** (task 6.5's open step, with task 9.1): the view has no such panels, and the scenario below has not run.

#### Scenario: argentum's panels are served
- **WHEN** `vmTests.x86_64-linux.perses-greptimedb` queries those panels against fixture series for argentum
- **THEN** each panel answers with argentum's values

### Requirement: Every deploy target keeps the operator's current login key

The `loginKeyFloor` obligation SHALL fail the machine check of a deploy target unless the account that reaches root there accepts the operator's current login key, `flake.users.crs58.meta.loginKeys.current`, as a line without options. That account is root on NixOS, where sshd SHALL be enabled and admit root's key logins, and on a Mac the primary user, who SHALL have a passwordless sudo rule.

**Reason**: a release reaches a host that nobody can log in to, so a merged change that withdrew the operator's login from a deploy target could be repaired only by a further release. The check that holds each host's authorized keys equal to the registries does not catch it, since such a change moves both sides together. The obligation landed before this requirement was written.

**Commentary**: the obligation judges declared configuration: not whether the operator holds the key declared as current, and no sshd rule beside the ones named here.

#### Scenario: the judge over fixture targets
- **WHEN** `checks.x86_64-linux.login-envelope` runs the obligation's judge over a fixture target whose root accepts the current key, and over targets where that key is removed from root, where root accepts only an earlier key, where the only matching line carries a forced command, where no current key is declared, and where sshd is disabled
- **THEN** the first yields no problem and each other exactly one, naming the host

#### Scenario: a pull request withdraws the key from a target
- **WHEN** a commit removes the operator's current login key from root's authorized keys on one NixOS deploy target, and changes nothing else
- **THEN** that host's machine check fails at that commit with a `loginKeyFloor` message naming the host
