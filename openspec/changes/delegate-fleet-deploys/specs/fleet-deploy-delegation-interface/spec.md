## ADDED Requirements

### Requirement: This capability states its own trust boundary

The properties in this capability SHALL be read as guarantees only about what the repository declares, what evaluation of the flake and these checks accept, and what `fleet-deploy-request` does when run on cinnabar as `fleet-deployer`. The checks are the machine checks, `checks.x86_64-linux.fleet-deployer-obligations`, `checks.x86_64-linux.fleet-deploy-request`, `checks.x86_64-linux.sops-correspondence` and the on-demand `vmTests.x86_64-linux.fleet-deployer`. None of these properties is an end-to-end guarantee.

**Outside the boundary**:
- root on cinnabar, which can read the deployer's keys;
- a merge gate that admits a harmful commit, which the deployer then deploys;
- what a target does after activation, beyond the deploy record, the unit or launchd state and the SSH answer the health check reads;
- whether the session id a request names is true;
- the forge, the binary cache, clan and ntfy, which the VM test replaces with local stand-ins.

#### Scenario: a harmful commit is merged
- **WHEN** a commit that breaks a host lands on `main` through the merge queue and is deployed on request
- **THEN** this capability is not violated, because the merge gate is outside its boundary; the deploy is recorded and announced, and the host rolls back only if it stops answering

### Requirement: Deploy targets are derived from the enabled machines

`flake.lib.fleetDeployer.targets` SHALL be the sorted names of every `clan.inventory.machines` entry whose `machineClass` is `nixos` or `darwin`, that is enabled, and that is not `stibnite` or `blackphos`. A machine is enabled when its entry in `flake.lib.cloudMachines.hetzner` or `flake.lib.cloudMachines.gcp` has `enabled = true`, or when it has no such entry. `flake.lib.fleetDeployer.problems`, asserted by `modules/checks/machines.nix`, SHALL be empty, and SHALL be non-empty for any target that is disabled, excluded or of another class.

#### Scenario: the targets are evaluated
- **WHEN** `nix eval .#lib.fleetDeployer.targets` is run while electrum, galena and scheelite are disabled
- **THEN** it prints `argentum`, `cinnabar`, `magnetite`, `pyrite`, `rosegold`

#### Scenario: a disabled machine is put in reach
- **WHEN** `checks.x86_64-linux.fleet-deployer-obligations` judges a target list containing a disabled machine, an excluded machine or a phone
- **THEN** each mutant yields exactly one problem naming that machine

### Requirement: Reach is the role policy over each machine's primary user

`flake.lib.hosts.<name>.primaryUser` SHALL be null or a name in `flake.users`. A requester SHALL reach a target exactly when the target's primary user is null and the requester is in `flake.lib.fleetDeployer.operators` (`cameron`, `janettesmith`), or when the requester is the target's primary user or `flake.lib.fleetDeployer.admin` (`cameron`). `fleet-deploy-request <requester>` SHALL refuse with status 3 any machine outside that requester's reach.

#### Scenario: the reach is evaluated
- **WHEN** `nix eval .#lib.fleetDeployer.requesters` is run
- **THEN** cameron's machines are `argentum`, `cinnabar`, `magnetite`, `pyrite`, `rosegold` and janettesmith's are `cinnabar`, `magnetite`, `rosegold`

#### Scenario: reach outside the policy
- **WHEN** the policy judge is given janettesmith reaching pyrite, or an operator who is not the admin reaching a personal machine
- **THEN** it yields exactly one problem naming the requester and the machine

### Requirement: The deployer answers only its forced command

Every key in `fleet-deployer`'s `authorized_keys` on cinnabar SHALL equal `flake.lib.fleetDeployer.requestKeyLine <requester> <key>`, which is `restrict,from="<tincr /64>,<ZeroTier /64>,<ZeroTier IPv4 /24>",command="/run/current-system/sw/bin/fleet-deploy-request <requester>" <key>`. `fleet-deploy-request` SHALL accept only `deploy <machine> [<commit>] [--session <id>]`, at most 200 printable ASCII characters separated by single spaces, where:
- `<machine>` is a target;
- `<commit>` is 7-40 lowercase hexadecimal digits;
- `<id>` is 1-64 characters from `[A-Za-z0-9._-]`.

Anything else SHALL be refused with exit status 3.

