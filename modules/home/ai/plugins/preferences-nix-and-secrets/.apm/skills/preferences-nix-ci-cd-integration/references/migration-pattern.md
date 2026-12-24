# Two-phase migration pattern

This reference documents the migration recipe from hand-crafted CI workflows to nix-native CI.
The pattern is designed so that each phase independently delivers value and the repository remains fully functional between phases.
The Mergify examples are for a repository that lands pull requests through Mergify's pull-request rules.
Where a merge queue lands them instead, external handoff follows `git-stacked-pr-integration` §Queue authorization, including its installation hold.


## The four commits

The complete pattern is four commits, one for each transformation step; `ci-build-category.sh` stands for whatever script builds the categorized CI matrix in your repository.

The first is the phase 1 promotion commit.
It replaces the categorized CI matrix dispatch with a single nix-fast-build invocation.
The `ci-build-category.sh` script and its associated matrix strategy are removed.
A new workflow step invokes `nix-fast-build --flake ".#checks.$(nix eval --impure --raw --expr 'builtins.currentSystem')" --skip-cached --no-nom --result-format junit > results.xml`.
JUnit results are uploaded as a workflow artifact for CI dashboard rendering.

The second is the archival commit.
Deprecated CI artifacts (the old `ci-build-category.sh` script, the superseded workflow definitions, any helper scripts that existed solely for the categorized dispatch) are moved to `.github/deprecated/`.
This preserves git history for reference while removing the dead code from the active workflow directory.

The third is the phase 2 transition commit.
It adds `nixbot.toml` where the defaults do not suit the repository, and configures the merge gate to require `nixbot/nix-eval` and `nixbot/nix-build`.
The repository is enabled in nixbot before this commit is pushed, so that the statuses it gates on are posted.

The fourth is the final cleanup commit.
With nixbot confirmed operational and merge gating validated, the nix-check job in GitHub Actions is removed entirely.
Only CD workflows and platform-specific checks remain.


## Phase 1 transformation details

The `ci-build-category.sh` script is the artifact that phase 1 eliminates.
This script partitions flake outputs into categories (packages, checks, devshells, home configurations, NixOS configurations by machine name) and produces a JSON matrix for GitHub Actions.
Each matrix entry becomes a separate GHA job that runs `nix build .#category.system.name`.

This hand-crafted build graph is exactly what nix-eval-jobs produces automatically from flake attribute paths.
nix-eval-jobs traverses the flake's output tree, discovers every derivation, and produces metadata that nix-fast-build uses to schedule parallel builds.
The category names, the system enumeration, and the per-attribute dispatch are all implicit in the flake structure.

The replacement is a single GitHub Actions job:

```yaml
- name: nix-fast-build
  run: |
    nix-fast-build \
      --flake ".#checks.$(nix eval --impure --raw --expr 'builtins.currentSystem')" \
      --skip-cached \
      --no-nom \
      --eval-workers "$EVAL_WORKERS" \
      --eval-max-memory-size "$EVAL_MAX_MEMORY_MIB" \
      --result-format junit > results.xml
- name: upload results
  uses: actions/upload-artifact@v4
  with:
    name: junit-results
    path: results.xml
```

Set `EVAL_WORKERS` and `EVAL_MAX_MEMORY_MIB` together from a measurement on the runner, as SKILL.md describes: memory and the cost of worker restarts decide the values, and SQLite eval-cache contention is only a secondary reason to bound the workers.
The system expression `$(nix eval --impure --raw --expr 'builtins.currentSystem')` resolves to the runner's architecture, which matches what the categorized script did implicitly.


## Phase 2 delegation details

Phase 2 requires a running nixbot instance with access to the repository's forge; `nixbot-configuration.md` describes setting one up and enabling a repository.
The readiness gate is a test pull request on which nixbot has posted `nixbot/nix-eval` and `nixbot/nix-build`.

Without a `nixbot.toml`, nixbot evaluates `checks` for the systems its instance is configured to evaluate and build.
A repository whose other systems must not gate restricts itself to one:

```toml
attribute = "checks.x86_64-linux"
```

`attribute` is one path and cannot list several systems, so a repository that gates on several leaves it at the default, and the instance has a builder for each.

In a repository that lands through Mergify's pull-request rules, gate on the nixbot results as follows.
Where a merge queue lands pull requests instead, authorization follows `git-stacked-pr-integration` §Queue authorization.

```yaml
pull_request_rules:
  - name: merge when checks pass
    conditions:
      - check-success=nixbot/nix-eval
      - check-success=nixbot/nix-build
      - check-success=check-fast-forward
    actions:
      merge:
        method: merge
```

List the remaining GitHub Actions checks alongside the nixbot checks in the Mergify conditions.


## What stays in GitHub Actions

Certain workflows remain in GitHub Actions regardless of the delegation to nixbot because they are either platform-specific or not expressible as nix checks.

CD workflows (deploy, release, publish) use platform-native effects that interact with GitHub APIs, container registries, or external services.
These are discussed in the SKILL.md effect execution strategies section.

A fast-forward check verifies that a PR can land without a merge commit; a merge queue does not need it as its landing gate.
This is a git operation, not a nix check.

Flake.lock update automation (renovate, dependabot, or custom workflows) creates update PRs on a schedule.
The update itself is a git operation; nixbot validates the updated flake when it builds the pull request.

Issue and PR labeling, triage automation, and notification workflows are CI platform features with no nix equivalent.

Container image workflows need build/push separation when migrating.
The *build* phase (constructing the OCI image as a nix derivation) becomes a flake check.
The *push* phase (uploading to a registry) remains a platform-native effect or becomes a nix-native effect depending on the effect strategy decision.


## Per-repo variation guidance

nix-darwin repositories may define `checks.aarch64-darwin` attributes that an `x86_64-linux` CI host cannot build itself.
Options include: giving the CI host an aarch64-darwin remote builder, or restricting `attribute` in `nixbot.toml` to the buildable system, with or without a macOS workflow job for the darwin checks.

Container image repositories need build/push separation.
The pure build (producing a store path containing the OCI image layers) is a check.
The impure push (authenticating to a registry and uploading layers) is an effect.
Phase 1 can migrate the build to nix-fast-build while leaving the push in GitHub Actions.
Phase 2 can optionally migrate the push to a nix-native effect.

Polyglot repositories (Rust+Python, TypeScript+Python) may have language-specific CI that migrates at different rates.
Rust checks often migrate cleanly because crate2nix turns every crate of a workspace into a derivation of its own.
Python checks using uv2nix migrate next.
Language-specific checks that depend on non-nix tooling (browser-based E2E with playwright, language server tests) may be the last to migrate or may remain in GitHub Actions permanently.


## Execution order across repositories

Start the migration with the most complex repository among those to migrate.
The complex case exercises the full pattern: categorized dispatch replacement, multi-category check migration, effect separation, and cache strategy.
If the pattern works for the complex case, simpler repositories follow as straightforward applications.

The dogfooding consideration also favors starting with the infrastructure repository.
When the repository that defines the nixbot configuration is itself built by nixbot, the migration validates the entire pipeline end-to-end.

Template repositories and library repositories with simple check surfaces migrate last.
Their CI is typically a single `nix flake check` invocation that gains little from nix-fast-build parallelism, though the binary cache integration still provides value.
