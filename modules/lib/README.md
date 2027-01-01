# Registries and shared functions

This folder has the lists of machines, accounts and services that everything else is computed from, and the functions that several modules share.
Here stands how to use the registry of hosts, and how to run the evaluators that `nix-eval-jobs-host.nix` chooses.
Paths in this file are relative to `modules/`.

## Host registry

Each fleet member is one typed record, `flake.fleet.hosts.<name>` (`lib/hosts.nix`); `flake.lib.hosts` is its read-only alias.
A record declares `system` (null for a phone), endpoints, public addresses, deploy user, services, memory, `nixClassic`, `machineCheck`, `stateVersion`, the tincr key exchange `meshCrypto` (default `flake.lib.mesh.crypto`, and `"default"` on a phone, where `"pq"` fails evaluation; `clan/services/tincr/README.md`), and inventory `tags` and `description`.
A Mac's record may also carry `sshClientVersion`, the version `/usr/bin/ssh -V` printed on that Mac (default null; a NixOS host leaves it null and its homes read the packaged openssh's version).
A home renders the post-quantum `KexAlgorithms` (`home/core/ssh.nix`) only when its host's client is 9.9 or later, since an older ssh refuses every connection on reading those names, and `checks.x86_64-linux.ssh-pq-kex` tests that judge.
To turn it on for a newly measured Mac, set `sshClientVersion` in its record to what `/usr/bin/ssh -V` prints there, for example `"10.5p1"`.
Derived from it: `class`, `fqdn`, `address`, `targetHost`, `memoryGiB`, `enrolled` (its clan machine key is committed), `cloud` (from `flake.lib.cloudMachines`) and `primaryUser`.

Every NixOS and darwin host has a machine check, `checks.<system>.nixos-<host>` or `darwin-<host>` (`checks/machines.nix`), which judges every fleet obligation and the host's assertions.
`machineCheck` says what it does with the toplevel: `"build"` (the default) builds it, and `"evaluate"` builds only a text file of its drvPath, as `checks/vm-test-evaluates.nix` does for a runtime test.
`"evaluate"` fails evaluation, naming the host, on a host with no cloud server or whose `cloud.enabled` is true, because a deploy target's toplevel must have been built in CI; scheelite is the one host it is set on.

A record, or a directory under `machines/`, does not mean that the machine is there.
A cloud host exists only while its `cloud.enabled` is true, `blackphos` is a reserved name, and a Mac may be asleep.
Find out before you count on reaching a host or run something on it.

Generated from the registry:
- `flake.lib.machineSystems`;
- the inventory's machines with their tags, description, `machineClass` and NixOS `deploy.targetHost`;
- `flake.clan.machines` with its `nixpkgs.hostPlatform`;
- the collector rows' `platform`;
- the NixOS names of `flake.lib.hostKeys`;
- the private network's peers and every member's address and names.

A service takes its hosts from the registry, from the relations in `lib/host-users.nix`, or from the member list of its clan service role.
Do not write a second list of machines for a new service.
Every other host list is derived from the registry, written by hand and checked against it, or left as written; the host-onboarding guide lists them by treatment.
`checks.x86_64-linux.host-list-keys` checks the hand-written cloud table, observability table and ssh logins (`flake.lib.sshLogins`) against the registry.
A cloud row's `serverType` (Hetzner) or `machineType` (GCP) and a record's `stateVersion` have no default.

A Hetzner host's boot loader follows its server type (`nixos/hetzner-cloud.nix`); the `hetznerBootLoader` fleet obligation fails a host that overrides it.
`flake.lib.mkUserContent` and `flake.lib.mkUserInstance` (`home/users/lib.nix`) build the users' content and clan user instances.
`flake.lib.inventoryMembers` (`lib/inventory-members.nix`) gives a service role's members, by clan's own rule over the declared inventory.

### Accounts and workers on a host