#### Scenario: the parser is run over fixtures
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` is built
- **THEN** the four accepted forms exit 0. Each mutant exits 3: an empty or bare command, a shell metacharacter, a substitution, a flake reference, a ref name, an extra argument, a double space, an unknown machine, `stibnite`, a machine outside the requester's reach, an unknown requester, an uppercase commit, an over-long or missing session id, and `shell`.

#### Scenario: a key without the forced command is declared
- **WHEN** cinnabar's configuration declares a `fleet-deployer` authorized key other than the requesters' lines
- **THEN** the `nixos-cinnabar` check fails with a fleet-obligation message naming cinnabar

### Requirement: Only merged commits are deployed, and a NixOS host only from a built closure

Before contacting a target, `fleet-deploy-request` SHALL:
- fetch `refs/heads/main` from the configured forge into the deployer's bare mirror;
- refuse with status 3 a commit that does not resolve there, or for which `git merge-base --is-ancestor <commit> <main>` fails;
- deploy from a detached worktree of that commit only.

For a target of class `nixos`, it SHALL refuse with status 3 when `nix path-info --store <cacheStore>` fails for the evaluated toplevel.

#### Scenario: an unmerged commit is requested in the VM test
- **WHEN** `vmTests.x86_64-linux.fleet-deployer` requests a commit on a branch other than `main`
- **THEN** the request exits 3 and the target's sshd journal shows no new accepted connection

#### Scenario: an uncached closure in the VM test
- **WHEN** the VM test requests a merged commit whose closure is absent from the test cache
- **THEN** the request exits 3 and its record's reason names the cache

### Requirement: The deployer checks every machine's secrets before it deploys

`fleet-deploy-request` SHALL run `clan vars check` for every inventory machine in the deploy worktree, and SHALL refuse with status 3, before contacting the target, when any check fails, so no var is generated or re-encrypted on cinnabar. The check reads each secret's recipients from its cleartext sops metadata and SHALL run with no age identity in its environment.

#### Scenario: a vars check fails in the VM test
- **WHEN** the VM test requests a merged commit for which the stand-in vars check fails
- **THEN** the request exits 3 and its record's reason names the vars check

### Requirement: The deployer takes its target from the deployed commit

`fleet-deploy-request` SHALL take the target's address from the deployed commit: `clan.inventory.machines.<m>.deploy.targetHost` for a NixOS machine, `darwinConfigurations.<m>.config.clan.core.networking.targetHost` for a darwin machine. It SHALL NOT consult clan's network selection.

#### Scenario: a darwin target is deployed
- **WHEN** rosegold is deployed through the deployer with `deploysDarwin` true
- **THEN** the command's target is the commit's declared `cameron@…`, never `root@`, and clan's network selection is not consulted

### Requirement: A Mac is refused while the deployer does not deploy Macs

While `flake.lib.fleetDeployer.requestConfig.deploysDarwin` is false, `fleet-deploy-request` SHALL end a deploy request for a darwin target with status 3 and the reason `<host> is a Mac; the fleet deployer does not deploy Macs yet. Deploy it by hand: just host update-ask <host>`, before it fetches the commit, writes a hold or runs any command on the target.

#### Scenario: a darwin target is refused while Macs are not deployed
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` requests a deploy of its darwin fixture target with `deploysDarwin` false
- **THEN** the request exits 3 with that reason, no hold line is appended to the target's deploy record, and no command runs on the target

### Requirement: The deployer refuses a target that does not hold the commit's machine key

Before it arms the rollback watcher, `fleet-deploy-request` SHALL compare the public halves of the identities in the target's `/var/lib/sops-nix/key.txt`, read as root on the target, with the keys `sops/machines/<m>/key.json` names at the commit, and SHALL end the request with status 3, without activating, when none matches.

#### Scenario: a target without the commit's machine key in the VM test
- **WHEN** the VM test requests a commit whose `sops/machines/target/key.json` names a key the target's key file does not hold
- **THEN** the request exits 3 naming `key.json`, the target's running system and deploy record gain no activation, and no rollback watcher is armed

### Requirement: The deployer activates the commit's system on the commit's own target without uploading a secret

