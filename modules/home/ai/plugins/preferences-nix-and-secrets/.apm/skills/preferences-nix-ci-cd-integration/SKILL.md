---
name: preferences-nix-ci-cd-integration
description: >
  Integrate nix flake checks into CI/CD pipelines via nix-eval-jobs, nix-fast-build,
  and nixbot. Use when designing CI pipelines for nix-based repositories,
  migrating from hand-crafted CI matrices to nix-native check fanout, configuring
  nixbot for a repository, or planning binary cache strategy. Also load
  when sizing nix-eval-jobs evaluation workers and memory budgets (stock or an
  alternative evaluator such as iets), when reading
  nix-eval/nix-build statuses or cached attributes
  before merging, when working with the merge queue, or when the two-phase
  migration pattern (GHA+nix-fast-build to nixbot delegation) or the effect
  execution strategy decision (platform-native vs nix-native effects) is relevant.
---

# Nix CI/CD integration

What to check is in `preferences-nix-checks-architecture`; this skill is about running those checks in CI, delivering from them, and reading the result.

| Read | For |
|---|---|
| [references/nixbot-configuration.md](references/nixbot-configuration.md) | `nixbot.toml`, the server's options, GitHub App, statuses, effect secrets, moving from buildbot-nix |
| [references/migration-pattern.md](references/migration-pattern.md) | moving a repository from a hand-written CI matrix to nix-fast-build and then nixbot |
| [references/nix-native-effects.md](references/nix-native-effects.md) | writing, gating, scheduling and testing effects |
| [references/caching-strategies.md](references/caching-strategies.md) | binary caches, substituters, the job-result cache |

## The nix-native CI principle

The flake's checks are the whole validation, and the CI runner only invokes Nix on them.

- Keep build logic out of the CI configuration: no matrix that lists packages, no script that sorts outputs into categories, no step that selects checks.
  A new check then runs without a change to the workflow.
- CI and people run the same recipe, for example `just check` for `nix flake check` and `just check-fast` for nix-fast-build.
- A check that passes locally passes in CI, given a builder of its system with the features it requires.

## nix-eval-jobs and nix-fast-build

`nix flake check` evaluates in one process, then builds, and stops at the first failure unless given `--keep-going`.
nix-eval-jobs evaluates attributes in several worker processes and prints one JSON object per attribute.
nix-fast-build runs it, builds what the caches lack while evaluation goes on, continues past failures, and reports each attribute.

| nix-fast-build flag | Use |
|---|---|
| `--eval-workers N`, `--eval-max-memory-size MiB` | set both, from a measurement as "Workers and memory" describes |
| `--skip-cached` | skip what a configured binary cache already has |
| `--result-format junit --result-file results.xml` | a JUnit report; without `--result-file` none is written |
| `--niks3-server URL` | upload to a niks3 cache; lookups still use `substituters` |
| `--no-nom` | plain log output, which a run without a terminal has anyway |

### Workers and memory

For stock nix-eval-jobs, `workers × max-memory-size` is one memory budget for the whole evaluation.
A worker above its share finishes its attribute and is replaced by a fresh one, which repeats all work before its first attribute.
Its heap does not shrink before that, because workers run without garbage collection.
Recent versions also stop dispatching while the budget is full and, when it is exceeded anyway, kill the largest worker and retry its attribute alone.

So more workers mean smaller shares and more restarts.
Measured with stock on a host of 16 vCPU and 30.6 GiB, over 311 attributes of two systems:

| workers x max-memory-size | wall time | restarts |
|---|---|---|
| 6 x 3072 MiB | 341 s | 24 |
| 5 x 4096 MiB | 419 s | 20 |
| 4 x 4096 MiB | 476 s | 16 |
| 8 x 2048 MiB | 505 s | 42 |

Do not copy the winner; the best values depend on the host, the attributes and the work each restart repeats (`preferences-nix-checks-architecture`, "Evaluation cost as a design constraint").
Run your own attributes under a few such pairs, record wall time, peak memory and restarts, and take the fastest whose peak leaves room for the builds that run beside it.
Never measure on a host that runs CI or other shared services; use a comparable one, as that skill's `references/evaluation-cost.md`, "Recording a measurement", says.

On a host that does anything else:

- Bound every evaluation twice, by these flags and by the service's cgroup limits.
  An unbounded evaluation can exhaust memory and take the host down.
- Let only one many-attribute evaluation run at a time, with a host-wide lock that the CI service and people's shells both take.
  nix-fast-build brings its own stock nix-eval-jobs, which takes no such lock and would run beside CI's evaluation: pass `--nix-eval-jobs "$(command -v nix-eval-jobs)"` where the name on `PATH` takes the lock.

### Another evaluator

