---
description: vanixiets shared state — landing and publishing, the shared jj checkout, people's Macs, and where runtime tests, evaluations and builds may run.
---

## Version control

The default branch is `main`.
Landing runs through gitea-mq at https://mq.scientistexperience.net.
`.github/mergify.yml` retains pull-request rules only (self-assign, label-triggered approval) and no queue rules; Mergify no longer lands anything.
Approving a PR does not land it: no ruleset requires review, and the enqueue signal is the merge authorization.
For an ordinary trunk-based PR, enqueue with `gh pr merge <PR> --auto --rebase`; for a registered stack, label the topmost intended PR `merge-queue` and never enable auto-merge on any member.
Agents publish a jj change as a trunk-based PR with `just publish <change> <bookmark> <title> [lead-file]`, which runs the publish app as of `origin/main`; it runs the comment gate on each commit the PR carries, refuses with nothing pushed when the gate blocks any of them, then pushes the change, opens the PR with a body generated from its commits and enqueues it (`pkgs/by-name/vanixiets-publish/README.md`).
External handoff follows `git-stacked-pr-integration` §Queue authorization in every local VCS mode.

The aarch64-darwin checks are required like every other check, so a green `nixbot/nix-build` means every check passed, the Mac ones included.
They build only on Stibnite: with no Mac builder reachable they fail, and nothing lands.

The jj change id `mxptywwq` is divergent in this repository: the commit "feat(skills): repair harborize contracts and encode evaluation decisions" on the parked branch `fm/vx-harborize-rung0` shares it with "chore: ignore python bytecode", a commit already in `main`.
The branch and the divergence are left as they are (§Parked in `openspec/changes/validate-harborize-instrument/proposal.md`), so a session that sees this divergence should neither report it nor try to repair it.