`fleet-deploy-request` SHALL activate the commit's system without `clan machines update` and without sending the target any file of the repository's secrets. On a NixOS target it SHALL, as root, run `nix-store --realise <toplevel>` and then `<toplevel>/bin/switch-to-configuration test` in a transient systemd unit. On a darwin target it SHALL `nix copy` the commit's source to the target and run `sudo /run/current-system/sw/bin/darwin-rebuild switch --flake <source>#<m>` there.

**Not built**: the NixOS step. As built on 2026-12-23 it sets the system profile and runs `switch-to-configuration boot` before `switch`, which makes the deployed system the start-up system before the target is confirmed. Task 8.5 replaces that with the step above and the requirement that follows. The darwin step sets the start-up profile too; Macs are not deployed, and its order is settled before `deploysDarwin` is turned on.

#### Scenario: a deployer with no age identity deploys in the VM test
- **WHEN** the VM test moves every age identity out of `/var/lib/fleet-deployer/keys` and requests a deploy of a configuration with a unit that reads a sops secret
- **THEN** the request exits 0, the target's `/var/lib/sops-nix/key.txt` has the digest, modification time, inode and mode it had before, and the unit is active

#### Scenario: the activation makes nothing the start-up system
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` deploys to its NixOS fixture target
- **THEN** the commands run before the settle period are the realise and `switch-to-configuration test`, and neither `nix-env --set` nor `switch-to-configuration boot` is among them

### Requirement: A deployed system becomes the start-up system only after the target is confirmed

On a NixOS target `fleet-deploy-request` SHALL make the deployed system the target's start-up system only after `fleet-deploy-watch --confirm <id>` on the target accepted its confirmation and the health check passed: it then runs `nix-env -p /nix/var/nix/profiles/system --set <toplevel>` and `<toplevel>/bin/switch-to-configuration boot`. After a refused confirmation or an unhealthy result it SHALL run neither. When either fails, the request SHALL NOT end deployed, and its reason names the step.

**Built**: on 2026-12-23, in the commit `feat(fleet-deployer): start only from a deploy that proved healthy`, with the same rule for a release a host takes by itself (`converge-fleet-to-main-by-pull`, `A release becomes the system a host starts from only after it is confirmed`). Task 8.5; not yet deployed to cinnabar.

**Bounds**: the start-up step has the bound and the grace of the convergence health check's, from one setting: told to stop after 120 s, killed 60 s later. The deployer's ssh gives up on a target that stays silent after about 70 s.

**Default**: the start-up step follows the health check, so an unhealthy system keeps running, is not the start-up system, and a restart returns the target to the system it ran before; the outcome message says so. The operator can overrule this order.

**Reason**: the rollback watcher is a transient unit, which a restart ends. A deployed system that is already the start-up system when it crashes the target comes back at every start, with nothing left to undo it.

#### Scenario: a target restarts before it is confirmed
- **WHEN** the VM test deploys a system and restarts the target before the settle period ends
- **THEN** the target starts the system it ran before the deploy, and the request does not end deployed

#### Scenario: a failed confirmation leaves the start-up system alone
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` deploys to a fixture target whose confirmation fails
- **THEN** neither `nix-env --set` nor `switch-to-configuration boot` runs on the target

#### Scenario: the watcher's window ended first
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` deploys to a fixture target whose watcher has already claimed its own verdict when the confirmation arrives
- **THEN** `--confirm` is refused, neither `nix-env --set` nor `switch-to-configuration boot` runs, and the request ends rolled back or unconfirmed; a mutant that confirms by creating the file runs both and fails the case

#### Scenario: an unhealthy deploy is not the start-up system
- **WHEN** the same check deploys a system whose health check finds a failed unit
- **THEN** the request exits 7, the system keeps running, neither command runs, and the outcome says that a restart returns the target to its previous system

#### Scenario: the start-up step fails
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` deploys to a fixture target on which `switch-to-configuration boot` fails after the confirmation and a healthy result
- **THEN** the request ends with a status other than 0 whose reason names that step, and no rollback is started

### Requirement: The start-up step gives way to a later deploy

`fleet-deploy-request` SHALL make its system the start-up system with one command on the target, under the deploy record's lock, that sets the profile and the boot entry only if the host still runs the request's closure and no hold line follows the request's own in the record, released ones included. When that command sets nothing, the outcome SHALL say that the system runs and is healthy, and is not the start-up system because a later deploy took over.