People's accounts on a host are declared once, as `flake.fleet.hosts.<name>.users.<account>` (`lib/host-users.nix`).
A record says:
- whether the account is the host's primary person or nix-darwin's admin;
- its darwin uid;
- whether its age key is bridged (NixOS);
- whether its home holds a graph store client token (`omnigraphClient`);
- whether it owns the host's API key for the web app totum (`totumKey`, at most one attachment per host);
- the Zen profile directory it opts into (`zenBrowser.profilePath`, allowed only on a host tagged `workstation`);
- the serial of the root key's YubiKey that lives at the host and is used from the account (`rootKey.serial`, allowed only on a host tagged `workstation`, on at most one attachment per host and once per serial in the fleet);
- the pair's extra home modules and overrides.

Generated from these records:
- the clan user instances' machine lists (`flake.lib.hostsOfAccount`) and `primaryUser`;
- the omnigraph-access client role, from the attachments marked `omnigraphClient`;
- a host's secret `totum-key` and the configuration that names it, from the mark `totumKey` (`system/totum-key.nix`);
- the smart-card daemon on a NixOS host with a `rootKey` attachment (`nixos/root-key.nix`);
- in the home of the account with a `rootKey`, that YubiKey's public stub, committed as `home/security/root-key/<serial>.txt`, linked by `home.file` at the root identity file `with-root-key` reads; the home assertion and `checks.x86_64-linux.root-key-stub` decode the serial from the stub and fail when it is not `rootKey.serial`;
- through `flake.modules.{nixos,darwin}.home-manager-integration` (`system/home-manager-integration.nix`), each attached account's home, the `hm-sops-bridge` users, `system.primaryUser` and the darwin uids;
- the home parts an attachment's fields select, from `flake.attachmentFieldParts` (`system/home-manager-integration.nix`), a table keyed by field name that each feature fills beside its own modules, as `home/zen-browser/default.nix` does for `zenBrowser`, so the integration names no feature;
- the standalone home checks of `checks/home.nix`.

A host gains a person's account by adding an attachment, never by writing `home-manager.users` or `hm-sops-bridge.users` in its body.
Omnigent worker accounts are a separate relation, `flake.fleet.workers.<owner>` (`lib/fleet-workers.nix`), whose records carry each account's uid on a NixOS host; it generates the omnigent inventory's host roles, each NixOS host's worker accounts and groups, `flake.lib.workerAccountsOn` and the fleet deployer's requesters.

A test account is an account on a Mac that belongs to no person and is used by hand to try a home configuration or an application from a fresh start: `flake.fleet.hosts.<name>.testAccounts.<account>` (`lib/test-accounts.nix`), never also an attachment.
`darwin/test-accounts.nix`, imported by `darwin-workstation`, declares the account to nix-darwin, adds its uid to the integration's activation-time comparison, removes it from `admin` at every activation and warns while it holds a SecureToken.
The file's `testAccounts` fleet obligation fails a Mac on which the account shares its uid, is under the integration, keeps an administrator's or Nix's trust, or has a Dock application the Mac does not install.
The account's home is its standalone `homeConfigurations."<account>@<system>"`, which only the account's own activation writes; `test-account-shell` starts its shell without the Mac's shell contributions and reports the rest (`flake.lib.testAccountConfounders`), and `test-account-reset` empties one application's state (`flake.testAccountAppResets`) or the whole home while the account is logged out.

## Evaluators

A host's memory alone decides its many-attribute evaluator.
`flake.fleet.hosts.<name>.memoryGiB` (`lib/hosts.nix`) is required for every member that runs Nix, `"unknown"` where nobody has read it; a cloud host's follows its machine type through `flake.lib.cloudMachineMemoryGiB` (`lib/cloud-machines.nix`).
`flake.lib.nixEvalJobsBoundRules` (`lib/nix-eval-jobs-host.nix`) turns it into a bound: the first rule for the host's platform that its memory reaches.

