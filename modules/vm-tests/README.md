# Runtime tests

These tests start a built system in a virtual machine or a container and look at what it does.
They run when a person or an agent starts them, or once a week, and never on a pull request.
Which test to run for which change stands at each test.
Paths in this file are relative to `modules/`.

## On-demand VM tests

`nixbot.toml` evaluates `checks`, which nixbot scopes to `checks.x86_64-linux` and `checks.aarch64-darwin`, both required; VM tests live under `vmTests`, which nixbot never runs.
Every pull request evaluates each `vmTests.x86_64-linux` test through `checks.x86_64-linux.vm-test-evaluates-<name>` (`checks/vm-test-evaluates.nix`), a text file of the test's drvPath that builds nothing of the test, so a test that stops evaluating fails the gate.
The gate's failure names the evaluation error.
New VM test modules belong in `vm-tests/` and assign `perSystem.vmTests`, discovered like any other module.
A new runtime test needs its own `testSizes.vmTests` entry and a `testSizes.checks` entry for its `vm-test-evaluates-<name>` check in that module's literal set.

### Where a runtime test runs

A runtime test builds only on a builder advertising the features its derivation requires.
QEMU VM tests need `kvm`, which only Pyrite advertises; systemd-nspawn container tests need `uid-range`, which Magnetite advertises, and Pyrite from its first deploy with the `auto-allocate-uids` settings added on 2026-11-23.
`nix-builders-wiring` holds each Linux builder's settings to what it advertises.