Checkouts of this repository are commonly colocated with [jujutsu](https://jj-vcs.github.io/jj/), in which case a detached git `HEAD` is normal and must not be reattached.
In a clone that also has an `upstream` or `rad` remote, `trunk()` can resolve to that remote's `main`; pin it there with `jj config set --repo 'revset-aliases."trunk()"' main@origin`.
Because this is a flake repository, flake evaluation resolves the root through git, so a second working tree must itself be a git worktree: either a colocated `jj workspace add` directory, which jj 0.46.0 and later creates by default here because `git.colocate` is `true`, or a `wt switch --create <branch>` worktree.
Entering the devshell once in a new tree (`direnv allow`) installs the prek hooks, pins `core.hooksPath` to an absolute path so git runs them from every checkout, and runs `mergify stack setup`, so a git commit there gets treefmt, gitleaks, the comment gate and a `Change-Id` trailer.
In a checkout with a `.jj/` directory the devshell also exports `CLAN_NO_COMMIT=1`, so clan registers the vars files it generates with `git add --intent-to-add` for jj to snapshot instead of committing them and moving git `HEAD` off the join; plain-git clones keep clan's commit.
jj commits run no git hooks and take their `Change-Id` from `templates.commit_trailers`, so run the hooks yourself before pushing them.
Run `just lint` from a clean clone or when no other session has unrouted edits; in a development join shared with other sessions, run `prek run --files <paths>` on your own paths instead, because a whole-tree run rewrites their in-progress files (`jj-version-control` skill, `hazards.md`).
`just comment-gate <change>` judges a change once it is routed into its commit, and `just publish` runs the same gate on every commit it publishes and refuses one the gate blocks.
Sessions sharing one checkout run every jj command that mutates the repository or snapshots the working copy as `flock /tmp/vanixiets-jj.lock jj …`; `just publish` and `just rebuild-join` take that lock themselves (`$VANIXIETS_JJ_LOCK` overrides the path), so run them bare, because wrapping them in `flock` on the same file deadlocks.

## People's Macs

No live step with system-level effects runs on a person's Mac (stibnite, argentum, rosegold, and the MacBook that takes the reserved name blackphos) without the repository owner's explicit go for that step, and a task whose verification is such a step cites that go.
A system-level effect is one that reaches beyond the acting account's own home, preferences and keychain: another account, privacy grants, the system's accounts and groups, launchd's system domain, `/etc`, or the boot.
A passing darwin clone test may stand in for the go once clone tests exist and one covers the step; today none does (`modules/README.md` §On-demand darwin clone tests).

## Where runtime tests run

VM and container tests live under `vmTests`, not `checks`, so nixbot never runs them.
QEMU tests need `kvm`, which only Pyrite advertises, and systemd-nspawn container tests run on Pyrite or Magnetite; a container test started on Pyrite must pass `--builders ''`, or Pyrite's daemon dispatches it to Magnetite (`modules/README.md` §On-demand VM tests).
The form that keeps a runtime test on Pyrite is `ssh pyrite.vanixiets.internal nix build --builders '' '<source>#vmTests.x86_64-linux.<name>'` against a source already on Pyrite, a checkout there or the store path `nix flake archive --to ssh-ng://pyrite.vanixiets.internal` prints.
`nix build --store ssh-ng://pyrite… --builders ''` from another host does not keep a build on Pyrite: the flag does not reach Pyrite's daemon.
The enormous tests, `fleet-ingress-outage` and `devloop-ingest-reconcile`, run weekly on Pyrite, and any other run of them is on demand and announced first.
`fleet-ingress` is the test to run for a change to what the collectors filter, route or store, and `devloop-ingest` for one to the dev-loop receivers, pipelines, allow-list or alert-rule SQL.

## Evaluators and builds

A host's memory decides whether its `nix-eval-jobs` is iets or stock; `modules/README.md` §Evaluators has the per-host table, how to tell which one runs, and what iets refuses.
The lock serialises only the evaluations that go through it, and only the lock-wrapped names take it: the host's `nix-eval-jobs` and `nix-eval-jobs-stock`, and the same packages `just nix eval-identity` builds from a commit's host configuration.
`nix-eval-jobs: waiting for the host evaluation lock held by …` every 30 seconds is queueing behind nixbot or another user, not a hang, and a second evaluation started beside it only queues too.
On a NixOS host, run a many-attribute evaluation (nix-eval-jobs or iets over a check set or a host set) only through the host's `nix-eval-jobs` or `nix-eval-jobs-stock` as PATH resolves them, as `just check-fast` does, or through `just nix eval-identity`, never an unwrapped evaluator called by its store path or built from a flake, which takes no lock and runs beside nixbot's evaluation.
On magnetite a many-attribute evaluation needs 14 to 18 GiB of the host's 30 GiB, so two at once do not fit.
Evaluation-cost measurements are not made on magnetite, but on a host whose bound leaves headroom for them, inside a memory-limited scope.
Builds have their own lock: on a NixOS host with the evaluation lock, run every build you start in a shell there, as root or as yourself, through `nix-build-locked`, e.g. `nix-build-locked nix build -L --no-link .#checks.x86_64-linux.<name>`; it may wait, and exits 75 without building when it gives up (`modules/README.md` §The build lock).
The Macs have no evaluation lock, and several agents run at once on them, so their evaluations add up: before starting a many-attribute evaluation on a Mac, check `pgrep -fl '(^|/)(nix-eval-jobs(-stock)?|iets)( |$)'` and wait for a running one rather than start a second.
Never stop a process by name or pattern (`pkill`, `killall`, `kill $(pgrep …)`): end only a process whose pid you started yourself, and never an evaluation you did not start.

Before the first deploy or home activation that carries a new `iets`, its source diff is read, and when that diff touches what decides a derivation, `just nix eval-identity` first passes at the bump's commit (`modules/README.md` §Validating a lock bump).
Run it too on any change to how a host chooses, bounds, locks or wraps its evaluator.
A difference the oracle finds is a finding: report the attribute and both drvPaths on the bump's pull request, and do not pin, exclude or rewrite anything to make the two agree.

Where `command -v nix-stock` succeeds and `~/.config/nix-classic/enabled` exists, `nix` is iets' classic mode and `nix-stock` the real Nix: an `iets: falling back to nix` line is not an error; a drvPath from `nix eval` is not written to the store, so take one for a store operation from `nix-stock eval`; anything a host, cluster or release consumes outside the `just` recipes is produced with `nix-stock`; and neither `~/.config/nix-classic/enabled` nor `IETS_NIX_FALLBACK` is changed without saying so, because that changes what every other agent on the host runs; `modules/README.md` §iets as `nix` for an opted-in user has the rest.
Do not set `IETS_CACHE` in a shell profile, recipe or environment file to make repeated calls faster: a gap in the cache's record returns a stale result without any sign.
Do not bypass the activation recipes with a hand-rolled `nix build` of a configuration followed by activation, which would evaluate with iets what then runs on a host.
An unexpected local rebuild of something CI already built is a finding: report the drvPaths `nix eval` and `nix-stock eval` give rather than working around it.