[iets](https://github.com/numtide/iets) implements the same command line and may be installed as `nix-eval-jobs`, so find out which one a host has, and whether a wrapper caps its workers, before you size or compare.
A sizing for stock does not carry over:

- It has no garbage collector, and `--max-memory-size` restarts its workers only on Linux.
  On macOS only the number of workers bounds its memory.
- A killed worker, for instance by the OOM killer, fails the whole evaluation, so evaluations on one host must not overlap.
- It rejects `--override-input`, `--override-flake`, `--repair` and `--help`, and evaluates only a local flake with a complete lock file.
- Import-from-derivation is refused by versions before 0.4.0 and built by later ones.
  Keep `allow-import-from-derivation = false` in CI whichever evaluator runs (`preferences-nix-development`, "No import-from-derivation").

Keep stock installed under a second name for what iets rejects.
Before adopting it, and at every version bump, show with the drvPath-identity oracle that both give the same derivations (`preferences-nix-checks-architecture`, `references/evaluation-cost.md`).

## nixbot integration

[nixbot](https://github.com/Mic92/nixbot) is a self-hosted CI service for flakes on GitHub, Gitea and GitLab: it evaluates with nix-eval-jobs, builds through its host's Nix daemon and that daemon's remote builders, posts statuses and runs effects.
Use it for anything new; it is the rewrite of buildbot-nix.
Without a `nixbot.toml` it builds `checks`, so outputs outside `checks` are built only if re-exported there.

## The two-phase migration pattern

1. Move all validation into flake checks and replace the matrix by one nix-fast-build step on the existing runner.
   This is worth doing alone, and a repository may stay here.
2. Let nixbot build the checks, gate merges on its statuses, and remove the workflow job.
   Begin only when phase 1 gives the same results as the old CI and nixbot has posted its statuses on a test pull request.

## Effect execution strategies

An effect has consequences outside the store: a deployment, an upload, a scheduled update.
Before adding one, or a CI step or local pre-flight script, name the fact it establishes that evaluation, a build or an existing check does not, and ask whether its impure input could be a derivation input instead.
Without such a fact, do not add it.

| | Platform-native | Nix-native |
|---|---|---|
| Is | a workflow step that runs `nix run .#<tool>` | a derivation in the flake's `herculesCI` or `effects` output |
| Secrets from | the CI platform | files configured on the CI host |
| On a pull request | runs or does not | its dependencies are built, and it does not run |
| Choose for | GitHub releases, Pages, package registries, notifications | NixOS and nix-darwin deployments, scheduled operations, anything whose build can fail |

- When unsure, ask whether a pull request should show that the effect's closure builds; if so, make it nix-native.
  One repository may use both kinds.
- nixbot runs effects only after every attribute has built.
- A condition on the branch, `runIf (primaryRepo.branch == "main")`, does not keep a pull request from deploying, because nixbot passes the branch the pull request targets.
  The setting `effects_on_pull_requests`, off by default, does; turned on, it also hands the effects' secrets to the pull request's code.

## Binary cache strategy

- A runner whose store survives between jobs already has most results; a GitHub-hosted runner starts empty and needs a binary cache.
- Few changes should reach a derivation: narrow its sources and fetch dependencies from the lock file.
- Publish the project's cache with `nixConfig.extra-substituters` and `extra-trusted-public-keys`.

## Pipeline architecture for multi-system repositories

In order of preference:

1. **Remote builders.** The CI host has a builder for each system, and one evaluation covers all of them.
   A darwin system needs a Mac that the host can reach.
2. **Split attribute.** nixbot is restricted to one system (`attribute = "checks.x86_64-linux"`), and a workflow on a macOS runner builds the other with nix-fast-build.
   Use it where CI can reach no builder for that system.
3. **Cross-compilation** for packages only, because tests need native execution.

With neither a darwin builder nor a macOS runner, darwin checks run on a developer's machine and CI gates the linux ones; say so in the repository.

Plan by builder features as well as by system: VM tests need `kvm` and `nixos-test`, container tests `uid-range` and `nixos-test` (`preferences-nix-checks-architecture`, "Choosing among integration regulators").
Without a builder that has them such a check fails; it is not skipped.

## Pipeline observability

Record for every run, and explain any rise in cost:

- evaluation wall time, peak memory, worker restarts and number of attributes, because a scope that grows by accretion never shows in a pass or fail;
- cache hit rate, whose fall points to a widened source filter, eviction or a cache that cannot be reached;
- time per check: with a falling hit rate, look at the cache; with a steady one, at the build itself.

The repository that defines the CI service should be built by that service, so that a change that would break CI fails before it is deployed.

A scheduled effect can probe a deployed system.
That is continuous validation in the narrow sense of `preferences-production-readiness`: probing running systems against their objectives.
`preferences-compositional-continuous-verification` names the wider discipline; do not abbreviate either to "CV" outside the phrase CI/CD/CV.

## The merge-confidence feedback loop

- **Two statuses.** Evaluation and build report separately (`nixbot/nix-eval`, `nixbot/nix-build`), because a flake that does not evaluate is never the builders' fault, whereas a failed build can be a regression, a flaky builder or a missing one.
  An attribute that alone fails to evaluate counts under `nixbot/nix-build`.
- **Cached.** A cached attribute was not verified in this run; a derivation with the same inputs was built before.
  It is as strong as the check was then, so a check that cannot fail stays so at every cache hit (`preferences-nix-checks-architecture`, "Operationalizing integrity").
- **Every system counts.** Require the checks of every system that CI builds, the `aarch64-darwin` ones included.
  Never use hercules-ci's `ignoreFailure` for a builder that is often away: CI cannot tell an absent builder from a regression, so a real break would pass.
  Keep a check that fails when any check carries the flag.
  While a builder is unavailable, narrow CI to the systems it can build, and undo that afterwards.
- **Required statuses.** Require eval and build, the remaining workflow checks, and `nixbot/effects` only where the flake defines effects, because otherwise it is never posted.
- **Batches.** A batching merge queue evaluates several green pull requests once and lands exactly the commit it tested.

`nix-flake-pr-cycle` is the procedure for one pull request, and `ci-log-verification` retrieves the logs behind a status.