Run a test from a checkout of the intended revision on that host, or from a dispatcher such as Stibnite.
Stibnite routes a kvm test to Pyrite and a container test to whichever of the two is less loaded, Magnetite on a tie for its higher `speedFactor` (nix's `build-remote`).
To keep a container test off the store host, run it on Pyrite with `--builders ''`, without which Pyrite's own daemon dispatches it to Magnetite.
Run it on Pyrite itself, `ssh pyrite.sciexp.internal nix-build-locked nix build --builders "''" '<source>#vmTests.x86_64-linux.<name>'`, against a source already there.
The outer quotes are for your own shell and the inner ones for Pyrite's: without the outer ones ssh drops the empty argument, and `nix` takes the source for the list of builders.
That source is a checkout on Pyrite, or the store path `nix flake archive --to ssh-ng://pyrite.sciexp.internal "git+file://$PWD?rev=<commit>"` prints.

`nix build --store ssh-ng://pyrite… --builders ''` from another host does not keep the build on Pyrite: the flag does not reach Pyrite's daemon, which handed such a `fleet-ingress` build to Magnetite (`openspec/changes/declare-test-size-classes/tasks.md` task 1.6).
The commands below are as run in a checkout on the host that builds them, each with `nix-build-locked` in front (`nixos/README.md`, "The build lock"):

```sh
nix build .#vmTests.x86_64-linux.omnigent-worker-isolation    # Pyrite, kvm
nix build .#vmTests.x86_64-linux.omnigraph-local-root         # Pyrite, kvm
nix build .#vmTests.x86_64-linux.omnigraph-state-directory-transitions  # Pyrite, kvm
nix build .#vmTests.x86_64-linux.omnigraph-seed               # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.kanidm-backup-restore        # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.postgresql-backup-restore    # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.postgresql-backup-restore-prepare-starts-no-dumps  # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.rauthy-backup-restore        # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.service-files-backup-restore # Pyrite, kvm
nix build .#vmTests.x86_64-linux.rauthy                       # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.rauthy-mesh                  # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.ironstar                     # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.ironstar-new-build           # Pyrite, kvm
nix build .#vmTests.x86_64-linux.totum-main                   # Pyrite, kvm
nix build .#vmTests.x86_64-linux.totum-stage                  # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.greptimedb-pipeline          # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.devloop-ingest               # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.devloop-ingest-flow          # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.devloop-ingest-reconcile     # Pyrite or Magnetite, uid-range; enormous, announce first
nix build .#vmTests.x86_64-linux.record-files                 # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.fleet-ingress                # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.fleet-ingress-outage         # Pyrite or Magnetite, uid-range; enormous, announce first
nix build .#vmTests.x86_64-linux.alert-rule-sql               # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.perses-greptimedb            # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.caddy-root-from-vars         # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.log-addresses                # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.log-addresses-unfiltered     # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.ntfy-restart                 # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.web-reach                    # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.gitea-mq-reach               # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.gitea-sign-in                # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.matrix-public-paths          # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.sshd-declared-keys           # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.greptimedb-oom-order         # Pyrite, kvm
nix build .#vmTests.x86_64-linux.greptimedb-rollback          # Pyrite, kvm
nix build .#vmTests.x86_64-linux.renovate-token               # Pyrite, kvm
nix build .#vmTests.x86_64-linux.fleet-alert-switch           # Pyrite, kvm
nix build .#vmTests.x86_64-linux.nixbot-restart               # Pyrite, kvm
nix build .#vmTests.x86_64-linux.nix-build-groups             # Pyrite, kvm
nix build .#vmTests.x86_64-linux.mglru-off                    # Pyrite, kvm
nix build .#vmTests.x86_64-linux.homepage-kept                # Pyrite, kvm
nix build --builders '' .#vmTests.x86_64-linux.observability-notify-line # Pyrite, container
nix build .#vmTests.x86_64-linux.tincr-mesh                   # Pyrite, kvm
nix build .#vmTests.x86_64-linux.headscale                    # Pyrite, kvm
nix build .#vmTests.x86_64-linux.tincr-mesh-partition         # Pyrite, kvm
nix build .#vmTests.x86_64-linux.fleet-deployer               # Pyrite, kvm
nix build .#vmTests.x86_64-linux.cluster-from-git             # Pyrite, kvm
nix build .#vmTests.x86_64-linux.cluster-from-git-cilium      # Pyrite, kvm
nix build .#vmTests.x86_64-linux.cluster-from-git-stream      # Pyrite, kvm
nix build .#vmTests.x86_64-linux.cluster-local                # Pyrite, kvm
```

`vmTests.aarch64-darwin.*` run on stibnite only, started there by hand (`clan/services/nix-builders/README.md`, "The Linux builder on stibnite").

NixOS advertises `kvm` in `nix.settings.system-features` unconditionally, and the claim is true only on Pyrite: Cinnabar, Electrum, Galena, Magnetite, and Scheelite are cloud VMs without nested virtualisation.
Every NixOS host therefore imports `system/kvm-declaration.nix` and states `declaredKvm.present` explicitly.
Evaluation cannot inspect a machine's device nodes, so the option is an operator declaration, and a wrong one is visible at one line per host instead of inherited silently.
Corrected advertisements take effect only after each machine is activated.

### Mutants

A mutant is a vmTest with its own size class and vm-test-evaluates entry, whose script is `flake.lib.vmTestMutantScript { subtest; failure; } script` (`vm-tests/mutant.nix`).
It passes only when an exception whose message contains `failure` first leaves the named subtest; a pass, any other failure, or a timeout fails it.
Code only the mutant runs is not linted, so it belongs in shell commands the script passes to `succeed`.

### `fleet-deployer`

`fleet-deployer`, a medium test on Pyrite (`kvm`), runs the fleet deployer's request path end to end in two QEMU VMs, with a local forge, cache and ntfy and stubs for the commit's evaluation and clan.
What it establishes: the header of `modules/vm-tests/fleet-deployer.nix`, and also:
- a request with a hostile inherited environment (another user's `XDG_RUNTIME_DIR`, no `HOME`, an unwritable `TMPDIR`) still deploys.
  The request command replaces its environment with the account's own: `HOME`, `XDG_RUNTIME_DIR`, `XDG_CACHE_HOME` and `TMPDIR` under `/var/lib/fleet-deployer`, the directories 0700;
- every stub refuses to run without a usable `HOME`, `XDG_RUNTIME_DIR` and `TMPDIR`, as clan and nix need;
- an activation that writes its deploy record and exits 0 without switching ends as unhealthy, because the running system is not the deployed closure.

Its stand-ins and waits are shortened (`lockWait` 15, `settle` 1, a deploy step that ends with its switch unit) and `confirmWindow` stays 20, and it ran 141.82 s of script on Pyrite on 2026-12-02.

It establishes nothing about clan, the forge, niks3, ntfy or darwin.

### `nixbot-restart`

`nixbot-restart`, a large test on Pyrite (`kvm`), restarts nixbot in one QEMU VM while one build runs, one is evaluated and one is pending, and requires a successful verdict of all three.
It then restarts nixbot while it looks for a merge's steps, and requires that each step runs exactly once.
Run it before a move of nixbot's pin lands: a release on magnetite cuts builds off after ten minutes because of what it shows. If it fails, set `nixbotBusyEnds` in `modules/lib/fleet-convergence.nix` to false in the same change.
What it establishes: the header of `modules/vm-tests/nixbot-restart.nix`.

### `nix-build-groups`

`nix-build-groups`, a medium test on Pyrite (`kvm`), tests the Nix daemon under build load in one QEMU VM, without and with `flake.modules.nixos.nix-build-groups`, and enables and disables the module while a build runs.
Run it before updating Nix or systemd: the module depends on the cgroup layout that Nix creates and on how systemd resets a unit's cgroup controllers at start.
What it establishes: the header of `modules/vm-tests/nix-build-groups.nix`.

### `omnigraph-seed`

`omnigraph-seed`, a small test on Pyrite or Magnetite (`uid-range`), runs the omnigraph seed units in one systemd-nspawn container (29.35 s of script on Pyrite on 2026-12-02).
What it establishes: the header of `modules/vm-tests/omnigraph-seed.nix`.

### `omnigraph-local-root` and `omnigraph-state-directory-transitions`

Both are medium tests on Pyrite (`kvm`), each one QEMU VM with a ZFS dataset.
`omnigraph-local-root` (85.23 s of script on Pyrite on 2026-12-02) serves, recovers, backs up and restores a local omnigraph root on the dataset.
`omnigraph-state-directory-transitions` (63.99 s) moves the units' state directory between generations and stores.
What each establishes: the header of its module.
`checks.x86_64-linux.node-exporter-textfile` holds the textfile directory's activation cleanup, which needs no VM.

### `kanidm-backup-restore`

`kanidm-backup-restore`, a medium test on Pyrite or Magnetite (`uid-range`), backs up and restores Kanidm with invented accounts through `flake.modules.nixos.postgresql-backup` in one systemd-nspawn container.
It plants four faulty backups and two ways for the encryption to fail.
Its script ran 50.60 s on Pyrite on 2026-12-24, before the encryption was added.
It establishes that:
- the job uploads Kanidm's newest online backup, encrypted, and its version;
- no name in the backup can be read in the snapshot;
- the encrypted backup opens with throwaway keys of the root and recovery keys' kinds, and not with a machine's key;
- the newest snapshot that holds the backup and its version is found after later runs without them;
- a server on the database restored from that snapshot accepts `idm_admin`'s password, and holds a person and a membership added after an older backup, and an OAuth2 client with its secret.

A missing, stale, cut-short or foreign backup must fail the run, leave PostgreSQL's copy uploaded and its time recorded, stop only Kanidm's, and give a restore without `kanidmd`'s line `Restore Success!`.
The test does not establish R2, the real secrets, the nightly timers, whether half an hour suffices to write magnetite's backup, retention, or a sign-in with a passkey.

### `postgresql-backup-restore`

`postgresql-backup-restore`, a small test on Pyrite or Magnetite (`uid-range`), backs up and restores PostgreSQL through `flake.modules.nixos.postgresql-backup` in one systemd-nspawn container (21.57 s of script on Pyrite on 2026-12-03).
`postgresql-backup-restore-prepare-starts-no-dumps` runs the same script on the job with no prepare step and passes only when "sentinel missing" is the first failure, in the subtest "the restored data equals the recorded data" (20.71 s on Pyrite on 2026-12-03).
What it establishes: the header of `modules/vm-tests/postgresql-backup-restore.nix`.

### `service-files-backup-restore`

`service-files-backup-restore`, a medium test on Pyrite (`kvm`), backs up the files of Gitea, Synapse and Omnigent through `flake.modules.nixos.service-files-backup` in one QEMU VM with a ZFS dataset, loses them and restores them.
What it establishes: the header of `modules/vm-tests/service-files-backup-restore.nix`.

### `rauthy`

`rauthy`, a large test on Pyrite or Magnetite (`uid-range`), runs one instance of `flake.modules.nixos.rauthy` with apps, an OpenID provider, a mail server and people who use a headless Chromium with virtual passkeys, in three systemd-nspawn containers.

The package is pinned ahead of nixpkgs.
Renovate opens no pull request for it until a person approves the update on its dashboard: at once when a release closes a security fault or repairs something we need, otherwise once a month, because each costs a long build.
No update of it merges by itself.
When nixpkgs has 0.38.5 or later, `pkgs/by-name/rauthy/` and its rule in `.github/renovate.json` go.
Run the test on every new version before the deploy: it alone shows that Rauthy still refuses every password and that `rauthy-<name> link` still understands the database.
What the test does not show is listed in D13 of `openspec/changes/add-rauthy-sign-in-server/design.md`.
What it establishes: the header of `modules/vm-tests/rauthy.nix`.

`rauthy-mesh`, a medium test beside it, covers an instance at a name with reach `mesh`, as magnetite's is; its header says what it establishes.
Run it before merging a change to the virtual hosts in `services/rauthy/nixos.nix`, to `nixos/web-reach.nix`, or to `machines/nixos/magnetite/ironstar-stage-address.nix`, through which an app stands behind cinnabar's Caddy.

`rauthy-<name> link`, `restore` and `forbid-passwords` each write a line under `rauthy_used_<name>` and send a mail to the account's owner or the administrators, after a restore to those from before it too.
`link` for an account without a valid link leaves no line.
The lines stay on the host; anybody there can add one under the tag, and only root can remove one.
`link` refuses without a terminal, and the others then name accounts by number only, because an agent's commands and their output go into the telemetry.
That guards against accident only: a pseudo-terminal gets past it.
The unit reads the password policy only when it starts: a policy changed on a running server is found at the next start, which can be weeks away.

### `ironstar`

`ironstar`, a large test on Pyrite or Magnetite (`uid-range`), runs two instances of `flake.modules.nixos.ironstar` with a real Rauthy, a caddy on another host and people who use a headless Chromium with virtual passkeys, in three systemd-nspawn containers.
Run it on every change to `services/ironstar/`, and before the deploy on every new version of ironstar or Rauthy: it alone shows that Rauthy's tokens still satisfy what ironstar demands before it changes a right, and that a copy can be restored.
What it establishes: the header of `modules/vm-tests/ironstar.nix` and its cases.

### `ironstar-new-build`

`ironstar-new-build`, a medium test on Pyrite (`kvm`), takes a virtual machine through releases of `flake.modules.nixos.ironstar` with programs that stand in for ironstar.
Run it on a change to `ironstar-instance serve` or `restore`, or to `nixos/start-up-system.nix`.
What it establishes: the header of `modules/vm-tests/ironstar-new-build.nix` and its cases.

### `rauthy-backup-restore`

`rauthy-backup-restore`, a medium test on Pyrite or Magnetite (`uid-range`), backs up two Rauthy servers with invented accounts through `flake.modules.nixos.postgresql-backup` in one systemd-nspawn container.
It plants eight faults in one server's copy or its list of deletions, and restores that server onto an emptied directory from the job's own snapshot.
It establishes that:
- a bad copy is left out alone;
- a copy whose list is missing or old is uploaded all the same;
- no name of an account can be read in the snapshot without the key;
- a bad copy, and a list that is missing or old, each fail the run with the server's name and stop only that server's recorded time;
- the restored server has its former account, signing keys and list of deletions;
- the same run takes files that stand in for ironstar's copy and tables, waits for a copy that is being made, and fails for it alone when the tables are old.

The uploaded copy opens with each of three keys and not with a machine's.
These are throwaway keys, two of the YubiKey root keys' kind in software, so the test does not establish that the real ones open a copy.
Nor does it establish R2, the real secrets, the nightly timers, or a sign-in with a passkey after the restore, which `rauthy` shows.

### `sshd-declared-keys`

`sshd-declared-keys` (small) runs sshd under `base-sshd-declared-keys` and Gitea's exception `gitea-sshd-keys` in one systemd-nspawn container (`uid-range`), checking `sshd -T` and real logins over loopback (4.26 s of script on Pyrite on 2026-12-21); `sshd-declared-keys-without-base-part` and `sshd-declared-keys-without-gitea-block` each leave one part out.
What it establishes: the header of `modules/vm-tests/sshd-declared-keys.nix`.

### `omnigent-worker-isolation`

`omnigent-worker-isolation`, a small test on Pyrite (`kvm`), runs the Omnigent worker guards no evaluation-time check can reach.
What it establishes: the header of `modules/vm-tests/omnigent-worker-isolation.nix`.

It is not a sandbox and establishes nothing about confining hostile code inside a worker account.
It stubs `ExecStart`, declares no credentials and has no Darwin node type, so it is no evidence about the Omnigent client, the Clan-vars-to-sops delivery path, Stibnite or any Darwin host.
It runs only when a KVM-capable builder is reachable, so it is on-demand evidence and must not be described as coverage.
`checks.x86_64-linux.omnigent-worker-linux` remains the fleet-wide regulator for the precondition script's own behaviour.
It ran 42.67 s of script on Pyrite on 2026-12-02, with the effective UMask and NoNewPrivs checks and the Incus admin socket's root control.

### `shared-reference-tree`

`shared-reference-tree` and `shared-reference-tree-migration`, small tests on Pyrite (`kvm`), each boot one QEMU VM with the shared ghq reference tree.
What they establish: the header of `modules/vm-tests/shared-reference-tree.nix`.
`shared-reference-tree` ran 40.10 s of script on Pyrite on 2026-12-02.
Its mutants `shared-reference-tree-group-writable` and `shared-reference-tree-broken-control` each pass only when the access script fails in the subtest that judges what they break, with the message that subtest's assertion gives.
They passed in this way on 2026-12-02, after 33.01 s and 32.24 s of script.

### `greptimedb-pipeline`

`greptimedb-pipeline`, a medium test on Pyrite or Magnetite (`uid-range`), runs the telemetry store and both collector roles in one systemd-nspawn container, with Magnetite's databases, TTLs and `greptimedb-users` credentials.
It is medium because its store-restart leg waits on the fleet exporter's retry, which the test sets to one second.
That leg first waits for the exporter's failed send while the store is down.
The test's script ran 20.16 s on Pyrite on 2026-12-03, against 23.14 s on 2026-12-02 at the production retry interval.
What it establishes: the header of `modules/vm-tests/greptimedb-pipeline.nix`.
It uses local `File` storage, so it establishes nothing about R2; a container shares the build host's kernel, so it establishes nothing about OOM behaviour.

### `greptimedb-rollback`

`greptimedb-rollback`, a large test on Pyrite (`kvm`), upgrades the telemetry store from the version in `former` to the packaged one and rolls it back, in one QEMU VM with a ZFS dataset and RustFS as the S3 server.
Its script ran 258 to 295 s.
What it establishes: the header of `modules/vm-tests/greptimedb-rollback.nix`.
Run it before a release with another version of GreptimeDB; every version update must also set `former`.
The upgrade runbook is "Updating the store" in `packages/docs/src/content/docs/development/operations/fleet-observability.md`.

### `devloop-ingest`, `devloop-ingest-flow` and `devloop-ingest-reconcile`

All three run in one systemd-nspawn container on Pyrite or Magnetite (`uid-range`), each case inside a subtest of its name.
It holds PostgreSQL with the nixbot input's migrations and fixture rows, the telemetry store with its schema job, the collector with the dev-loop logs path, a stub `gitea-mq.service` printing fixture batch lines, and `devloop-reconcile`.

`devloop-ingest` runs the collection-path and alert-rule cases, a large run.
The `overlap` case takes about 188 s, because it waits for three receiver polls at 60 s intervals.
The times of its script:
- 247.33 s, and 264 s for the whole build, on Pyrite on 2026-11-24, with `sizeRule` and `runtimeRules`;
- 266.11 s on 2026-11-30, 89% of its limit;
- 257.16 s on 2026-12-02 with the queue lines and the alert transition file;
- 265.77 s on 2026-12-03 with its cases as subtests, against 267.87 s on 2026-12-02 before them;
- 264.93 s on 2026-12-05 with `convergenceRule`, which took 6.37 s;
- 247.64 s later that day without `sizeRule`, whose case moved to `alert-rule-sql`;
- 260.23 s on 2026-12-23 with `releaseRecord`.

No case of it reads one journal line twice, as a restart of the collector can.
That the second copy overwrites the first follows from the tables' primary keys and has not been tested.

`devloop-ingest-reconcile` runs `firstStart`, its readiness precondition, then `reconcile`, an enormous run.
Its script took 1,549.93 s on Pyrite on 2026-12-02 with the C9 and C10 leg.
On 2026-11-24, before it had that leg, the script took 1,490.54 s and the whole build 1,506 s.
`reconcile` starts about 15 s into the script.
It runs clauses C1 to C8 within one UTC day, waiting for the next day when fewer than 27 minutes remain.
It then runs the C9 and C10 leg within one UTC day, waiting for the next day when fewer than 7 minutes remain.
On 2026-12-02 clauses C1 to C8 took about 1,505 s from the case's start, and the C9 and C10 leg 24.86 s.

`devloop-ingest-flow` runs `firstStart`, `mqEvents`, `alertEvents`, `ciBuildProject` and `flowQueries`, the delivery view's queries over rows the collector wrote.
It is a medium run because its cases wait on the receivers' polls.
Its script took 26.39 s on Pyrite on 2026-12-02.
On 2026-12-03, with its cases as subtests and the journal vacuumed by size, it took 27.00 s, against 29.15 s on 2026-12-02 before these changes.

What the three tests establish: the header of `modules/vm-tests/devloop-ingest.nix`, and also that:
- no table has a `body` column;
- rows re-read on three polls are stored once;
- each `devloop-reconcile` clause fails on its mutant and passes on the fixture day;
- `PullRequestQueueWaitBurn`'s query returns a row only for its firing fixture;
- `IetsEvaluationUnhealthy`'s query returns a row for each killed or crashed iets evaluation record and none for a clean one;
- runtime-test result lines written to the weekly run's file reach `runtime_test_result`, and `RuntimeTestCostDrift` and `EnormousTestStale` return exactly their firing fixtures;
- `ConvergenceBehind`'s query, rendered over fixture hosts, returns exactly the host behind its target, the laptop behind after a day of reporting and the host whose hold a release named;
- the same query returns no row with nothing released, with later builds that no release contains, or when rendered with nothing enrolled;
- the same query counts as builds of `main` those of merge-queue batches, and not a pull request's, another branch's, another project's or a cancelled one;
- the releases on a fixture `deploy` reach `release` once each and its unsigned head does not, and `DeployHeadUnverified` returns that head until a release is the head;
- the three documented questions return their fixture answers.

They use fixture nixbot rows and a stub gitea-mq, so the backfill's size, the widest `finished_at` tie and a change in gitea-mq's real messages are observed only on magnetite, at deployment and by `devloop-reconcile`.
A container shares the build host's kernel, so they establish nothing about memory limits.
`devloop-ingest`'s activation case runs the activation script of an `extendModules` variant of the container's system, because the container's systems carry no `switch-to-configuration`, and prints a `limitation:` line.

Run `devloop-ingest` before merging any change to the dev-loop receivers, pipelines, allow-list or reconcile, to the GreptimeDB package or its version, or to the SQL of these rules in `modules/nixos/fleet-alert/rules.nix`: `PullRequestQueueWaitBurn`, `IetsEvaluationUnhealthy`, `RuntimeTestCostDrift`, `EnormousTestStale`, `ConvergenceBehind`.
Only its `burnRule`, `ietsHealthRule`, `runtimeRules` and `convergenceRule` cases run that SQL on a real store.
After a run notice, run `devloop-ingest-reconcile` before merging any change to the receivers, pipelines or reconcile; for the reconcile, build `checks.x86_64-linux.devloop-reconcile` before either test.
Name each log in the pull request.

### `record-files`

`record-files`, a medium test on Pyrite or Magnetite (`uid-range`), runs the programs whose files the collector ships into `devloop` in one systemd-nspawn container: `deploy-request-record`, `export-record` and `fleet-records`.
Run it before merging a change to one of these programs, to how the collector reads or sends record files, or to the columns of their tables.

What it establishes:
- an ended request for a deploy reaches `deploy_request` without its reason, command, requester and session, and these stand neither in the shipped file nor in the collector's queue;
- a line without the expected form fails the unit, and the next request passes;
- the lines of commit titles reach `commit_title` with their scores as numbers, a commit scored again keeps one row, and another `rule_version` adds one;
- `export-record.service`, under its restrictions, reads nixbot's schema, a clone and a compressed log, its row reaches the table `export`, and a second run writes nothing;
- a command with that unit's settings cannot read nixbot's secrets, and can once the setting that hides them is left out;
- a second run of `fleet-records`, once the rows of the first have arrived, writes nothing but its `look`, so each time, text and null comes back from the store as it was written;
- an episode that ended and returns has an empty `ended_at` again;
- both hold across a file that was moved because it was full, and the receiver read each line of every file once;
- the span in the evaluator's file reaches `look`, and without that file the unit does not fail but the last-success stamp stays old;
- another account reads none of the three folders.

The rules of the programs are held by their unit tests.
It does not show the order of two versions of a row that wait while the store is down.
It has no measured run yet.

### `fleet-ingress`

`fleet-ingress` runs in one systemd-nspawn container: the telemetry store, a collector of both roles with its `otlp/mesh` receiver on loopback, and Electrum's evaluated non-ingress collector exporting to it over mutual TLS with throwaway certificates.
`fleet-ingress` is the test to run for a change to what the collectors filter, route or store.
`fleet-ingress` is a medium run, each case inside a subtest of its name.
The times of its script:
- 163.04 s on Pyrite on 2026-12-21 with the rule half of `loginRecord`, which then took 9.81 s;
- 146.93 s earlier that day with `loginRecord`'s record half alone, which took 7.01 s;
- 154.70 s on 2026-12-03 before that case, with its waits polling each second and its fixed sleeps removed, against 204.71 s on 2026-12-02 with the old waits and sleeps.

`fleet-ingress-outage` is the enormous run of the outage, queue, crash-loop, long-run and Langfuse-timer cases.
It measured 1,660.34 s of script and 1,676 s whole on Pyrite on 2026-11-24.
On 2026-12-03, with its cases as subtests, it measured 1,588.96 s of script (langfuse 176.91 s, backPressure 399.96 s, lossControls 275.68 s, crashLoop 395.92 s, longRun 286.73 s, absentClientCa 41.92 s).

The telemetry reads of both tests fail when a collector's endpoint does not answer, so a stopped collector never reads as an empty queue or as no failed send.
Together the two tests establish that:
- the receiver refuses a client without a certificate, with a rogue CA's certificate or at TLS 1.2;
- metrics and deploy records cross the ingress into the store;
- logins to a real sshd in the container with an Ed25519, an RSA and an ECDSA key made in the test reach `devloop.login_event` exactly once through each collector, the ingress host's own and Electrum's;
- each of these rows has the key type and fingerprint `ssh-keygen -l` prints, the client's address and port, the `sshd-session` process that logged the line, and the store's `received_at` not before `ts`;
- `SshLoginWithUndeclaredKey`, as magnetite renders it, returns exactly the ECDSA login on each host when the declared set holds the Ed25519 and RSA keys;
- the same rule returns nothing when the set holds the ECDSA key too, and the Ed25519 login as well as the ECDSA one when the set holds the RSA key alone;
- back-pressure from a stopped store or a refusing limiter fills the agent's queue without loss;
- each envelope clause fails on its negative control when run as its unit;
- each budget fixture fails its clause on the ingress host's unit.

The container's loopback stands in for Magnetite's mesh address, and the test generates its own certificates.
It therefore establishes nothing about the real address, the firewall opening on the mesh interfaces, the deployed certificates or the refusal over the mesh, which are observed at deployment.
The set-up creates the tables of the collectors' own counters before the first case, as a running fleet's store has them.
So neither test shows the store refusing a first metric write that meets another one with other labels, which GreptimeDB does up to 1.3.3.

`fleet-ingress-login-fingerprint-uncaptured`, a medium test not yet measured as a class, runs `loginRecord` alone with Electrum's `journald/sshd-login` operators missing the fingerprint capture.
It passes only when `loginRecord` fails on Electrum's rows.
The test's script ran 15.94 s on Pyrite on 2026-12-21, and 17.65 s later that day with `loginRecord`'s rule half, which it does not reach.

### `caddy-root-from-vars`

`caddy-root-from-vars` runs three systemd-nspawn containers and a client.
`restored` is a caddy importing `flake.modules.nixos.caddy-local-root` with a root and key made in the test and empty storage; `minting` is the same caddy without the module.
Given the test root, the client's curl gets 200 from `restored`, whose served intermediate verifies against that root and whose storage never holds `root.crt`.
It gets exit 60 from `minting`, which mints a root of its own where the probe of `restored`'s storage looks.
It is a small test: 8.27 s of script on Pyrite on 2026-12-02.

It uses a test root, so it establishes nothing about cinnabar's deployed vars, their sops delivery or the root caddy serves on `ntfy.sciexp.internal`.
Those are covered by cinnabar's build-time check, its deploy and `caddy-root-check`.

### `log-addresses`

`log-addresses`, a small test not yet measured, runs cinnabar's Caddy in front of magnetite's nginx in two systemd-nspawn containers and searches their logs for a word that stood in an address after the `?`.
`log-addresses-unfiltered` is the same without the modules that cut the addresses, and passes only when the marked words are in all four logs.
What they establish: the header of `modules/vm-tests/log-addresses.nix`.
Run both before merging a change to `nixos/caddy-logs.nix`, to `nixos/nginx-logs.nix` or to the version of Caddy or nginx.

### `fleet-alert-switch`

`fleet-alert-switch`, a medium test not yet measured, runs the evaluator and its dead-man as `flake.modules.nixos.fleet-alert` declares them, in one VM.
The program in both units is the test's own; it takes 20 s and records when it begins and ends.
The test switches to a system with another program while a run of each is in progress.
It establishes:
- that each run ends by itself and with success;
- that the next run of each is the new program;
- that a switch kills a run when its unit has no `restartIfChanged = false`.

### `observability-notify-line`

`observability-notify-line`, a medium test not yet measured, runs failing units in one systemd-nspawn container under `flake.modules.nixos.observability-notify`.
Its own sender writes each notice to a file.
It establishes:
- that the notice of a listed unit has the last line of the run that failed, and not of an earlier run;
- that a hook like the one that posts `RESOLVED` reaches the network from a unit with `RestrictAddressFamilies = "none"`, and not from one with `PrivateNetwork`;
- that a last line the list does not allow is left out, and no earlier line takes its place;
- that a unit that is not listed has no line;
- that two suppressed failures of a unit that stays down start one timer, which has one `FAILED` with the last line of the last failed run posted when the 15 minutes are over, and that the next start posts the `RESOLVED`;
- that a unit which was stopped while it waited for its automatic restart is not reported.

### `homepage-kept`

`homepage-kept`, a medium test not yet measured, runs the front page's server with magnetite's garbage collector and its cleanup of old links in one QEMU VM.
Run it after a change to `nixos/homepage.nix`, `system/harmonia-gc.nix` or `system/nix-cleanup-gcroots.nix`, or after an update of harmonia.
It establishes that `homepage-builds` keeps a build as its own user, also in the folder that root owned before, that it fails when the released build is not among the kept ones, that a failure and the next success are each reported once, and, after main's link has gone on to a newer build:
- that `nix-cleanup-gcroots` leaves the link of the released build, also when it is older than 30 days, and takes an old one of nixbot's;
- that `harmonia-gc` leaves the released build and deletes one that nothing links;
- that the released page is still served after the collection and after a restart.

It gives `harmonia-gc` stricter limits than magnetite's, under which only a link spares a build.

### `ntfy-restart`

`ntfy-restart`, a medium test not yet measured, runs ntfy in one systemd-nspawn container as `flake.modules.nixos.ntfy-server` configures it, with a token made in the test.
It publishes to `fleet-alerts`, kills ntfy with SIGKILL and publishes again once systemd has started it.
It establishes:
- that an anonymous subscriber then reads both messages, the first from ntfy's cache on disk;
- that ntfy refuses an anonymous message to `fleet-alerts` with 403.

It reaches ntfy on its loopback listener, so it establishes nothing about caddy, the mesh or delivery to a phone.

### `renovate-token`

`renovate-token`, a medium test not yet measured, runs the unit of `flake.modules.nixos.renovate` once on each of two machines, with a planted token and against a stand-in for GitHub (`renovate-token/github.py`), while another account reads every command line.
It establishes:
- that this account finds the token where Renovate hands it to Git in its own way;
- that it finds none for the unit as it is, though it sees that unit's Git commands;
- that both still clone, look a second repository up and push;
- that the request for the token names the served repositories and nothing else.

The stand-in gives out a planted token and checks no signature, so the test says nothing about the App's key, the installation, or what GitHub makes of the names.

### `web-reach`

`web-reach`, a medium test, runs three systemd-nspawn containers: nginx with `flake.modules.nixos.base-web-reach` and an invented mesh service beside an open one, a mesh member and a stranger.
It establishes that the member gets the service, and that the stranger gets the refusal:
- by every address of the server;
- at locations that answer or allow by themselves;
- for the right name sent on a connection opened for another name;
- with a forged `X-Forwarded-For`;
- on an open service's HTTP/2 connection.

The ACME challenge on port 80 stays open to the stranger, and a connection he sends on the public side with a source address from the mesh's range gets no answer.
Every location of `mq.`, `nixbot.`, `obs.` and `omni.scientistexperience.net`, taken from magnetite's configuration with a stub behind it, answers with the frame policy, and so do nginx's own error pages; two weakened copies of the configuration lose it.
A stub stands in for the services, so the test does not show how their pages behave with the policy.
The test also establishes that `web-reach-probe` tells the refusing service from the open one and finds a public record that names another server.
Asking as a visitor, the probe gets the sites that work, one of them over the mesh, and names the fault of each that does not: a refusal, status 502, an expired certificate, a name without an address, a name with another server's address, and another page with status 200.
Run it before merging a change to `nixos/web-reach.nix`, to `pkgs/by-name/web-reach-probe`, or to how nixpkgs renders nginx virtual hosts.
It stands a second VLAN in for the mesh, so it establishes nothing about tincr, real certificates, or how a Mac or a phone resolves the name.

### `gitea-mq-reach`

`gitea-mq-reach`, a medium test not yet measured, runs three systemd-nspawn containers: nginx with `flake.modules.nixos.base-web-reach` in front of the real gitea-mq as `flake.modules.nixos.gitea-mq` configures it, a mesh member and an outsider.
It establishes that:
- the outsider gets the refusal for every page and every other spelling of the webhook's path, without a connection to gitea-mq;
- the outsider's `POST /webhook/github` reaches gitea-mq, which answers 401 unless the signature is right;
- the member gets the page;
- `/metrics` answers at the loopback listener only.

The requests that must get the refusal also go to three weakened copies of it, and the test fails unless they get through there.
Run it before merging a change to `nixos/gitea-mq.nix` or `nixos/web-reach.nix`, or a new gitea-mq.
It reaches no GitHub, so it establishes nothing about real deliveries.

### `gitea-sign-in`

`gitea-sign-in`, a medium test not yet measured as a class, runs Gitea and Kanidm as `flake.modules.nixos.gitea` and `flake.modules.nixos.kanidm` configure them in one systemd-nspawn container, with a real browser.
It establishes that:
- a person reaches an account through Kanidm only after linking the two while signed in;
- the card on Kanidm's page of applications ends signed in to that account;
- a person outside `perses_users` is refused by Kanidm, and a member without a Gitea account gets none;
- a token and an SSH key made before the source was added go on working, also while Kanidm is down;
- a new client secret takes effect at a restart of both services;
- the secret is absent from every process's arguments and from the journal;
- the GitHub source can be deleted once no account is linked to it;
- a member of all groups sees exactly the expected cards, and a person outside them none;
- the Matrix logo is black on Kanidm's light page and white on its dark one;
- the client behind a link card gives only a code for its own address, after asking.

Run it before merging a change to `nixos/gitea.nix` or `nixos/kanidm.nix`, or a new Gitea or Kanidm.
The test signs in with the account's password instead of GitHub, and the container makes the secrets itself.
It therefore establishes nothing about GitHub, passkeys, public certificates or how the secrets reach the host.

### `totum-main`

`totum-main`, a medium test not yet measured, runs one machine with `flake.modules.nixos.totum-main` and two programs that stand in for totum.
What it establishes: the header of `modules/vm-tests/totum-main.nix`.
Run it before merging a change to `machines/nixos/magnetite/totum-main.nix`, `pkgs/by-name/chosen-build` or `nixos/start-up-system.nix`.

### `totum-stage`

`totum-stage`, a medium test not yet measured, runs three systemd-nspawn containers: `flake.modules.nixos.totum-stage` with a stand-in for totum, cinnabar's address and another member's.
What it establishes: the header of `modules/vm-tests/totum-stage.nix`.
Run it before merging a change to `machines/nixos/magnetite/totum-stage.nix`, `nixos/totum-copy.nix` or `lib/stages.nix`, which ironstar's stage uses too.

### `alert-rule-sql`

`alert-rule-sql`, a medium test, not yet measured, on Pyrite or Magnetite (`uid-range`), runs the telemetry store from `flake.modules.nixos.greptimedb` in one systemd-nspawn container with the devloop tables its rules read, and answers fleet-alert rules' SQL over fixture rows as the read-only `regulator` account.
What it establishes: the header of `modules/vm-tests/alert-rule-sql.nix`.
Run it before merging a change to any SQL alert rule, to `SecretValueEndsSoon` or `SecretValueEnded`, which it runs as PromQL over constants, or to the GreptimeDB package or its version.
It executes every SQL rule of the rule table, selected by its `language`.
It checks the answers of `CheckOutgrewItsClass`, `CheckHoldsUpTheRound`, `ChecksReadyToClassify`, `ConvergenceHeldOrWaiting`, `HandDeployUnfinished`, `ConvergenceWaitingForKey`, `ReleaseAwaited`, `DeployHeadUnverified`, `SshLoginWithUndeclaredKey`, `ConvergenceBehind` when its target has no stored build, `SshLoginRecordSilent`, `MergeQueueDeaf`, `CommitTitlesUnidiomatic`, `CommitTitleRecordSilent`, `IronstarSilent`, `IronstarFailing`, `IronstarStagingSilent` and through them totum's three; the other SQL rules' answers are checked by `devloop-ingest`, so run that too for a change to one of those.
Its script takes 9 to 14 s on Pyrite.

### `tuwunel-server-name-guard`

`tuwunel-server-name-guard`, a small test on Pyrite or Magnetite (`uid-range`), runs tuwunel with cinnabar's server name and state directory in one systemd-nspawn container, behind the guard unit `flake.modules.nixos.tuwunel-server-name-guard` that cinnabar imports.
What it establishes: the header of `modules/vm-tests/tuwunel-server-name-guard.nix`.
Its script ran 11.64 s on Pyrite on 2026-12-02, and 23.81 s in a QEMU VM on 2026-11-24.

### `perses-greptimedb`

`perses-greptimedb`, a medium test, runs in one systemd-nspawn container, with native login in place of Kanidm.
The times of its script:
- 22.17 s on Pyrite on 2026-12-02, with the change-flow expectation case and its mutants;
- 24.38 s the same day with the write refusals held to 405 after a 200 read of the same path, against 26.92 s for the run before;
- 23.96 s on 2026-12-23 with the fleet-convergence case and its mutants;
- 45.48 s and 52.09 s on Magnetite on 2026-12-28 with the case of two repositories;
- 75.31 s there the same day, while the host was busy.

The container holds the telemetry store with Magnetite's databases, devloop tables and store accounts, Perses from `flake.modules.nixos.perses`, and nginx with the module's vhost on plain HTTP.
What it establishes: the header of `modules/vm-tests/perses-greptimedb.nix`; the refusal of a request without a session is a 401.
It establishes nothing about Kanidm's refusal or admission, TLS and ACME, R2 storage, OOM behaviour, or what a chart renders.
Run it on Magnetite before merging any change to `modules/nixos/perses.nix`, its resources or `perses-bin`, and name its log in the pull request.

### `tincr-mesh-partition`

`tincr-mesh-partition`, a small test on Pyrite (`kvm`), runs four QEMU VMs on one VLAN and crashes both mesh resolvers.
What it establishes: the header of `modules/vm-tests/tincr-mesh-partition.nix`.
Its script ran 42.48 s on Pyrite on 2026-12-02.
`tincr-mesh-partition-no-mesh-hosts`, a medium test, runs the same script on peers without `mesh-hosts` and passes only when the last subtest finds no address, which it did after 58.07 s of script on 2026-12-02, its name lookups waiting out the crashed resolvers.

### `greptimedb-oom-order`

`greptimedb-oom-order`, a small test on Pyrite (`kvm`), runs one QEMU VM in which three equally growing consumers exhaust memory: behind the real `nix-eval-jobs` lock wrapper, inside `greptimedb.service`'s cgroup, and a collector stand-in.
Its script took 25.36 s on Pyrite on 2026-11-24, and 21.64 s on 2026-12-02 with the evaluator's `oom_score_adj` taken from `flake.lib.nixEvalLockOomScoreAdj`, against 21.58 s for the same day's run before.
What it establishes: the header of `modules/vm-tests/greptimedb-oom-order.nix`.
The collector's own unit is not the third consumer, because its `MemoryMax` of 512M makes a consumer inside its cgroup die to the cgroup's own OOM first.
The VM has no swap, unlike Magnetite's zram.

### `mglru-off`

`mglru-off`, a small test on Pyrite (`kvm`), runs two QEMU VMs.
It establishes that `flake.modules.nixos.mglru-off` turns MGLRU off at a start, and at a switch without a restart.
It also shows that MGLRU can be turned on again while the machine runs.
Its script ran 19.6 s on Pyrite on 2026-12-29.
Run it before merging a change to `nixos/mglru-off.nix` or a new kernel series for Magnetite.

### `tincr-mesh`

`tincr-mesh`, a medium test on Pyrite (`kvm`), runs the clan `tincr` service on seven QEMU VMs, two of its members behind separate NAT gateways.
What it establishes: the header of `modules/vm-tests/tincr-mesh.nix`.
Its script ran 47.85 s and 55.96 s on Pyrite on 2026-12-02, most of it the boot, and 267.74 and 269.94 s on 2026-11-18, before it asked tincd to retry once the gateways route.
`checks.x86_64-linux.tincr-invitation-hooks` runs the invitation hooks cinnabar installs and compares the address each grants with `flake.lib.mesh.addressOf`.

### `headscale`

`headscale`, a medium test on Pyrite (`kvm`), runs the clan `headscale` service on four QEMU VMs: cinnabar, pyrite, a client in the place of a phone, and a small ACME server.
It establishes that:
- headscale obtains its certificate on TCP 443 without `CAP_CHOWN`, and only 443 and UDP 3478 answer from outside;
- its user cannot read caddy's root key, and its unit cannot reach a loopback service or a mesh address;
- a machine that asks to join is no member, and a registration under the wrong name is undone;
- hosts find each other, and a port open on every interface of a host does not answer over the tailnet;
- a client cannot take the server's tag;
- a phone opens ntfy and Matrix by both names, directly and through the relay, and no other site or port of cinnabar;
- the same names open over the mesh;
- members stay members when headscale restarts and when cinnabar reboots, and what stood on cinnabar's loopback interface is still there;
- the runbook's commands close headscale, and neither a start nor a release opens it again;
- a policy that allows everything does not open a host, with iptables on cinnabar and nftables on pyrite;
- the daily certificate check tells an untrusted, a trusted and an expiring certificate apart.

It does not establish anything about Let's Encrypt, the public DNS record, a path through NAT, macOS and its `ShieldsUp`, a real phone, or tincr beside it.
Its script ran 141.79 s on Pyrite on 2026-12-30.
Run it before merging a change to `clan/services/headscale/`, and before a release that brings a new headscale or tailscale.