A host with a bound gets iets as `nix-eval-jobs`, capped at the bound's workers and, on Linux, its per-worker `--max-memory-size`.
The bound is the default when the caller gives none and the ceiling when it asks for more.
Stock stays beside it as `nix-eval-jobs-stock`; a host without a bound keeps stock as `nix-eval-jobs` and nothing else.
A host's PATH changes only when that host is deployed, so a server can still have stock as `nix-eval-jobs` after the change reached `main`.
`command -v nix-eval-jobs-stock` succeeds only where `nix-eval-jobs` is iets, which is also how the recipes decide: `just check-ifd` and the local lane of `just check-fast` print `evaluating ... with iets` or `with stock`, while the remote lane prints only `with its nix-eval-jobs`, so run the same `command -v` over ssh to learn what a remote has.

On darwin, `darwin/nix-eval-jobs.nix` installs both names at system level.
Homes install whatever their host chose (`home/development/nix-tools.nix`), so the user profile never shadows it; a standalone home gets stock.

| host | memory | evaluator | bound | lock |
|---|---|---|---|---|
| magnetite | 32 GiB | iets | 3 workers x 3072 MiB | yes |
| galena, scheelite | 32, 30 GiB (declared, not provisioned) | iets | 3 x 3072 | yes |
| pyrite | 16 GiB | iets | 1 worker x 2048 MiB | yes |
| cinnabar, electrum | 16 GiB (declared) | iets | 1 x 2048 | yes, new on cinnabar |
| stibnite | 64 GiB | iets | 3 workers | none on darwin |
| argentum, rosegold | 8 GiB | iets | 1 worker | none on darwin |
| blackphos | unknown (reserved name, no machine) | stock | | none |

### Running a large evaluation, and stopping a process

Every NixOS host imports `nixos/nix-eval-lock.nix`, enabled wherever iets is (an assertion), and both names, `nix-eval-jobs` and `nix-eval-jobs-stock`, are lock-wrapped, because iets fails a whole evaluation when the OOM killer takes one worker.
So a run there, or a remote run on such a host, may print `nix-eval-jobs: waiting for the host evaluation lock held by ...` every 30 seconds while nixbot or another user evaluates.
That is queueing, not a hang, and a second evaluation started beside it only queues too.

On a NixOS host, run a many-attribute evaluation (a check set or a host set) only through these two names as PATH resolves them, as `just check-fast` does, or through `just nix eval-identity`, which builds the same locked packages from a commit's host configuration.
Never call an evaluator there by its store path or build one from a flake: it takes no lock and runs beside nixbot's evaluation.
On magnetite a many-attribute evaluation needs 14 to 18 GiB of the host's 30 GiB, so two at once do not fit: on 2026-11-27 one called by its store path ran beside nixbot's and the host reset.

The Macs have no evaluation lock, and several agents run at once on them, so their evaluations add up: before starting a many-attribute evaluation on a Mac, check `pgrep -fl '(^|/)(nix-eval-jobs(-stock)?|iets)( |$)'` and wait for a running one rather than start a second.
The command is for looking only.
Never stop a process by name or pattern; end only one that you started yourself, by its pid, and never an evaluation that somebody else started.
A written repair step that stops by name, as in the page on [fleet observability](../../packages/docs/src/content/docs/development/operations/fleet-observability.md), is a person's to run.
The pattern is anchored to the program name because `pgrep -f` matches a regular expression against whole command lines, and a bare `iets` matches `vanixiets` in the command line of every agent session started in this repository.

### Time and memory measurements

Measured on 2026-11-23 at trunk `b9889f23` with nixbot's arguments, through each host's lock, as cgroup `memory.peak`:

| host | scope | stock | iets |
|---|---|---|---|
| magnetite | `checks.x86_64-linux` (226 attributes), 5 x 3072 | 121-131 s | 41-43 s |
| magnetite | the two-system set (338 attributes) | 198 s | 69 s |
| pyrite | `checks.x86_64-linux` | 424-738 s, 4.0-4.6 GiB, at the remote lane's 2 x 2048 | 85-94 s, 5.1-5.5 GiB, at 2 x 2048; 140 s, 3.2 GiB, at 1 x 2048 |
| pyrite | the two-system set (338 attributes) | 759 s, 4.0 GiB | 172 s, 2.7 GiB, at 1 x 2048; 119 s, 4.5 GiB, at 2 x 2048 |
| argentum (8 GiB) | `checks.aarch64-darwin` | 68-74 s, 12.6 GiB, at 4 workers | 15.6 s, 4.8 GiB, at 1 worker |
| argentum | both systems | 232-354 s, 14.4 GiB | 62-111 s, 12.8 GiB footprint, 5.3 GiB of swap, at 1 worker |

