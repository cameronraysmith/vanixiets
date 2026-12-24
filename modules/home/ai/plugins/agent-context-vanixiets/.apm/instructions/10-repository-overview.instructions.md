---
description: vanixiets repository overview — what it manages, its layout, and its build/check/test entry points.
---

## Repository overview

vanixiets manages nix-darwin workstations, a bare-metal NixOS laptop, and NixOS cloud servers with [clan](https://clan.lol).
Clan handles multi-machine provisioning and declarative configuration across nix-darwin, NixOS, and home-manager, with sops-nix for secrets and ZeroTier for the private mesh network.
The flake is a flake-parts and import-tree flake in the dendritic pattern ([mightyiam/dendritic](https://github.com/mightyiam/dendritic)), so every module under `modules/` is discovered from the filesystem rather than listed in an explicit import set; adding a file is how a module is registered.
Hosts are composed from named aspects over typed entity registries and relation records, terms borrowed from [denful/den](https://github.com/denful/den), which this repository does not use; `modules/README.md` maps where each kind of module lives and where an addition goes.

The repository also publishes an [apm](https://github.com/microsoft/apm) marketplace of agent-skill plugins, which is independent of the Nix configurations and installable on its own.

## Repository layout

`machines/` holds one directory per NixOS machine.
`modules/` holds the flake-parts modules import-tree discovers, subdivided by concern: `clan/` for inventory and clan services, `darwin/` and `nixos/` for per-platform system configuration, `home/` for home-manager, `terranix/` for cloud resource declarations, `checks/` for flake checks, and `containers/`, `kubernetes.nix`, and `nixidy.nix` for the container and Kubernetes layers.
Every first-party derivation is a package in `pkgs/by-name/`, several of which override versions supplied by flake inputs; modules define the apps, checks and configuration that consume packages and never a derivation of their own (`modules/README.md`, "Where an addition goes").
`pkgs/disabled/` holds derivations parked out of the build, including the beads issue-tracker family, which this repository no longer uses.
`lib/`, `scripts/`, `secrets/`, `sops/`, `vars/`, and `terraform/` hold shared helpers, operational scripts, encrypted material, and generated Terraform state respectively.

Documentation lives in two places.
`packages/docs/` is an Astro Starlight site published from this repository, and architecture decision records live under `packages/docs/src/content/docs/development/architecture/adrs/`.
`docs/` holds the working notes and reference material that feed it, including `docs/notes/development/kubernetes/` for the Kubernetes platform design and its own ADR series.

`openspec/` holds change proposals and their specs; `openspec/changes/archive/` is deliberately tracked, which is why the `archive/` ignore rule in `.gitignore` is anchored to the repository root.

## Building, checking, and testing

`just` is the task entry point; `just help` lists the recipes.

`just nix check` runs `nix flake check` over everything.
`just check-fast` runs the same check set through `nix-fast-build` and is the normal local loop; its positional parameters are `nom push system remote`, and a non-native `system` evaluates and builds on `remote`, `magnetite` by default or `pyrite`, e.g. `just check-fast auto off x86_64-linux`.
Either way it evaluates with the evaluating host's own `nix-eval-jobs`, iets or stock by that host's memory class (see §Evaluators).
On the NixOS hosts both evaluator names take a host-wide evaluation lock, so a remote run may print `nix-eval-jobs: waiting for the host evaluation lock held by ...` every 30 seconds while nixbot or another user evaluates; that is queueing, not a hang.
`just nix check-quick` builds a named subset of checks directly for fast feedback.
`just lint` runs the `prek` hook set, which is treefmt, a staged-diff gitleaks scan and the comment gate; the hooks are declared in `modules/formatting.nix` rather than in a `.pre-commit-config.yaml`.

Individual checks are addressable, so the narrowest useful selection is usually a direct build of the one that covers the change, for example `nix build .#checks.<system>.gitleaks`.
`checks.gitleaks` scans the whole flake source tree with `gitleaks detect --no-git`, so it covers any newly committed file, not only staged diffs.
Check definitions live under `modules/checks/`.
Many, particularly those built through `mkStructuralCheck` in `validation.nix`, carry a `passthru.meta.description` naming what they validate, but this is not universal — files such as `package-tests.nix`, `aeneas-toolchain.nix`, and `home.nix` define checks without that field, so consult the file directly rather than assuming the annotation is present.

A check is not free once written: nixbot evaluates every check attribute on every system on every pull request, whether or not the derivation is cached, so evaluation rather than building is this repository's binding CI cost.
Two invariants carry most of that cost, one on the static data a check's attribute names may derive from and one on the single system an identical check belongs to; the `preferences-nix-checks-architecture` skill states them in §Key-set strictness and §System gating.
Before adding, removing, or restructuring a check, read the `preferences-nix-checks-architecture` skill, whose `references/evaluation-cost.md` carries the measurement protocol and the derivation-path oracle that any evaluation refactor must pass, and whose `references/check-vacuity.md` carries the patterns that decide whether a proposed check can fail at all.

A lock bump, of `iets`, `nixpkgs` or any other flake input, is validated in proportion to what it changes, so its source diff is read before anyone chooses validation beyond nixbot's checks for it, and before any expensive run.
A bump that nixbot built green needs no reading before it merges, and the updaters switch auto-merge on for theirs; the exceptions, which `gh-queue-open-prs` must not be used to enqueue in bulk, are in `packages/docs/src/content/docs/about/contributing/ci-cd-setup.md` §Which updates merge by themselves, and the `iets` reading §Evaluators requires before the first deploy or home activation that carries the new iets still applies.
The diff runs between the old and the new revision `flake.lock` locks for the input, read in the input's copy under `$(ghq root)`: `ghq-sync <url>` acquires a missing copy and `ghq-sync --hydrate <rev>` fetches each revision's contents (§Reference repositories).
Whoever validates the bump posts the reading as a comment on the bump's pull request: the two revisions, what changed, and the checks that change calls for.
An expensive run, `just nix eval-identity` or the whole-fleet derivation comparison `just drv-diff`, needs a specific reason found in that diff and is never scheduled blind.
A `nixpkgs` bump that nixbot built green needs no `just drv-diff` unless its diff gives a specific reason.
A bump whose diff calls for no further check deploys like any other change, and a host that misbehaves after it rolls back to its previous generation.
§Evaluators names the parts of an `iets` diff that call for `just nix eval-identity`.

VM and container tests live under `vmTests`, not `checks`, so nixbot never runs them.
Every pull request still evaluates each x86_64-linux one through its `checks.x86_64-linux.vm-test-evaluates-<name>` (`modules/checks/vm-test-evaluates.nix`), a text file holding the test's drvPath, whose build builds nothing of the test; a runtime test that stops evaluating fails the gate, and the error names it.
QEMU tests need `kvm`, which only Pyrite advertises, and systemd-nspawn container tests run on Pyrite or Magnetite; a container test started on Pyrite must pass `--builders ''`, or Pyrite's daemon dispatches it to Magnetite (`modules/README.md` §On-demand VM tests).
The form that keeps a runtime test on Pyrite is `ssh pyrite.vanixiets.internal nix build --builders '' '<source>#vmTests.x86_64-linux.<name>'` against a source already on Pyrite, a checkout there or the store path `nix flake archive --to ssh-ng://pyrite.vanixiets.internal` prints.
`nix build --store ssh-ng://pyrite… --builders ''` from another host does not: the flag does not reach Pyrite's daemon, which on 2026-11-24 handed such a `fleet-ingress` build to Magnetite (`magnetite: building …` in `logs/tsc-1-fleet-ingress-20261124-111732.log`).

No live step with system-level effects runs on a person's Mac (stibnite, argentum, rosegold, and the MacBook that takes the reserved name blackphos) without the repository owner's explicit go for that step, and a task whose verification is such a step cites that go.
A system-level effect is one that reaches beyond the acting account's own home, preferences and keychain: another account, privacy grants, the system's accounts and groups, launchd's system domain, `/etc`, or the boot.
A passing darwin clone test may stand in for the go once clone tests exist and one covers the step; today none does.
The clone-test framework exists (`modules/README.md` §On-demand darwin clone tests: the runner `just host darwin-vm-test <name>`, the guest agent, the driver check, the evaluation gate and the baked base on stibnite), but `darwinVmTests.aarch64-darwin` defines no test, none has run, and there is no `/Users/Shared/vanixiets/darwin-vm-test/passed/` directory.
`apps.test-account-reset` runs the reset only once a passing record of a clone test named `darwin-test-account-reset` names that exact build; no such test is defined, so it refuses every run.

The test size classes of the fleet-wide agent context (§Test sizes) map onto this repository's runners as follows.
A class says what a test may touch or wait on and how long one run may take, after the feature table of Google's test sizes ([Test Sizes](https://testing.googleblog.com/2010/12/test-sizes.html)), adapted here:

| | small | medium | large | enormous |
|---|---|---|---|---|
| one run at most: a check's build, a runtime test's script | 1 minute | 5 minutes | 15 minutes | 60 minutes |
| may wait on the passage of time (a sleep, a scrape, export, flush or retry interval) | no; a tool's own timeout of a few seconds that shows something does not happen (a resolver that does not answer) is not such a wait | yes, within its limit | yes, within its limit | yes, within its limit |
| reaches anything outside the Nix sandbox or the test's own VMs and containers | no | no | no | no |

Behaviour whose point is the passage of time (an outage window, a queue filling at its real rate, a crash loop, the next UTC day) runs only in `fleet-ingress-outage` and `devloop-ingest-reconcile`, held there by the exact case lists of the `declare-test-size-classes` interface.
Each runtime test's timeout is its class limit, which Bazel's advice to set a timeout "as tight as you can without incurring any flakiness" ([test encyclopedia](https://bazel.build/reference/test-encyclopedia)) asks of it; a case whose time varies with its own timers is fixed in the test, not given a looser timeout or a larger class.
nixbot's pull-request gate builds `checks.x86_64-linux` on Magnetite's store and `checks.aarch64-darwin` on Stibnite, both required; small and medium checks belong there, and a large check belongs there only with its reason recorded beside its definition.
nixbot records each attribute's build in the `build_attributes` table of its PostgreSQL database on Magnetite, from builder-slot acquisition to completion, and the dev-loop collection copies those rows into the telemetry store's `devloop` database; an uncached run there is the measurement a check's class rests on.
VM and container tests run on Pyrite, a container test with `--builders ''`; their class is their test script's time, the driver's `test script finished in`, and the driver and node builds a cold run adds are build cost outside the class.
`fleet-ingress` is medium (its script measured 189.37 s on Pyrite on 2026-11-24 once `processName` stopped waiting on the collectors' scrape interval, after earlier runs of 216.61 to 280.74 s and one that reached the 300 s timeout, and 154.70 s on 2026-12-03 with its waits polling each second and its fixed sleeps removed, against 204.71 s on 2026-12-02 before them) and is the test to run for a change to what the collectors filter, route or store.
`devloop-ingest` is medium (247.33 s of script, 264 s for the whole build on Pyrite on 2026-11-24, with the size rule's and the runtime-test rules' cases, 266.11 s of script on 2026-11-30, 89% of its limit, 257.16 s on 2026-12-02 with the queue lines and the alert transition file, and 265.77 s on 2026-12-03 with its cases as subtests, against 267.87 s on 2026-12-02 before them) and is the test to run for a change to the dev-loop receivers, pipelines, allow-list or alert-rule SQL.
`greptimedb-pipeline` is medium because its store-restart leg waits on the fleet exporter's retry, which the test sets to one second; the leg first waits for the exporter's failed send while the store is down (20.16 s of script on Pyrite on 2026-12-03, against 23.14 s on 2026-12-02 at the production retry interval).
An enormous test never gates a pull request: `fleet-ingress-outage` (about 28 minutes of script on Pyrite, the outage, queue, crash-loop, long-run and Langfuse-timer cases split out of `fleet-ingress`) and `devloop-ingest-reconcile` (1,549.93 s of script on Pyrite on 2026-12-02 with the C9 and C10 leg, 1,490.54 s of script and 1,506 s for the whole build on 2026-11-24 before it, `devloop-reconcile` and its mutant legs split out of `devloop-ingest`) run weekly on Pyrite, and any other run of them is on demand and announced first.
Pyrite's `enormous-tests.timer` starts `enormous-tests.service` on Sundays at 03:00 America/New_York (at boot after a missed Sunday): it fetches `main` once, evaluates every `vmTests.x86_64-linux` test under the host evaluation lock, builds each with `--builders ''`, the enormous ones first, and writes one result per test into the telemetry store's `devloop.runtime_test_result` (`passed` with the driver's script time, `timed_out` with the class limit, `failed`, or `present` when the test's output was already built and nothing ran, which is not a run); a failed, timed-out or unevaluated test fails the unit, which posts a failure notice.
Each runtime test declares its class in `testSizes.vmTests` beside its definition (`modules/checks/test-sizes.nix` declares the option), and `modules/vm-tests/default.nix` gives every test its class limit as the driver's `globalTimeout` (small 60 s, medium 300 s, large 900 s, enormous 3,600 s), so a test script that outlasts its class fails with `timeout reached; test terminating...`, after which the driver releases every VM and container.
The timer covers the test script only; a test with no measured run is declared medium with `measured = false`, so its first run is its measurement.
Every check on the gated systems declares its class in `testSizes.checks` beside its definition, and a module that generates check names (`packages.nix`, `package-tests.nix`, `home.nix`, `machines.nix`, `devshells.nix`, `containers.nix`, `vm-test-evaluates.nix`) declares a literal set keyed by the generated names; the class is the median of the check's uncached nixbot runs of at least 1 s, over 30 days when there are three, otherwise over all its runs, and a check with fewer than three runs is medium with `measured = false` (`modules/README.md` §Size classes says how to compute it from the telemetry store).
`checks.x86_64-linux.test-size-classes` and `checks.aarch64-darwin.test-size-classes` fail the gate on a check with no entry, an entry naming no attribute, an enormous check or a large check with no `reason`, and the x86_64-linux one also on a `vmTests` attribute of x86_64-linux or aarch64-linux with no entry or an entry naming none; so a new check is not mergeable until its class is declared. The flake publishes `checks` only for the gated systems, `flake.lib.gatedSystems` (`modules/systems.nix`), which nixbot's `evalSystems` and `buildSystems` also read, so there is no `checks.aarch64-linux`.
A new x86_64-linux runtime test therefore needs two entries: its own in `testSizes.vmTests` and one for its `vm-test-evaluates-<name>` check in the literal set of `modules/checks/vm-test-evaluates.nix`.
`test-size-classes` compares attribute names with the literal entries only, so evaluating it forces no check's or test's derivation.
Two fleet-alert rules of severity `info` judge each check's builds against its declared class, from the `devloop` copy of nixbot's records, over its uncached runs of at least 1 s in the 30 whole UTC days before the day they run.
`CheckOutgrewItsClass` runs once a day, at 08:30 America/New_York, and posts, one post per check, a check whose median over at least three such runs exceeds its class limit or a check with any run over an hour, again each morning until its declaration is corrected; the post names the conditions met, the class and limit, and the median, slowest run, run count and the class the median gives.
`ChecksReadyToClassify` runs on Mondays at 08:30 America/New_York and lists in one post the checks declared `measured = false` that have three such runs, one line each with its declared class, median, run count and the class the median gives, capped at 25 lines and the count of the rest; it posts again each Monday while the list is not empty.
`just nix classify-ready` prints the table that classifying them needs, with each entry's file and line.
Their terms and their queries' cost are in `modules/README.md` §Size classes.
A runtime test's cost drift and an enormous test's staleness are judged on the weekly run's records, never on one run, by two deployed rules whose terms are in `modules/README.md` §Size classes: `RuntimeTestCostDrift` (severity `info`) posts a test whose script time grows against its own recorded runs or spreads wider than its margin under its class limit.
`EnormousTestStale` (warning) posts an enormous test with no `passed` or `present` record in 8 days, or none at all; neither rule sees an on-demand `vmTests` run, a darwin clone test's run would be recorded from stibnite (none has run), and a lost record of a non-enormous test goes undetected.
So a week in which the weekly run does not happen or its records do not reach the store, as when Pyrite is off or off the mesh, shows only as `EnormousTestStale`, and only for the enormous tests.
The `preferences-nix-checks-architecture` skill's `references/test-sizes.md` covers assigning a class, measuring one run, and what to do when a check outgrows its class.

`preferences-nix-development` governs the Nix code itself, including the rule that this repository instantiates one nixpkgs per system and the hard constraint that an upstream flake input's nixpkgs is never redirected with `follows`, because that changes the input's store paths and forfeits its binary cache.

Documentation has its own lane under `packages/docs`, the `docs` module: `just docs lint`, `just docs check`, and `just docs test` with its `test-unit`, `test-e2e` and `test-coverage` siblings.

## Version control

The default branch is `main`.
Landing runs through gitea-mq at https://mq.scientistexperience.net, App id 4875422, installed on this repository with `batchMax = 20` and `skipQueueIfUpToDate = true` (`modules/nixos/gitea-mq.nix`).
Two active default-branch rulesets gate it: ours requires `nixbot/nix-eval`, `nixbot/nix-build`, and `nixbot/effects`; the App's requires `gitea-mq`, which it posts only after enqueue.
`.github/mergify.yml` retains pull-request rules only (self-assign, label-triggered approval) and no queue rules; Mergify no longer lands anything.
Approving a PR does not land it: no ruleset requires review, and the enqueue signal is the merge authorization.
For an ordinary trunk-based PR, enqueue with `gh pr merge <PR> --auto --rebase`; for a registered stack, label the topmost intended PR `merge-queue` and never enable auto-merge on any member.
Agents publish a jj change as a trunk-based PR with `just publish <change> <bookmark> <title> [lead-file]`, which runs the publish app as of `origin/main` because `nix run .#publish` would evaluate the shared working tree and other sessions' uncommitted files in it; it runs the comment gate on each commit the PR carries and refuses with `COMMENT_GATE_BLOCKED` and the findings, pushing nothing, when the gate blocks any of them, then pushes the change, opens the PR with a body generated from its commits and enqueues it with `gh pr merge --auto --rebase --match-head-commit` (`pkgs/by-name/vanixiets-publish/README.md`).
The generated body reflows each commit body to one line per paragraph and list item, keeping code, tables and trailers as written, so commit bodies stay wrapped at 72 columns.
`gh-queue-open-prs` evaluates every open PR against the ruleset-derived required set and enqueues the green ones in bulk; `gh-queue-open-prs -n` reports without acting.
External handoff follows `git-stacked-pr-integration` §Queue authorization in every local VCS mode.

The aarch64-darwin checks are required like every other check, so a green `nixbot/nix-build` means every check passed, the Mac ones included.
They build only on Stibnite: with no Mac builder reachable they fail, and nothing lands.
The emergency switch is `attribute = "checks.x86_64-linux"` in `nixbot.toml`, which restricts nixbot to the Linux checks from the first commit that carries it, with no deploy.
`checks.x86_64-linux.nixbot-wiring` keeps them required (`modules/README.md` §Gated checks that need no runtime host).
`nixbot-logs` (`modules/home/tools/commands/dev/nixbot-logs.nix`, in the `tools` home module) reads nixbot's builds and their attribute and effect logs over its HTTP API, anonymously for this public repository; `nixbot-logs failures` prints every failed attribute's and effect's log of the latest build.

The jj change id `mxptywwq` is divergent in this repository: the commit "feat(skills): repair harborize contracts and encode evaluation decisions" on the parked branch `fm/vx-harborize-rung0` shares it with "chore: ignore python bytecode", a commit already in `main`.
The branch and the divergence are left as they are (§Parked in `openspec/changes/validate-harborize-instrument/proposal.md`), so a session that sees this divergence should neither report it nor try to repair it.

Checkouts of this repository are commonly colocated with [jujutsu](https://jj-vcs.github.io/jj/), in which case a detached git `HEAD` is normal and must not be reattached.
The home-manager jj configuration (`modules/home/development/jujutsu.nix`) defines `trunk()` as the newest of the `main`, `master` and `develop` bookmarks on the `rad`, `origin` and `upstream` remotes, or `root()` when none exists, so in a clone whose only remote is `origin` it is `main@origin`.
In a clone that also has an `upstream` or `rad` remote, `trunk()` can resolve to that remote's `main`; pin it there with `jj config set --repo 'revset-aliases."trunk()"' main@origin`.
Because this is a flake repository, flake evaluation resolves the root through git, so a second working tree must itself be a git worktree: either a colocated `jj workspace add` directory, which jj 0.46.0 and later creates by default here because `git.colocate` is `true`, or a `wt switch --create <branch>` worktree.
Entering the devshell once in a new tree (`direnv allow`) installs the prek hooks, pins `core.hooksPath` to an absolute path so git runs them from every checkout, and runs `mergify stack setup`, so a git commit there gets treefmt, gitleaks, the comment gate and a `Change-Id` trailer.
In a checkout with a `.jj/` directory the devshell also exports `CLAN_NO_COMMIT=1`, so clan registers the vars files it generates with `git add --intent-to-add` for jj to snapshot instead of committing them and moving git `HEAD` off the join; plain-git clones keep clan's commit.
jj commits run no git hooks and take their `Change-Id` from `templates.commit_trailers`, so run the hooks yourself before pushing them.
Run `just lint` from a clean clone or when no other session has unrouted edits; in a development join shared with other sessions, run `prek run --files <paths>` on your own paths instead, because a whole-tree run rewrites their in-progress files (`jj-version-control` skill, `hazards.md`).
In a jj checkout with nothing staged in git, the comment gate's hook judges the added comments in the unrouted edits of the files prek passes it (the working tree against git's `HEAD`, the join), so `prek run --files <your paths>` judges your own unrouted comments, while `just lint` judges every unrouted edit in the tree and so fails on another session's unrouted comment, naming its file.
`just comment-gate <change>` judges a change once it is routed into its commit, and `just publish` runs the same gate on every commit it publishes and refuses one the gate blocks.
Sessions sharing one checkout run every jj command that mutates the repository or snapshots the working copy as `flock /tmp/vanixiets-jj.lock jj …`; `just publish` and `just rebuild-join` take that lock themselves (`$VANIXIETS_JJ_LOCK` overrides the path), so run them bare, because wrapping them in `flock` on the same file deadlocks.
