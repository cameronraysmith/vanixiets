---
description: vanixiets shared state, covering landing and publishing, the shared jj checkout, people's Macs, and where runtime tests, evaluations and builds may run.
---

## Version control

Publish a change with `just publish`, as `pkgs/by-name/vanixiets-publish/README.md` says.
How a change lands is in `packages/docs/src/content/docs/about/contributing/ci-cd-setup.md` §Landing.

In a checkout that other sessions use too, check only your own files, with `prek run --files <paths>`. `just lint` rewrites the unfinished files of the others.
The dev shell, jj beside git, a second working tree and the lock for jj are in `packages/docs/src/content/docs/about/contributing/working-in-a-checkout.md`.

## People's Macs

No live step whose effects reach beyond the acting account's own home, preferences and keychain runs on a person's Mac without the repository owner's explicit go for that step: read `modules/darwin/README.md` §People's Macs first.

## Where runtime tests run

VM and container tests live under `vmTests`, not `checks`, so nixbot never runs them.
QEMU tests need `kvm`, which only Pyrite advertises, and systemd-nspawn container tests run on Pyrite or Magnetite; one started on Pyrite must pass `--builders ''`, or Pyrite's daemon dispatches it to Magnetite (`modules/vm-tests/README.md` §On-demand VM tests).
The form that keeps a runtime test on Pyrite is `ssh pyrite.vanixiets.internal nix-build-locked nix build --builders "''" '<source>#vmTests.x86_64-linux.<name>'`, with both pairs of quotes, against a source already on Pyrite, a checkout there or the store path `nix flake archive --to ssh-ng://pyrite.vanixiets.internal` prints.
`nix build --store ssh-ng://pyrite… --builders ''` from another host does not: the flag does not reach Pyrite's daemon.
The enormous tests, `fleet-ingress-outage` and `devloop-ingest-reconcile`, run weekly on Pyrite; any other run is on demand and announced first.
`fleet-ingress` is the test to run for a change to what the collectors filter, route or store, and `devloop-ingest` for one to the dev-loop receivers, pipelines, allow-list or alert-rule SQL.

## Evaluators and builds

A host's memory decides whether its `nix-eval-jobs` is iets or stock; `modules/lib/README.md` §Evaluators has the per-host table, how to tell which one runs, and what iets refuses.
Before a many-attribute evaluation, read `modules/lib/README.md` §Running a large evaluation, and stopping a process.
On a NixOS host, start one only through the host's own `nix-eval-jobs` or `nix-eval-jobs-stock`, `just check-fast` or `just nix eval-identity`, never through an evaluator's store path or a flake.
On a Mac, start one only when no other is running.

Builds have their own lock: on a NixOS host with the evaluation lock, run every build you start in a shell there, as root or as yourself, through `nix-build-locked`, e.g. `nix-build-locked nix build --no-link .#checks.x86_64-linux.<name>`.
It may wait, and exits 75 without building when it gives up (`modules/nixos/README.md` §The build lock).
While a round of builds runs, copy nothing large to a builder's store and delete nothing large from it: that holds up all builds.

Never stop a process by name or pattern: end only one you started yourself, by its pid, and never an evaluation somebody else started (`modules/lib/README.md` §Running a large evaluation, and stopping a process).

Before the first deploy or home activation that carries a new `iets`, its source diff is read, and when that diff touches what decides a derivation, `just nix eval-identity` first passes at the bump's commit (`modules/lib/README.md` §Validating a lock bump).
Run it too on any change to how a host chooses, bounds, locks or wraps its evaluator.
A difference the oracle finds is a finding: report the attribute and both drvPaths on the bump's pull request, and do not pin, exclude or rewrite anything to make the two agree.

Where `command -v nix-stock` succeeds and `~/.config/nix-classic/enabled` exists, `nix` is iets' classic mode and `nix-stock` the real Nix:
- an `iets: falling back to nix` line is not an error;
- a drvPath from `nix eval` is not written to the store, so take one for a store operation from `nix-stock eval`;
- anything a host, cluster or release consumes outside the `just` recipes is produced with `nix-stock`; and
- neither `~/.config/nix-classic/enabled` nor `IETS_NIX_FALLBACK` is changed without saying so, because that changes what every other agent on the host runs.

`modules/lib/README.md` §iets as `nix` for an opted-in user has the rest.
Do not set `IETS_CACHE` in a shell profile, recipe or environment file to make repeated calls faster: a gap in the cache's record returns a stale result without any sign.
Do not bypass the activation recipes with a hand-rolled `nix build` of a configuration followed by activation, which would evaluate with iets what then runs on a host.
An unexpected local rebuild of something CI already built is a finding: report the drvPaths `nix eval` and `nix-stock eval` give rather than working around it.