On magnetite both evaluators peak at 10.1 GiB, the `user.slice` `MemoryHigh` (`nixos/magnetite-user-slice-guard.nix`), so user evaluations there are throttled rather than bounded by the evaluator.
nixbot's unit is not a user evaluation, and it builds while it evaluates.
At 5 x 3072 its evaluation held 13.6 GiB, and a large round of builds beside it pushed 8 GiB of the host's memory into swap; 3 workers hold at most about 9 GiB and the attributes in flight.
Its 20 GiB `MemoryHigh` (`nixos/nixbot.nix`) is only the backstop.

On pyrite one worker keeps iets below what the stock lane already takes.
That is all a 16 GiB host with a desktop, QEMU tests and, on cinnabar, ntfy, DNS and Caddy is assumed to spare.
On argentum two iets workers exceeded the swap guard on both systems.
On Linux iets' `--max-memory-size` does restart workers: at 256 MiB magnetite's run used 97 worker processes for 5 workers, against 5 at 3072, and peaked 2 GiB lower; on macOS it is inert.
Every iets run gave the same drvPath, system, outputs and error status as stock on every attribute.

#### Planning and recording an evaluation

Plan memory from these peaks, measured on 2026-11-23 with nixbot's arguments:
- on argentum (8 GiB) at 1 worker, `checks.aarch64-darwin` reached a 4.8 GiB footprint and both systems 12.8 GiB with 5.3 GiB in swap;
- on stibnite (64 GiB) at 5 workers, the same two evaluations reached 10.2-10.5 GiB and 17.1 GiB, with 2.2-3.8 GiB per worker;
- on magnetite, user evaluations stop at the 10.1 GiB `MemoryHigh` of `user.slice` and are throttled there.

An evaluation-cost number is evidence only with its conditions.
So every one you record or compare names the evaluator (iets or stock, and its version or input revision), the host, the worker count and memory limit, the attribute scope, and whether another evaluation was running at the time.
Numbers from different evaluators are not comparable: the worker sizing table in `preferences-nix-ci-cd-integration` and the per-check figures in `preferences-nix-checks-architecture` were measured with stock, and iets evaluated the same check sets 3 to 5 times faster on 2026-11-23.
Evaluation-cost measurements are not made on magnetite, which runs CI, the binary cache, telemetry and OmniGraph, but on a host whose bound leaves headroom for them, inside a memory-limited scope.
`preferences-nix-checks-architecture` `references/evaluation-cost.md` holds the protocol.

### How iets differs from stock Nix

`nix-eval-jobs-stock` is the escape hatch for these, and for nothing else, each refused with exit 1:
- `--help` ("error: unknown flag '--help'");
- a root flake that is not local, such as `github:` or another fetched root;
- `--override-input` and `--override-flake` ("… is not supported by iets: iets evaluates locked flakes only …");
- `--repair`.

It builds import-from-derivation as stock does.
The gate refuses it, because nixbot's unit sets `allow-import-from-derivation = false`, and `just check-ifd` refuses it locally in the same way.
This repository forbids it anyway (`preferences-nix-development` §No import-from-derivation), so remove it rather than switch evaluator.
When one of its workers is killed, by the OOM killer for instance, the whole evaluation fails rather than that worker being replaced.
`--max-memory-size` restarts its workers on Linux and does nothing on macOS, and iets has no garbage collector, so a worker on a Mac grows with everything it evaluates and only the worker count bounds memory.