**Reason**: a hold counts as finished once its closure is activated, but the deployer still confirms, reads health and sets the start-up system after that. A hand deploy may run and finish in between, and may already have released its hold, so looking for an active hold is not enough; the deployer would set the start-up system back to its own, older one.

**Kept strict on purpose**: a later hold line, released or not, costs an older deploy its start-up step even when the later deploy looks finished.

**Built**: in the same commit; task 8.5.

#### Scenario: a hand deploy finished in between
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` reaches its start-up step on a fixture target whose record holds, after the request's hold, a later hold and its release, and which runs the later deploy's closure
- **THEN** neither the profile nor the boot entry is set, and the outcome says that a later deploy took over; a mutant that looks only for active holds sets both and fails the case

#### Scenario: the host no longer runs the request's closure
- **WHEN** the same check reaches its start-up step on a fixture target that runs another closure, with no later hold line
- **THEN** neither is set; a mutant that does not read the running system sets both and fails the case

### Requirement: No command the deployer starts holds an age identity or an agent

Every command `fleet-deploy-request` starts SHALL have no age identity, by `SOPS_AGE_KEY_FILE` or otherwise; `CLAN_NO_COMMIT=1` where it is clan; no `SSH_AUTH_SOCK` or `SSH_AGENT_PID` in its environment; and an SSH configuration naming only `/var/lib/fleet-deployer/keys/id_rsa`, the key file that holds `keys.ssh.current`.

#### Scenario: the vars check sees no age identity in the VM test
- **WHEN** the VM test requests a deploy
- **THEN** the vars check the request starts sees no `SOPS_AGE_KEY_FILE`

### Requirement: Only deploy targets accept the deployer's key

When `flake.lib.fleetDeployer.keys` is set, every target SHALL carry exactly the declared deployer keys (`keys.ssh.current`, and `keys.ssh.previous` while one is declared), each once as `flake.lib.fleetDeployer.targetKeyLine (name == deployerHost) <key>`, on its deploy account and on no other account. Each line is `from="<cinnabar's tincr, ZeroTier IPv6 and IPv4 addresses>",restrict <key>`. On the deployer host itself, the `from=` list also admits loopback (`127.0.0.1,::1`), because the host resolves its own name to a loopback address (F82). The deploy account is root on NixOS and `flake.lib.hosts.<name>.deployUser` on darwin. No other machine SHALL carry any of the keys on any account.

#### Scenario: an excluded host gains the key
- **WHEN** the host judge is given stibnite, which is not a target, with the deployer's key on any account
- **THEN** it yields exactly one problem, and so would stibnite's machine check

#### Scenario: an unrestricted line on a target
- **WHEN** the host judge is given a target whose deploy account carries the key without `from=` and `restrict`
- **THEN** it yields exactly one problem naming the account and the expected line

### Requirement: Deploys hold a per-host lock and one of two slots

`fleet-deploy-request` SHALL probe the target at `flake.lib.hosts.<name>.targetHost` before it evaluates the commit, ending the request with status 5 if it does not answer (F83). It SHALL then hold one of two slot locks under `/run/fleet-deployer/slot/` while it evaluates, release it, and probe the target again at the address resolved from the commit. It SHALL then hold `/run/fleet-deployer/lock/<machine>` (waiting at most 600 s) until the health check ends, and hold a slot again while the deploy command runs. A lock not obtained in time SHALL end the request with status 4.

#### Scenario: concurrent requests in the VM test
- **WHEN** the VM test sends two requests for the same target one second apart
- **THEN** both exit 0, and the second deploy starts after the first deploy's end, as the stand-in deploy command's log shows

#### Scenario: a held host lock in the VM test
- **WHEN** the VM test holds the target's lock for longer than the configured wait and sends a request
- **THEN** the request exits 4

### Requirement: Each request ends in one exit status

`fleet-deploy-request` SHALL probe the target with `ssh -o ConnectTimeout=<probeTimeout>` before taking the host's lock. It SHALL end every request with exactly one of: 0 deployed, 3 refused, 4 busy, 5 unreachable, 6 failed, 7 unhealthy, 8 rolled back, 9 unconfirmed. The health check SHALL run `settle` seconds after the deploy command returns and requires:
- SSH answers;
- the target's newest `/var/log/deploy-record.jsonl` line has `closure` equal to the deployed toplevel;
- on NixOS, `systemctl --failed` lists no unit;
- on darwin, every `org.nixos.*` job in `launchctl list` has last exit status 0 or none.

#### Scenario: an unreachable target in the VM test
- **WHEN** the VM test stops the target's sshd and sends a request
- **THEN** the request exits 5 within 15 s and `/run/fleet-deployer/lock/target` was not created

#### Scenario: a failed unit in the VM test
- **WHEN** the VM test deploys a closure with a failing unit
- **THEN** the request exits 7 naming the unit, and the target keeps that closure after the confirm window

### Requirement: The target arms its own rollback before the deploy

Before it deploys, `fleet-deploy-request` SHALL arm the watcher with one command on the target that, under the deploy record's lock, requires the request's own hold to be active, reads the system the target runs and the one it starts from, and hands both to the watcher, stopping no other watcher. On NixOS it starts `fleet-deploy-watch` by `systemd-run --unit fleet-deploy-watch-<id>`; on darwin it runs `sudo fleet-deploy-watch --arm`, which bootstraps the target's declared job into launchd.

**When the hold is not active**: the request ends failed and arms nothing. A hold released before the arming would otherwise let the gate start a release with its own watcher, and the deployer would arm over it. On darwin the arming also fails while the job is already loaded.

**Arguments**: both pass `<id> <activationWait> <confirmWindow>` with the two systems; how the systems are passed is task 8.6's to settle.

**Not built**: reading the two systems in the arming command, and stopping no watcher. As built the deployer reads the running system earlier over a connection of its own, the watcher records `/run/current-system` itself once it has started, and the arming stops every unit named `fleet-deploy-watch-*`. Decided on 2026-12-23; tasks 8.6 and 8.7.

**Waits first**: a deploy waits while another rollback watcher runs on the target, and ends busy when one outlasts the wait (`converge-fleet-to-main-by-pull`, `The gate and the deployer exclude each other on a host`).

#### Scenario: the two systems are read where the watcher starts
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` deploys to a fixture target whose running system changes between the request's first connection and its arming
- **THEN** the watcher is armed with the system the target ran at the arming, and the request's record names that system as `previous`; a mutant that passes what an earlier connection read fails the case