nixbot's arguments and nix-fast-build's are all accepted: `--gc-roots-dir`, `--force-recurse`, `--max-memory-size`, `--workers`, `--option`, `--flake`, `--check-cache-status`, and `--impure`, `--select` or `--reference-lock-file` when asked.
nix-fast-build passes `--override-input` only when given its own, which no recipe does.
nixbot keeps its own evaluator, `config.services.nixEvalLock.wrap config.vanixiets.nixbot.ietsEvaluator` (`nixos/nixbot.nix`), unbounded by the host table and unchanged in derivation.

### Recipes, and checking that iets agrees with stock

`just check-fast` evaluates with the evaluating host's `nix-eval-jobs`.
Locally it passes it as `--nix-eval-jobs`, because nix-fast-build puts stock first on its own PATH; remotely it relies on the remote's PATH, because nix-fast-build ignores `--nix-eval-jobs` on `--remote`.
`just check-ifd` runs `nix-eval-jobs` from PATH; both print which evaluator ran.

`apps/nix-eval-jobs-identity` (`just nix eval-identity [systems] [rev] [workers] [evaluators]`) is the drvPath-identity oracle, run behind the lock where there is one.
Over `checks.<system>` of one commit, it fails unless the host's `nix-eval-jobs-stock` and `nix-eval-jobs` agree on every attribute's drvPath, system and outputs.
By default it builds both from the commit's host configuration (`vanixiets.nixEvalJobs` on darwin, `services.nixEvalLock` on NixOS, lock-wrapped) with stock Nix.
`evaluators=path` (`--evaluators path`) runs the deployed names instead.

It needs a host with iets and queues on the lock where there is one.
The run prints the evaluator store paths and the pinned iets revision.
Run it on any change to how a host chooses, bounds, locks or wraps its evaluator, and name the result in the change description.
The rule for deploying a host after an `iets` bump is in §Validating a lock bump.

`just drv-diff <before> <after> [allow]` (`apps/drv-diff`) judges a change across commits: with the evaluator fixed, it diffs the drvPath of every host toplevel, home `activationPackage`, `checks.<system>` and `vmTests.<system>` against the change's declared differences.
Run it when one of these is true, and state the reason first:
- the diff does not show which configurations the change reaches (a widely imported `lib` or module, a module moved between aggregates, a change to how hosts or homes are composed);
- a refactor claims to change no derivation.

For a lock bump, the run needs a specific reason found in the bump's source diff.
For any change without such a reason, a lock bump or not, the evidence is the change's own checks and the drvPaths of the hosts and homes it touches, at both commits.
Take those drvPaths with `nix-stock eval --raw`, typed by hand because the recipe narrows only by system.
A system in its `systems` that the flake publishes no checks for at a commit, as aarch64-linux, is dumped there as an empty map, so `systems="x86_64-linux aarch64-darwin aarch64-linux"` still runs; the flake publishes `checks` only for `flake.lib.gatedSystems` (`systems.nix`).

A host running the fleet-alert evaluator (magnetite) renders `flake.lib.checkSizes` into `CheckOutgrewItsClass` and `ChecksReadyToClassify`, so adding or re-classing a check changes its toplevel.
The table reaches the toplevel only through `services.fleet-alert.evaluator.checkSizes`.
drv-diff evaluates such a host's after toplevel with the before commit's table.
When the drvPath from that evaluation equals the before drvPath, drv-diff lists the host, and its `nixos-<host>` check, as "explained by the size table", with no allow-list entry.
Any other difference, or a failed evaluation, stays undeclared (`nix run .#drv-diff -- --help`, "Size table").
The evaluation with the before commit's table, 13 to 15 s for magnetite on stibnite, runs only for a host whose toplevel differs, so a run in which no host differs pays nothing for it.
`checks.x86_64-linux.fleet-alert` renders the same table and is declared in the change's allow-list as before, as is a re-classed or added check's own difference.

### Validating a lock bump

A lock bump, of `iets`, `nixpkgs` or any other flake input, is validated in proportion to what it changes, so its source diff is read before anyone chooses validation beyond nixbot's checks for it, and before any expensive run.
A bump that nixbot built green needs no reading before it merges, and the updaters switch auto-merge on for theirs.
The exceptions, which `gh-queue-open-prs` must not be used to enqueue in bulk, are in `packages/docs/src/content/docs/about/contributing/ci-cd-setup.md` §Which updates merge automatically.
For `iets`, the reading required below before the first deploy or home activation that carries the new iets still applies.

The source diff runs between the old and the new revision `flake.lock` locks for the input, read in the input's copy under `$(ghq root)`: `ghq-sync <url>` acquires a missing copy and `ghq-sync --hydrate <rev>` fetches each revision's contents (the `dependency-source-acquisition` skill).
Whoever validates the bump posts the reading as a comment on the bump's pull request: the two revisions, what changed, and the checks that change calls for.
An expensive run, `just nix eval-identity` or the whole-fleet derivation comparison `just drv-diff`, needs a specific reason found in that diff and is never scheduled blind.
A `nixpkgs` bump that nixbot built green needs no `just drv-diff` unless its diff gives a specific reason.

On a Mac, `just nix would-build` lists what a bump would really build, longest first, before anything is built.
Each row gives the time of the last build and why no cache has the package: it is ours, we change it, it comes from another input, or Hydra failed on it or has not built it.
Scripts, unpackings and downloads are only counted, in the last line.
`--rev <commit>` takes a commit instead of the working copy, and `--no-hydra` asks Hydra nothing.
The rule that tells a build from an unpacking is in `pkgs/by-name/would-build/README.md`.

A bump whose diff calls for no further check deploys like any other change, and a host that misbehaves after it rolls back to its previous generation.

A package of nixpkgs that has already failed on Hydra most likely fails here too.
Read its result before the first build of a `nixpkgs` bump, at `https://hydra.nixos.org/job/nixpkgs/trunk/<attribute>.<system>`.
Check its date too: a result from before the change that matters, such as a new compiler, says nothing about the bump.
"Failed" means that the package's own build breaks: repair it, or take the repair from upstream, in a commit before the one that changes the lock.
"Dependency failed" means that Hydra did not try the package, because something it needs failed: repair that one instead.
In neither case does waiting for the cache help.

A bump of the `iets` flake input is merged on nixbot's checks like any other input.
nixbot evaluates a pull request with the iets in magnetite's deployed configuration, not the one the pull request brings, so the merge changes no host's evaluator.
The new iets starts evaluating by three routes:
1. a host's `nix-eval-jobs` at that host's deploy;
2. the primary user's `nix` at a home activation on a host where classic mode is on;
3. `nix` inside this repository's dev shell, on such a host, at the first entry on a commit that has the bump.

Before the first two, read the `iets` source diff between the old and the new revision `flake.lock` locks for it, as every lock bump requires.
`just nix eval-identity` passes at the bump's commit before either route when that diff touches what decides a derivation: evaluation semantics, primops, derivation construction, hashing, store-path computation, or the lock and fetcher logic that decides a source's hash.
A diff that touches none of these needs no run, and the bump deploys like any other input.
Enforcement of restrict-eval or allowed-uris counts as touching none of them, because its fault is a loud `forbidden` error rather than a different derivation, and so do credential handling, tests and documentation.
Whoever validates the bump posts the reading as a comment on the bump's pull request (branch `update-iets`), merged or not: the two revisions, the paths that changed, whether any decides a derivation, and the `just nix eval-identity` result when one ran.
The third route has no gate: between the merge and that reading, `nix` in the dev shell on such a host is an iets no one has judged.
That iets can affect drvPaths computed there and never what a host runs, since every deploy path evaluates with stock Nix.
A difference the oracle finds is a finding: report the attribute and both drvPaths on the bump's pull request, and do not pin, exclude or rewrite anything to make the two agree.

A version held back from the one nixpkgs or an input brings carries a comment at its place that starts with `Held back:` and gives:
- the reason, as what was seen to fail;
- the question still open;
- the next step and, where there is one, the Linear issue or OpenSpec change that carries it.