#### Scenario: a running watcher is not stopped
- **WHEN** the same check arms on a fixture target where another watcher unit runs
- **THEN** that unit is still running after the arming command

#### Scenario: the request's hold was released before the arming
- **WHEN** the same check deploys to a fixture target whose record gains a release of the request's hold before the arming command arrives
- **THEN** no watcher is armed, nothing is activated and the request exits 6 naming the released hold; a mutant that arms without reading its hold fails the case

### Requirement: The rollback watcher returns the target to the systems it was armed with

The watcher SHALL wait up to `activationWait` seconds for `/run/current-system` to differ from the running system it was armed with, and then up to `confirmWindow` seconds for `/run/fleet-deploy/<id>.confirmed` (`/var/run/fleet-deploy/` on darwin), ending as soon as that file exists. When it is absent, it SHALL put the running system and the start-up system back, each to the one it was armed with, and SHALL NOT make the first the second. It SHALL unload its own launchd job on every path.

On NixOS it SHALL start each switch of the return only once no other switch holds `/run/nixos/switch-to-configuration.lock`, read without taking it, and SHALL repeat one that lost the lock to another, for at most 1,200 s in all. It SHALL report the target as returned only when the target runs the system it was armed with, the start-up system was put back, and the switch ended well. A switch ended well when it ended with 0, or with the status for a failed unit without naming a failed activation script. When it does not report the target as returned, it SHALL say what of the return is missing and what the target runs, and, where that is certain, what a restart starts.

**Not built**: the two systems. As built the watcher has one, reads it for itself after starting, and returns by setting the system profile to it and activating it with `switch`, which makes it the start-up system. A model of the design found the order in which that makes an unhealthy push the start-up system. Task 8.6.

#### Scenario: the confirm never arrives in the VM test
- **WHEN** the VM test deploys a closure whose firewall drops the deployer's SSH
- **THEN** the request exits 8. The target's current system is the previous closure again within 60 s after it, and its newest deploy record names the previous closure with the dropped closure as `previous_closure`.