Every nixpkgs update looks at all of them again, found with `git grep -nI 'Held back:'`.
A hold whose question is answered goes, and one that stays gets its reason checked against the new version.
Renovate's holds are not under that search: they stand in `.github/renovate.json`, as `allowedVersions` and `dependencyDashboardApproval`.

### Checks

Every machine check (`checks.<system>.nixos-<host>`, `darwin-<host>`) judges its host's evaluators with `flake.lib.nixEvalJobsObligations`:
- its bound is the table's;
- its system PATH holds iets at that bound, and `nix-eval-jobs-stock` exactly where there is one;
- the lock is enabled where iets is;
- no home installs another evaluator;
- nixbot evaluates with lock-wrapped iets at the host's bound and names it in its records.

The lock module's own assertion rejects any unwrapped evaluator on a profile or service PATH.
`checks.x86_64-linux.nix-eval-jobs-iets` holds what does not depend on a host:
- the rules (a Linux bound without a memory limit fails it);
- the lock's judgement (an unlocked iets on nixbot's PATH, or an unlocked stock alias, fails it);
- the per-host judgement over a magnetite fixture and its mutants;
- the bounded wrapper run against a stub.

### iets as `nix` for an opted-in user

For the primary user of a host with `flake.lib.hosts.<name>.nixClassic` (`lib/hosts.nix`; stibnite only, as a trial), `home/development/nix-classic.nix` makes `nix` iets' classic mode on the user PATH and in this repository's default dev shell.

#### Checking whether iets is active

`nix-stock` beside it is always the real Nix, and only the `nix` name changes: `nix-build`, `nix-instantiate`, `nix-shell` and the rest stay the real Nix's own.
It is in effect when `command -v nix-stock` succeeds and `~/.config/nix-classic/enabled` exists; the dev shell carries the wrapper on every host but evaluates with Nix unless that marker exists and the caller is not root.
Root, every other user and every other host get stock Nix, and a shell or agent started before the host's activation keeps its old PATH until restarted.

#### What evaluates in iets

`nix eval`, `nix build`, `nix develop` and `nix derivation show` evaluate in iets, which on stibnite on 2026-11-23 evaluated a cold host toplevel 5.8-7.6 times faster than stock at about the same peak memory, roughly 2.4 GiB per toplevel.
Anything classic does not implement, including `nix flake check`, `show`, `lock` and `metadata`, `nix run`, `nix shell`, `nix profile`, `--json`, `--apply`, `--dry-run`, `--profile`, `--override-input` and `--version`, prints `iets: falling back to nix: <reason>` and re-runs the real Nix with the same arguments and environment.
That line is not an error and its result is stock Nix's: do not retry the command or reshape it to avoid the fallback.
A call iets evaluates itself prints `setting 'accept-flake-config' is ignored`, which is also harmless, because this flake's `nixConfig` carries only substituters and keys.

The wrapper is `flake.lib.nixClassic` over `flake.lib.fleetNix`, the value the hosts' `nix.package` and the dev shell also take.
For root, or without the marker, it execs the fleet's Nix with the same arguments and environment, so CI, the cloud sandbox and other users see no change.
Classic evaluates only with `plugin-files` emptied, which the wrapper does for iets alone.
A fallback and `nix-stock` run the real Nix with its own configuration, grpc dispatcher plugin included, and builds go through the daemon to the remote builders as before.

What a host, a cluster or a gate consumes is still evaluated by stock Nix:
- nh (the `.#darwin`, `.#os` and `.#home` apps behind `just activate` and `just host darwin`, `os` and `home`, and the dev shell) and nixidy (`packages.nixidy`, the `nixidy-*` apps) are `flake.lib.withFleetNix`, with the fleet's Nix first on their PATH;
- `just agents skills-index` calls `{{nix_stock}}`, and the `.#k3d-full` app behind `just k3d up` and `just k3d down` carries `pkgs.nix`;
- `darwin-rebuild` sets its own PATH, `clan` prepends its own Nix, `nix-fast-build` its stock evaluator's, the bootstrap and cloud-sandbox apps carry `pkgs.nix`, and `nix run` always falls back.