#### Scenario: the watcher is armed with a system the target no longer runs
- **WHEN** `checks.x86_64-linux.fleet-deploy-watch` starts a watcher armed with a running system after the fixture's running system has already changed, and no confirmation arrives
- **THEN** the watcher returns the fixture to the running system it was armed with; a mutant that reads the running system itself returns nothing

#### Scenario: a return on a host that runs one system and starts from another
- **WHEN** the same check arms a watcher with running system U and start-up system P, a third system is activated, and no confirmation arrives
- **THEN** the fixture runs U again and still starts from P; a mutant that sets the start-up system to U fails the case

#### Scenario: a return while the deployed system's switch still runs
- **WHEN** the same check ends a watcher's window while another switch holds the lock, frees it later, has another switch take it just before the watcher's own, and in a further case never frees it
- **THEN** the first two return the fixture once the lock is free and report the return. The last ends after its bound, reports that the fixture did not return and what it runs, and no post or log line claims a return. A lock on the same inode of another filesystem holds nothing up. Mutants that do not wait, do not repeat, do not read the result, or compare the inode alone fail their case

#### Scenario: a return whose switch ends with a status
- **WHEN** the same check returns four fixtures. The switch of the first brings the old system back and ends with status 4. The switch of the second brings it back and dies. The switch of the third ends with 4 after a failed activation script. The switch of the last fails and leaves the running system as it is
- **THEN** the first is reported as returned, the next two as back only in part, and the last as not returned

### Requirement: The deployer arms and switches only while no other activation runs

On a NixOS target `fleet-deploy-request` SHALL try the lock that `switch-to-configuration` holds for its whole run, `/run/nixos/switch-to-configuration.lock`, just before it arms the watcher and again right before its own switch, dropping it at once. When another process holds it, the request SHALL end busy, with nothing armed or activated.

**Reason**: a watcher armed beside another activation would return the target from that activation's system. The lock is dropped at once, and tried last in each command, because an activation that starts while it is held dies.

#### Scenario: another activation runs on the target
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` deploys to a fixture target where another process holds the switch lock at the arming, and again where it is taken between the arming and the switch
- **THEN** the first request arms nothing and exits 4, and the second activates nothing; a mutant that does not try the lock arms and activates

### Requirement: The deployer activates only under its own running watcher and its own active hold

The command with which `fleet-deploy-request` activates SHALL take the deploy record's lock on the target, check that this request's own watcher runs there and that its own hold is still active, start the activation in a unit of its own, and release the lock before the activation runs. When either check fails, the request SHALL end failed and activate nothing.

**Reason**: a restart of the target between the arming and the activation ends the watcher, a transient unit, and the deployer as built then activates with nothing to return the target; a model of the design found that order. And a deployer that is only slow can have its hold released on the host by a person who takes it for dead and then deploys by hand (`converge-fleet-to-main-by-pull` D6); without the second check both would activate. Once the activation is started, a hand deploy finds the watcher running and waits.

**Not built**: task 8.5. A request that ends here releases its own hold when it is still active.

#### Scenario: the target restarts between the arming and the activation
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` deploys to a fixture target on which the request's watcher no longer runs when the activation command arrives
- **THEN** nothing is activated, the request exits 6 naming the missing watcher, and its hold is released; a mutant that checks for the watcher in an earlier command, and one that does not check, each activate and fail the case

#### Scenario: the request's hold was released on the host
- **WHEN** the same check deploys to a fixture target whose record gains a release of the request's hold before the activation command arrives
- **THEN** nothing is activated and the request exits 6 naming the released hold; a mutant that does not read its hold, and one that reads it without the record's lock, each fail the case

### Requirement: A watcher unit that ended failed is reported before the deploy

When `fleet-deploy-request` finds on the target a watcher unit that ended failed, its first message to the requester SHALL say so and name the unit, since the return that watcher was making may not have completed. It SHALL clear such a unit and SHALL NOT stop a watcher that runs.

**Not built**: task 8.7. As built the deployer stops and clears every unit named `fleet-deploy-watch-*` without a word.

#### Scenario: a failed watcher unit on the target
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` deploys to a fixture target that holds a watcher unit in the failed state
- **THEN** the first line the requester receives names that unit and says a return may not have completed, and the unit is cleared; a mutant that clears it silently fails the case

### Requirement: A darwin target declares the watcher's job in the system domain

Every darwin target's configuration SHALL declare the watcher's job in launchd's `system` domain, with no user other than root, not kept alive, running `fleet-deploy-watch --run`.

#### Scenario: a darwin watcher outside the system domain
- **WHEN** a darwin target's watcher job is declared in another domain, for another user, kept alive or running another program
- **THEN** its `darwin-<host>` machine check fails evaluation naming the problem

### Requirement: The deployer confirms the watcher and reports a rollback only after reading it

`fleet-deploy-request` SHALL confirm with `fleet-deploy-watch --confirm <id>` on the target as soon as SSH answers after the settle period, and SHALL stop the watcher when the deploy command fails. When the confirmation fails or is refused, it SHALL read the target's `/run/current-system` until `confirmWindow + rollbackGrace` seconds have passed. It SHALL end with status 8 only once the target runs the previous closure, and with status 9 otherwise.

**Not built**: confirming through `--confirm`. As built the deployer creates `<dir>/<id>.confirmed` over SSH, which cannot be refused: it succeeds even when the watcher's window has just ended and the watcher is returning the host. Task 8.5.

**Older watcher**: a target whose running watcher has no `--confirm` fails the confirmation, which is read as failed and never as accepted. Task 8.5 reads each target's watcher before it lands.

#### Scenario: the confirm fails while the target keeps the deployed closure
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` deploys to a fixture darwin target whose confirmation fails and whose running system stays the deployed closure
- **THEN** the request exits 9, `unconfirmed`, and is not reported rolled back; the same target read back on its previous closure exits 8

### Requirement: Every request is written to the request log and posted to ntfy

`fleet-deploy-request` SHALL append one JSON line to `/var/lib/fleet-deployer/requests.jsonl` (mode `0600`) for every request, refusals included. The line holds `ts`, `id`, `requester`, `command`, `session`, `machine`, `target`, `commit`, `closure`, `previous`, `outcome`, `reason` and `finished`. `target` is the requested target as received, every word between `deploy` and the commit or `--session`, and is null when the command was refused before it. `previous` is the target's running system read before the deploy. `fleet-deploy-notify`, a root oneshot started by a path unit on that file, SHALL post each new line once through `ntfy-send` to the topic `fleet-deploy`, with `Priority: high` for `refused`, `unhealthy`, `rolled-back` and `unconfirmed`, reading the token from the alerter token file.

#### Scenario: notices in the VM test
- **WHEN** the VM test has sent all its requests
- **THEN** the recording `ntfy-send` holds one post per request line on topic `fleet-deploy`, each starting with its outcome, high priority exactly for the four outcomes, and the request log has mode `0600`

### Requirement: The deployer's keys are readable by its account only

On the deployer host:
- `fleet-deployer-keys` SHALL run with `UMask=0277`;
- `systemd.tmpfiles` SHALL declare `/var/lib/fleet-deployer/keys` mode `0700` owned by `fleet-deployer`;
- `fleet-deployer-keys` SHALL create the post-quantum age identity `keys/age-pq.key` when it is absent, beside the classical `keys/age.key`, never replacing an existing key, write its public half to `keys/age-pq.pub`, and assemble `keys/age-keys.txt` from `age-pq.key` followed by `age.key`;
- `fleet-deployer-keycheck.service` SHALL be given `keys.age`, or `none` when `keys` is null, as `FLEET_DEPLOYER_AGE_RECIPIENT`, and SHALL fail when that variable is unset, when `keys/` or a key file has another mode or owner, when no age identity in `keys/age-keys.txt` has the recipient `flake.lib.fleetDeployer.keys.age`, when an age identity file present is not in `keys/age-keys.txt`, when an SSH public half in `flake.lib.fleetDeployer.keys` is held by no key file, or when `keys/id_rsa`, the key file the deployer offers, does not hold `keys.ssh.current`.

No other machine SHALL declare the `fleet-deployer` account or its key service.

**Unused since 2026-12-21**: the age identities. A deploy uploads nothing and reads no secret, so no command is handed `keys/age-keys.txt`. The files, the unit that makes them and the key check that judges them are still built as stated above. Deleting them is task 8.2, which waits for the operator's explicit word.

#### Scenario: a key file is widened in the VM test
- **WHEN** the VM test makes `age.key` mode `0440`
- **THEN** `fleet-deployer-keycheck.service` fails, and passes again once the mode is restored