`checks.x86_64-linux.deploy-stock-nix` asserts the first two against the wrapper, and that every home's nix-direnv is `flake.lib.nixDirenv`, which calls the fleet's Nix by absolute path.
Through classic, each nix-direnv call's `--no-warn-dirty` would reach the real Nix with one notice per call, about 95 lines per dev shell rebuild here.
iets prints that notice unconditionally (`log::line`, no quiet setting), so a caller that only ever falls back is pinned rather than its notices hidden.

`just nix eval-identity` also runs `apps/nix-classic-identity`, which fails unless stock Nix and classic agree on the drvPaths and whole `.drv` closures of every host system, every home activation package and the default dev shell.
Upstream's open numtide/iets#359 lists evaluation differences; where iets fails and Nix succeeds, the oracle would report it.
Where iets succeeds and Nix fails, the constructs are unused by this repository's modules and out of the wrapper's reach, since it takes over `nix` only.
They are `${''…''}` names in `rec`, `<nix/derivation.nix>`, `__json`, `fetchClosure` and `nix-instantiate`'s walk.
So for configurations stock Nix evaluates without error, none changes a result.
That oracle is part of the run §Validating a lock bump requires before a host is deployed or a home activated with an `iets` bump whose diff touches what decides a derivation.
A difference the oracle finds is a finding to report, as for the `nix-eval-jobs` oracle.
That evaluation of every host system took about 13 minutes on stibnite on 2026-11-23.

#### Common pitfalls

`nix eval` and `nix derivation show` in iets compute a derivation's path without writing its `.drv` file to the store, whereas stock Nix writes it unless given `--read-only`.
So the path `nix eval --raw <attr>.drvPath` prints is not valid for a later store operation such as `nix build '<drv>^*'` (with or without `--eval-store auto --store ssh-ng://…`), `nix-store --realise` or `nix copy --derivation`, all of which fail with `path '<drv>' is not valid` or `failed to obtain derivation`.
Take a drvPath you will hand to such a command from `nix-stock eval --raw <attr>.drvPath`, or from `nix path-info --derivation <installable>`, which always runs stock; `nix build` in iets does write the `.drv` files of what it builds.

Every entry point that produces what a host runs already evaluates with stock Nix internally: nh in the `.#darwin`, `.#os` and `.#home` apps behind `just activate*` and in the dev shell is wrapped by `flake.lib.withFleetNix`, which `checks.x86_64-linux.deploy-stock-nix` asserts; and `darwin-rebuild`, `clan` and `nix-fast-build` (`just check-fast`) put their own Nix first.
Do not add `nix-stock` to those recipes, and do not bypass them with a hand-rolled `nix build` of a configuration followed by activation, which would evaluate with iets what then runs on a host.

Use `nix-stock` yourself in three cases:

- When you produce anything a host, cluster, cloud account or release will consume outside the recipes above, such as a store path to copy to a machine, a rendered manifest, or a release artifact.
- When a result disagrees with CI or a path CI built is unexpectedly missing from the binary cache. A different drvPath misses the cache, so an unexpected local rebuild of something CI already built is a possible evaluator divergence: compare `nix eval --raw <attr>.drvPath` with `nix-stock eval --raw <attr>.drvPath` and report both paths rather than working around the rebuild.
- When you measure evaluation cost for comparison with earlier numbers, all of which were measured with stock Nix.

#### Configuration

`rm ~/.config/nix-classic/enabled` turns classic off at once for every shell and agent of that user until the next home activation, and `IETS_NIX_FALLBACK=always` turns it off for one environment; removing the host from `nixClassic` turns it off permanently.
Flipping either switch changes what every other agent on the host runs, so never do it silently: say in your report that you did it and why.
iets' tracing cache is off by default (`IETS_CACHE=1` turns it on for one run), because a cache hit is only as right as iets' record of the files an evaluation read.
Without the cache, every call is still a full evaluation at the speed above.
With it, a gap in iets' record would return a stale result without any sign.
Do not set `IETS_CACHE` in a shell profile, recipe or environment file to make repeated calls faster.