#### Scenario: the deploy step is handed no age identity in the VM test
- **WHEN** the VM test requests a deploy
- **THEN** the vars check the request starts sees no `SOPS_AGE_KEY_FILE`

#### Scenario: the key check follows the registry's age recipient in the VM test
- **WHEN** the VM test gives `fleet-deployer-keycheck.service` the classical or the post-quantum recipient as `keys.age`, against key files holding the classical identity only, both, the post-quantum identity only, two other identities, or none
- **THEN** it passes exactly when an identity on disk has that recipient: for the classical recipient with the classical identity only or both, for the post-quantum recipient with both or the post-quantum identity only

#### Scenario: the declared modes are widened
- **WHEN** the host judge is given a deployer host whose key directory is declared `0755` or whose key service runs with `UMask=0077`
- **THEN** it yields exactly one problem for each

### Requirement: A deploy is refused unless the newest release contains its commit

While `flake.lib.fleetDeployer.requestConfig.requireRelease` is true, `fleet-deploy-request` SHALL fetch `refs/heads/deploy` with `main` and find the newest release on it, the newest commit there that verifies against the allowed signers of cinnabar's running configuration and names one `Main:` commit; a commit above it that is no release SHALL be passed by. It SHALL refuse with status 3 a commit that is neither that release's `Main:` commit nor its ancestor, and every deploy when the branch is missing or holds no release. A request naming no commit SHALL deploy the release's `Main:` commit. While it is false it SHALL read no release.

**Built, switched off**: design D16; task 8.3. A commit older than the release's `Main:` commit may be deployed. A source that cannot be read ends the request as failed (6), not refused. The runtime tests on `main` run with the setting false; the change that switches it on was tested with it true (task 8.4).

**Switched on by**: a commit that sets `requireRelease`, made after the operator's first release and on his word at that time (task 8.4). The check is never inferred from whether `deploy` exists: once the setting is true, a missing branch refuses.

**Signers**: the operator's steering keys, as `converge-fleet-to-main-by-pull` renders them for comin (`comin accepts only heads signed by the operator's steering keys`), rendered into the deployer host's own configuration and never read from the commit being deployed.

#### Scenario: a merged commit that was not released
- **WHEN** `checks.x86_64-linux.fleet-deploy-request`, with `requireRelease` true, requests a commit on `main` that is newer than the `Main:` commit of the fixture's newest release
- **THEN** the request exits 3 naming the release, and no command runs on the target

#### Scenario: a request names no commit
- **WHEN** the same check requests a deploy naming no commit while `main` is two commits ahead of the newest release
- **THEN** the deployed commit is the release's `Main:` commit, not the head of `main`

#### Scenario: deploy holds no release
- **WHEN** the only commit of the fixture's `deploy` is unsigned, signed by a key the running configuration does not list, or names no single `Main:` commit, or the branch is missing
- **THEN** every deploy request exits 3 naming `deploy`

#### Scenario: signers offered by the deployed commit
- **WHEN** the requested commit's own tree lists another signer, which signed the head of `deploy`
- **THEN** the request exits 3, because the signers are those of the running configuration

#### Scenario: the setting is false
- **WHEN** the check requests a deploy with `requireRelease` false and no `deploy` branch
- **THEN** the request deploys the head of `main`, as before this requirement

### Requirement: The deployer takes the source from the convergence setting

`fleet-deploy-request` SHALL fetch from the address that `flake.lib.fleetConvergence.source` gives, with that setting's read credential when it names one, SHALL evaluate the flake in the setting's directory of the fetched tree, and SHALL read `sops/machines/<machine>/key.json` under that directory.

**Built**: task 8.8; design D18. Before it the deployer had a `forge` of its own, fetched without a credential, evaluated the tree's top and read the key file there. Today the setting gives the public repository, its top, and no credential.

#### Scenario: a repository that refuses an anonymous read, with the flake in a subdirectory
- **WHEN** `checks.x86_64-linux.fleet-deploy-request` deploys from a fixture forge that refuses an anonymous fetch and holds the flake in a subdirectory, with the credential at the path the setting names
- **THEN** the request deploys the system that directory's flake gives for the target, after comparing the target's key with the key file under that directory; a mutant that fetches without the credential ends refused, and mutants that evaluate the tree's top or read the key file from the top each fail the case
