---
title: CI Jobs
description: Reference for nixbot checks, effects, and the remaining GitHub Actions jobs, with their local equivalents
sidebar:
  order: 5
---

This reference lists what CI runs for vanixiets and how to run the equivalent locally.
[nixbot](https://github.com/Mic92/nixbot) on magnetite builds vanixiets's checks in `sciexp/orbifold`, under names that begin with `vanixiets-`.
The public repository is written from there.
nixbot builds nothing in the public repository and runs none of its effects, because its project for it is disabled (`flake.lib.nixbotProjects`).
None of the effects is enabled in `modules/effects/vanixiets/effects.nix` either.
The contexts and effects below are described as they are while the project and the effects are enabled.
A few GitHub Actions workflows remain for checks nixbot does not cover.
See [CI/CD Setup](/about/contributing/ci-cd-setup/) for the gating and secrets model.

## Overview

```
pull request / gitea-mq batch
├── nixbot/nix-eval       evaluate `checks` of x86_64-linux     (required)
│                         and aarch64-darwin
├── nixbot/nix-build      build the same checks                 (required)
├── nixbot/effects        build each effect's dependencies,     (required)
│                         including the rehearsal checks
├── docs-preview          check run from the docs effect's       (informational)
│                         pull request trigger; details link
│                         is the Cloudflare Preview URL
├── release-plan          check run from the release-packages    (informational)
│                         effect's pull request trigger; the
│                         per-package release forecast
└── browser-evidence      pull_request and build_finished       (no status)
                          effects; upload the browser report's
                          failure evidence and comment on the
                          pull request

push to main
├── nixbot/nix-eval, nixbot/nix-build
└── nixbot/effects        run the onPush effects
    ├── docs
    ├── release-packages
    └── browser-evidence

pull request closed or merged
└── docs effect           delete the pull request's Cloudflare Preview

Saturday, 08:00 UTC (or `nbo schedule run flake-update flake-update -f`)
└── flake-update effect   one update-<input> branch and pull request
                          per moved branch-tracking flake input but nixpkgs

Saturday, 09:00 UTC (or `nbo schedule run flake-update-nixpkgs flake-update-nixpkgs -f`)
└── flake-update-nixpkgs effect   update-nixpkgs and its pull request
                                  when nixpkgs moved
```

## nixbot contexts

### nixbot/nix-eval and nixbot/nix-build

Evaluate and build `checks.x86_64-linux` and `checks.aarch64-darwin`.
`nixbot.toml` sets the attribute `checks`, and nixbot narrows it to these two systems (`flake.lib.gatedSystems` in `modules/systems.nix`).

| Attribute | Value |
|-----------|-------|
| Runner | nixbot on magnetite |
| Triggers | Pull requests, merge-queue batches, pushes |
| Required | Yes |
| Local equivalent | `just check-fast auto off x86_64-linux` for the Linux checks, `just check-fast` on a Mac for the darwin checks, or `nix build .#checks.<system>.<name>` |

### nixbot/effects

On pull requests and merge-queue batches no onPush effect runs.
nixbot instead builds each effect's dependencies as a check, and every effect lists the rehearsals of its program among them:

| Check | What it runs | Listed by |
|-------|--------------|-----------|
| `checks.<system>.deploy-docs-rehearsal` | Every `deploy-docs` mode (`production`, `preview`, `pull-request`, `pull-request-closed`, `versions`, `deployments`) against a stub cf that also runs each invocation's identical argv through the real pinned cf (`deploy --dry-run`, the other commands against a loopback fake Cloudflare API). The cases include a superseded production run, a build that binds a KV namespace, the untrusted `--payload` hardening, the same-repository-or-writer trust rule, each build status and failure path, and the `docs-preview` check-run lifecycle. They also include a pull request found closed or superseded before the upload (skipped, with no Cloudflare or nixbot API request) or closed during it (Preview withdrawn), and a failed pull request state lookup. Further cases are Preview teardown when deleted, absent, or failing, `--limit` truncation, and missing secrets. | `docs` |
| `checks.<system>.release-rehearsal` | `release-packages --rev` with the production semantic-release plugins against a local git fixture and a stub GitHub API, including the floating major and minor tags, a superseded rev, and a diverged rev. The check also runs `release-packages plan` on fixture pull requests through the installation-token path, with no write to the fixture remote and no release created. The `plan` runs cover a minor, a major, and no bump, a release-configuration edit that is ignored in favour of `main`'s, a closed or superseded pull request (skipped without cloning), and a failed pull request state lookup. They also cover a merge conflict, a head mismatch, a missing forge token, and an unused release PAT. | `release-packages` |
| `checks.<system>.publish-evidence-rehearsal` | `publish-evidence event` and `publish-evidence main` against a loopback nixbot API, a chroot store, a stub comment endpoint, a stub GitHub commits endpoint, and a stub S3 endpoint. The S3 endpoint verifies the temporary credential's JWT claims and SigV4 signature and refuses keys outside the credential's prefix. The check covers report selection and validation, upload with the receipt last and create-only, tier selection, an identical retry, a conflicting receipt, a failed upload and its retry, and a refused comment. It covers the pull request comment from a `build_finished` or a `pull_request` event, a reused build's comment naming its head and its later return to `main`'s report, and a rejected event kind. For `main` mode it covers the lookup of the newest build of exactly its commit, and the fallback to the newest non-cancelled build of the commit's tree across pages. For the fallback it also covers a listed build whose own tree differs, a commit with no build of itself or of its tree, and a commit whose tree cannot be read. The last cases are a missing `NIXBOT_API_URL`, a missing or non-`main` `--rev`, missing R2 secrets, and the parent secret's absence from every request. | `browser-evidence` |
| `checks.<system>.flake-update-rehearsal` | `flake-update` and `flake-update-nixpkgs` against a fake GitHub on loopback (API and git smart HTTP) with a test App key. The check runs two rounds over `nixpkgs`, `playwright-web-flake`, `systems` and `utils`, each running both programs. In every run a JWT is verified against the test key and App id, and a token is minted for the repository and two permissions. Every later API and git request of the run is made with that token, and the token is revoked at exit. The rounds leave `update-systems` and `update-utils` from `flake-update` and `update-nixpkgs` from `flake-update-nixpkgs`, each one bot-authored commit ahead of `main` with a pull request, and no `update-playwright-web-flake`. The second round moves no head. A 404 installation lookup fails with no push or pull request call. No line of the key is in the checkout, its git objects, the forge or `$HOME` after any run, nor within reach of nixbot's script. | `flake-update`, `flake-update-nixpkgs` |

`checks.<system>.effects-interpreter`, built by `nixbot/nix-build`, checks the script the effects interpreter generates for each trigger kind (`main`, `pullRequest`, `pullRequestClosed`, `buildFinished`, `schedule`).
The check covers the main-only guard, secret export, that a trigger never receives another trigger's secrets, the missing-secret failure, the per-trigger forge token, and the program's exact argv, including `--rev` for `main` only.
It also pins the `onSchedule` output of a `schedule` trigger.

On a push to `main` the same context reports the effect runs themselves.

| Attribute | Value |
|-----------|-------|
| Runner | nixbot on magnetite |
| Triggers | Pull requests and batches (dependency build); pushes to `main` (effect run) |
| Required | Yes |
| Local equivalent | `nix build .#checks.x86_64-linux.deploy-docs-rehearsal .#checks.x86_64-linux.release-rehearsal .#checks.x86_64-linux.publish-evidence-rehearsal .#checks.x86_64-linux.flake-update-rehearsal` |

## Effects

Effects are data entries of `vanixiets.effects` in `modules/effects/vanixiets/effects.nix`.
Each entry names a program, its rehearsals, and one or more triggers (`main`, `pullRequest`, `pullRequestClosed`, `buildFinished`, `schedule`), each with its own arguments, secrets, lock, and forge-token setting; one interpreter, `modules/effects/vanixiets/registry.nix`, generates a nixbot effect per trigger.
A `schedule` trigger becomes the schedule `onSchedule.<name>` with one effect `outputs.effects.<name>`, evaluated and run from `main`'s tip at each occurrence of its UTC `when`, without the main-only guard or `--rev`.
A `buildFinished` trigger becomes an onEvent `build_finished` effect, evaluated from `main` and delivered for builds matching its `when` conditions.
These conditions select builds rather than authorize anyone, since nixbot's CI approval (`prApproval`) holds a pull request from outside the repository until a maintainer approves it.
The generated script for a `main` trigger starts with a fail-closed guard that refuses to run unless nixbot's identity token says the event is a push to `refs/heads/main`; any other run is skipped with exit 0 before a secret is read.
It then exports the trigger's declared secrets, and only those, and execs the program, appending `--rev <commit>` for `main` triggers.

Programs that report a GitHub check run (`deploy-docs pull-request` for `docs-preview`, `release-packages plan` for `release-plan`) share the `github-check-run` program (`modules/apps/ci/github-check-run.{nix,sh}`): `create --repo <owner/name> --name <check> --head-sha <sha>` prints the new `in_progress` check run's id, and `complete --repo <owner/name> --id <id> --conclusion <success|neutral|failure> --title <title> --summary <summary> [--details-url <url>]` completes it, both authenticated with nixbot's forge token (`GITHUB_FORGE_TOKEN`).

nixbot does not guarantee the order in which it delivers pull request events, and a fast merge can deliver `pull_request_closed` before the `pull_request` event for the last green head.
Both pull request modes therefore check, after creating their check run and before acting, that the pull request is still open at the event's head commit.
They do so with the shared `github-pull-request` program (`modules/apps/ci/github-pull-request.{nix,sh}`).
Its command `state --repo <owner/name> --number <n> --head-sha <sha>` prints `current` (open at that head), `closed` (closed or merged), or `superseded` (open at a different head), and exits 1 on an API or argument failure.
A mode whose pull request is not `current` completes its check run as `neutral` and exits 0 without acting; a failed lookup fails the run.

### docs

Runs the `deploy-docs` program on each of its three triggers: production deploys on `main`, and a Cloudflare Preview per pull request, deleted when the pull request closes.

| Attribute | Value |
|-----------|-------|
| Program | `deploy-docs` |
| Rehearsal | `deploy-docs-rehearsal` |
| Secrets | `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID` on each trigger |

| Trigger | nixbot effect | Program | Lock | Forge token |
|---------|---------------|---------|------|-------------|
| `main` | `onPush.default.outputs.effects.docs` | `deploy-docs production --rev <commit>` | `deploy-docs` | No |
| `pullRequest` | `onEvent.pull_request.docs` | `deploy-docs pull-request` | `docs-preview-{pr}` | Yes |
| `pullRequestClosed` | `onEvent.pull_request_closed.docs` | `deploy-docs pull-request-closed` | `docs-preview-{pr}` | No |

**`main`:** deploys the nix-built docs payload's assets to production with `cf deploy`, and exits 0 without deploying when `main`'s head is no longer its commit.
Local equivalent: `just docs deploy-production`.

**Production URL:** `https://infra.cameronraysmith.net`

**`pullRequest`:** evaluated from `main`, it first confirms the pull request is open at the event's head commit, and otherwise completes `neutral` ("Docs preview skipped") and logs `DEPLOY-DOCS-PREVIEW: skipped (<closed|superseded>)` without fetching or deploying anything.
It then fetches the pull request's already-built docs store path from nixbot's API instead of evaluating pull-request code, accepting the docs attribute when nixbot reports it `succeeded` or `skipped_local`.
It deploys that path's assets with `cf previews deploy` as the Cloudflare Preview `pr-<number>` of the `infra-docs` Worker.
The Preview receives the Worker's Previews base configuration, and that configuration stays unset (ADR-0013).
The program previews pull requests whose head branch is in this repository and forks whose actor or author has `write` or `admin` permission (a maintainer adding any label); other forks complete `neutral` without deploying.

After the upload the program checks the pull request's state again.
If the pull request closed in the meantime, the program deletes `pr-<number>` as teardown would, logs `DEPLOY-DOCS-PREVIEW: withdrawn (closed during upload)`, and completes `neutral`, failing if the delete fails.
A head superseded during the upload keeps the Preview, which the newer head's run updates.

The program reports as the GitHub check run `docs-preview` on the head commit, which is not required and never blocks a merge.
The check run's details link is the Preview URL.
A skipped or withdrawn run completes `neutral` with the reason in its summary, and a failure carries the error in its summary.
Local equivalent: `just docs deploy-preview pr-<number>`.

**Preview URL:** `https://pr-<number>-infra-docs.sciexp.workers.dev`; a local `just docs deploy-preview` with no argument names the Preview after the current branch.

**`pullRequestClosed`:** when the pull request is closed or merged, runs `cf previews delete pr-<number> --worker infra-docs --force` and logs `DEPLOY-DOCS-PREVIEW: deleted (pr-<number>)`; a pull request that never got a Preview logs `DEPLOY-DOCS-PREVIEW: absent (pr-<number>)` and exits 0.
The shared `docs-preview-{pr}` lock makes teardown wait for an upload still in flight; it does not order the two triggers, so a `pullRequest` run that follows teardown finds the pull request `closed` and skips.

Cloudflare Previews are public, with `X-Robots-Tag: noindex` on `workers.dev`; a Worker holds at most 100 (Free) or 500 (paid) Previews of at most 100 deployments each, and Cloudflare deletes the least recently deployed Preview or oldest deployment at the limit.
A deleted Preview's URL can keep serving for hours after its deletion succeeds ([cloudflare/developer-platform#73](https://github.com/cloudflare/developer-platform/issues/73)).

### release-packages

Runs the `release-packages` program: semantic-release for each package discovered by `list-packages-json` on `main`, and a per-package release forecast on each pull request.

| Attribute | Value |
|-----------|-------|
| Program | `release-packages` |
| Rehearsal | `release-rehearsal` |

| Trigger | nixbot effect | Program | Secrets | Lock | Forge token |
|---------|---------------|---------|---------|------|-------------|
| `main` | `onPush.default.outputs.effects.release-packages` | `release-packages --rev <commit>` | `GITHUB_TOKEN` (release PAT) | `release-packages` | No |
| `pullRequest` | `onEvent.pull_request.release-packages` | `release-packages plan` | None | `release-plan-{pr}` | Yes |

**`main`:** runs semantic-release with the production plugins for each package and publishes the releases.
It exits 0 without releasing when `main` has moved past its commit, and fails for a commit outside `main`'s history.
Local equivalent: `just ci release-package <package> --dry-run` (semantic-release `--dry-run`; needs `GITHUB_TOKEN`).

**`pullRequest`:** runs on every pull request once its head has built green, forks included once CI is approved for them, and reports the GitHub check run `release-plan` on the head commit, which is not required and never blocks a merge.
It first confirms the pull request is open at the event's head commit, and otherwise completes `neutral` ("Release plan skipped") and logs `RELEASE-PLAN: skipped (<closed|superseded>)` without cloning.
On success it is titled "Release plan" and its summary is a table with columns package, last, next, and bump; the nixbot log carries one `RELEASE-PLAN: <package> <last|none> -> <next|no release>` line per package.
It completes as `failure`, with the reason in its summary, on a failed pull request state lookup, a conflict with `main`, a fetched `refs/pull/<number>/head` that differs from the event's head commit, or a package whose semantic-release run fails.
The log also shows semantic-release's `Published release <version> on <channel> channel`, which it prints even under `--dry-run` (semantic-release 25.0.9 `index.js`, line 221); the forecast publishes nothing, and the `RELEASE-PLAN` lines and the check run are its authoritative output.

The forecast analyses the pull request's commits on a simulated merge into `main` while the working tree, and so semantic-release's configuration and plugins, are `main`'s files; a pull request cannot change what the forecast runs.
It authenticates only with nixbot's installation token (contents read, checks write), never receives or reads the release PAT, and never pushes: it runs semantic-release with `--dry-run` and redirects every git network operation to a local bare clone.
`release-rehearsal` proves this machinery on a fixture; the `release-plan` check run forecasts the actual pull request.
See [Semantic Release Preview](/about/contributing/semantic-release-preview/).

### browser-evidence

Runs the `publish-evidence` program, which publishes the docs browser report nixbot already built (`checks.x86_64-linux.package-vanixiets-docs-test-e2e-report`): `run.json`, `completion.json`, each failed attempt's screenshot (`.png`), video (`.webm`), error context (`.md`), and trace (`.zip`), each checked against its type's leading bytes, and a `receipt.json`.

| Attribute | Value |
|-----------|-------|
| Program | `publish-evidence` |
| Rehearsal | `publish-evidence-rehearsal` |
| Secrets | `R2_EVIDENCE_ACCESS_KEY_ID`, `R2_EVIDENCE_SECRET_ACCESS_KEY`, `CLOUDFLARE_ACCOUNT_ID` on each trigger |

| Trigger | nixbot effect | Program | Lock | Forge token |
|---------|---------------|---------|------|-------------|
| `main` | `onPush.default.outputs.effects.browser-evidence` | `publish-evidence main --upload --rev <commit>` | `browser-evidence` | No |
| `pullRequest` | `onEvent.pull_request.browser-evidence` | `publish-evidence event --upload` | `browser-evidence` | No |
| `buildFinished` | `onEvent.build_finished.browser-evidence` | `publish-evidence event --upload` | `browser-evidence` | No |

All three triggers share the `browser-evidence` lock, so no two runs overlap on a pull request's comment and marker; a `{pr}` lock is not used because nixbot skips a `build_finished` event without a pull request whose lock names `{pr}`.
Each settled pull request build gets at most one run:

| Pull request build | Succeeded | Failed |
|--------------------|-----------|--------|
| fresh | `pullRequest` | `buildFinished` |
| reused (identical tree, no new build) | `pullRequest` | none |

A reused failed build gets no run, so the comment keeps naming the earlier build with the same tree.
Neither trigger sets `when.permission`: the trust gate is nixbot's CI approval, and bots such as Renovate, which report no permission, get evidence too.

**`pullRequest`:** delivered after every pull request build that settles succeeded, freshly built or reused, and again when the pull request is labelled.
**`buildFinished`:** delivered only for failed builds (`when.status = [ "failed" ]`), since a failing suite still leaves a report.
Both run `publish-evidence event`, which accepts `NIXBOT_EVENT_KIND` `pull_request` or `build_finished` and fetches the event's build from nixbot's API.
For a build without a pull request it uploads to the `ttl-90d` tier without a comment.
For a pull request it first checks, with a read-only credential, whether `main` has already published this exact report (its receipt exists under `ttl-90d`); if so the pull request is unaffected, and the run uploads nothing, posts no comment, and logs `PUBLISH-EVIDENCE: unaffected (report <obs> already published from main)`.
Otherwise it uploads to `ttl-30d` and posts or edits one comment through nixbot's `pr-comment` API.
The comment has the verdict and counts, the build number and revision, a link to the receipt, the retention, and a note that no identical report has been published from `main` in the last 90 days.
It also has a table of failed attempts linking each one's screenshot, video, error context, and trace (through `https://trace.playwright.dev`).
When the build was reused for a newer head, the build line adds `(reused for head <head>, same tree)` and the marker records the head.
If an earlier build of the same pull request commented and a later one is unaffected, the run replaces the comment with a superseded note and logs `PUBLISH-EVIDENCE: superseded #<number>`; it tracks this in a marker object under `ttl-30d/pr/`, because `pr-comment` can only upsert.
A failed build that stopped before producing the report (its evaluation failed, or the report or one of its dependencies failed) has nothing to publish.
The run for such a build logs `PUBLISH-EVIDENCE: no report (build <number>: <status>)`, exits 0, and supersedes an earlier comment of the pull request the same way.
When two builds of one pull request finish out of order, the one that finishes last decides the comment.

The report's output path is input-addressed, so a dependency bump in the site's closure is affected even when its screenshots are pixel-identical to `main`'s.
`vanixiets-docs-deps` is built from the whole workspace `bun.lock`, so a dependency change in another workspace package, such as `@vanixiets/evidence-worker`, currently counts as affecting the docs report; per-application dependency derivations would remove that.
Each further application would get its own report derivation per (project, kind), judged independently; the program's single report attribute is the extension point.

**`main`:** nixbot sends no `build_finished` for a reused build, so this trigger looks up the highest-numbered build of `<commit>` through nixbot's builds API.
A landing usually fast-forwards `main` to a commit nixbot built, but a merge-queue batch can reuse its pull request's build of the same tree, leaving no build of the batch commit.
In that case the trigger reads the commit's tree from the GitHub API and takes the newest non-cancelled build of that tree among nixbot's newest 200 builds, the build nixbot reused.
It publishes that build's report to `ttl-90d`, without a comment.

Objects go to the R2 bucket `sciexp` under `projects/vanixiets/browser-evidence/<tier>/v1/<obs>/`, where `<obs>` is derived from the report's attribute and Nix output path only.
So every build with the same report writes the same keys, and each tier receives a report at most once.
An identical existing receipt (schema version 3) logs `PUBLISH-EVIDENCE: unchanged`, and a different one fails as a conflict.
Each run signs 15-minute temporary credentials with the R2 token, read-write on its own tier's prefix and, for a pull request, read-only on `ttl-90d/`, so a pull request run cannot write into `main`'s tier.
The run reads `NIXBOT_API_URL` and `NIXBOT_API_TOKEN` from nixbot rather than the secrets schema.
The run log prints `PUBLISH-EVIDENCE: published|unchanged (report <obs>, passed=<bool>)`, `PUBLISH-EVIDENCE: uploaded <url>` when the run wrote the receipt, `PUBLISH-EVIDENCE: unaffected (report <obs> already published from main)`, `PUBLISH-EVIDENCE: no report (build <number>: <status>)` for a failed build that produced none, and, for a pull request, `PUBLISH-EVIDENCE: commented #<number>` or `PUBLISH-EVIDENCE: superseded #<number>`.

**Evidence URL:** `https://evidence.vanixiets.net/vanixiets/browser-evidence/<tier>/v1/<obs>/<file>` (the object key after `projects/`), served read-only by the Worker `sciexp-evidence` (`packages/evidence-worker/`, deployed with wrangler): GET and HEAD, `.png`, `.json`, `.webm`, `.zip`, and `.md` only, no listing; `.zip` traces are downloads that `https://trace.playwright.dev` alone may fetch cross-origin.
Bucket lifecycle rules delete `ttl-30d` objects after 30 days and `ttl-90d` objects after 90 days.
nixbot runs event effects from the default branch, so a pull request that changes this effect or `publish-evidence` is first exercised after it lands.
nixbot posts no forge status for event effects, so a failed `pullRequest` or `buildFinished` run shows only in nixbot's effect log and never blocks a merge; a failed `main` run fails `nixbot/effects` on the `main` push.
The comment needs nixbot's GitHub App to hold `Pull requests: Read and write`; nixbot caches installation tokens for 48 minutes (`nixbot/nixbot/forge/github.py:153-154`), so a permission change takes effect after the cached token expires or nixbot restarts.
Local equivalent: `nix run .#publish-evidence -- event --out <dir>` with nixbot's event variables set, which stages the bundle without uploading.

### flake-update

Runs the `flake-update` and `flake-update-nixpkgs` programs, which refresh each flake input that tracks a branch on its own branch and pull request, as the GitHub App `vanixiets-flake-updater`.

| Attribute | Value |
|-----------|-------|
| Programs | `flake-update`, `flake-update-nixpkgs` |
| Rehearsal | `flake-update-rehearsal` |

| Trigger | nixbot effect | Program | Secrets | Lock | Forge token |
|---------|---------------|---------|---------|------|-------------|
| `schedule` (Saturday, 08:00 UTC; checkout) | `onSchedule.flake-update.outputs.effects.flake-update` | `flake-update` | `FLAKE_UPDATER_APP_ID`, `FLAKE_UPDATER_PRIVATE_KEY` | `flake-update` | No |
| `schedule` (Saturday, 09:00 UTC; checkout) | `onSchedule.flake-update-nixpkgs.outputs.effects.flake-update-nixpkgs` | `flake-update-nixpkgs` | `FLAKE_UPDATER_APP_ID`, `FLAKE_UPDATER_PRIVATE_KEY` | `flake-update` | No |

Every pull request of both effects edits `flake.lock`, and the `nixpkgs` pull request opens an hour after the others, so once one lands the others may no longer apply to `main`.
Each run rebuilds its `update-<input>` branches from the current `main` and force-pushes each one that differs from its branch on GitHub, so a pull request stays on the `main` of its last run until the next Saturday.
To bring the pull requests up to date sooner, run `nbo schedule run flake-update flake-update -f`, or `nbo schedule run flake-update-nixpkgs flake-update-nixpkgs -f` for `nixpkgs`, rather than changing the schedule.

Each run signs a JWT with the App's key, looks up the App's installation on the repository and mints a one-hour installation token restricted to that repository with `contents` and `pull_requests` write.
It then runs nixbot's `flakeUpdate` script with `perInput = true` and that token, and revokes the token on exit.
For each input it takes it rebuilds `update-<input>` from `main`, runs `nix flake update <input> --commit-lock-file`, pushes when the result differs from the branch on GitHub, and opens the pull request `Update <input>`; commits carry the author and committer `vanixiets-flake-updater[bot]`.
`flake-update` takes every root input of `main`'s `flake.lock` except `playwright-web-flake` and `nixpkgs`; `flake-update-nixpkgs` takes `nixpkgs` alone, since a `nixpkgs` update can change stdenv and rebuild everything the hosts build.
Green pull requests merge by themselves through gitea-mq, except the `nixbot` input's, which a person enqueues; see [Which updates merge by themselves](/about/contributing/ci-cd-setup/#which-updates-merge-by-themselves).
nixbot posts no forge status for a scheduled run; a failed run shows in its effect log.
Run one now with `nbo schedule run flake-update flake-update -f` or `nbo schedule run flake-update-nixpkgs flake-update-nixpkgs -f`; see [CI/CD Setup](/about/contributing/ci-cd-setup/#flake-update) for the credential handling and these effects' trust boundary.

## Dependency updates

Renovate's unit on magnetite is switched off, because it writes to the public repository, which is written from `sciexp/orbifold`.
When it is on, it runs every hour at 17 minutes past, as the GitHub App `vanixiets-renovate`.
It then opens pull requests that nixbot builds like any other; see [CI/CD Setup](/about/contributing/ci-cd-setup/#dependency-updates) for its task chains and flake-input split, and [which of them merge by themselves](/about/contributing/ci-cd-setup/#which-updates-merge-by-themselves).
The flake inputs that track a branch are left to the scheduled [`flake-update` and `flake-update-nixpkgs` effects](#flake-update), which do not run either while nixbot's project for the public repository is disabled.

Renovate also discovers new versions for every `pkgs/by-name/<package>/pin.json` and opens one pull request a week for those a person raises, and for each other package one on the branch `renovate/<package>`, whose commit carries what `nix run .#realize-pin -- <package> <version>` wrote in the same branch.
The others open at any hour of any day once the release is three days old, at most 4 per hour, with no limit on how many are open.
Two limits hold that hourly bound: `prHourlyLimit: 4`, shared with Renovate's other pull requests, and `prCommitsPerRunLimit = 4` with one run per hour.
The Monday and Thursday window first decided was superseded on 2026-11-25.
greptimedb-bin waits for approval on Renovate's Dependency Dashboard.
`just nix update-package <package> <version>` realizes a version by hand; packages without a pin keep their `update.sh`, or have no updater.
See [CI/CD Setup](/about/contributing/ci-cd-setup/#package-pins) for the pin rule, the limits and this capability's trust boundary, and [Bumping a package](/development/operations/bump-procedure/) for the review.

| Unit | Purpose | Local equivalent |
|------|---------|------------------|
| `renovate.service` (timer `renovate.timer`) | Update dependencies in `modules/lib/renovate-rules.json`'s scope, running each update's post-upgrade tasks in the same commit | `systemctl start renovate.service` and `journalctl -u renovate.service` on magnetite |
| `checks.x86_64-linux.renovate-allowed-commands` | Every post-upgrade task command is on the instance's allowlist, the realize-pin task rendered with every pin's name and version | `nix build .#checks.x86_64-linux.renovate-allowed-commands` |
| `checks.<system>.pin-realized` (x86_64-linux, aarch64-darwin) | Every `pin.json` has a `realizedVersion` equal to its `version`, so a version whose realization did not complete fails | `nix build .#checks.aarch64-darwin.pin-realized` |
| `checks.x86_64-linux.pin-contract` | Every package pin evaluates against the pin type, with valid and malformed fixtures | `nix build .#checks.x86_64-linux.pin-contract` |
| `checks.x86_64-linux.realize-pin-tests` | realize-pin's strict basedpyright run and its offline tests with fake capabilities | `nix build .#checks.x86_64-linux.realize-pin-tests` |

## GitHub Actions workflows

Both remaining workflows run on manual dispatch only; no ruleset requires them.
The repository has none of the secrets they name.

### Test Cluster (`test-cluster.yaml`)

The `integration` job runs the k3d integration tests on a clean Ubuntu runner (locally `nix develop .#kubernetes -c just k3d integration-ci`).
It uses per-job content-addressed caching; see [ADR-0016](/development/architecture/adrs/0016-per-job-content-addressed-caching/).
To force re-execution, dispatch with `force_run: true`.
It stops before the cluster gets its secrets until `SOPS_AGE_KEY`, the `&k3d-local` identity of `.sops.yaml`, is set as a secret of the repository; the local run takes it from the environment.

### Container Images (`containers.yaml`)

Discovers the container images from the flake, builds each for every target (locally `nix build .#<container>Container-<target>`), and pushes the manifests when dispatched with `push: true`.
Without `CACHIX_AUTH_TOKEN` it reads the binary cache and writes nothing to it.

## Running CI locally

```bash
# Build the Linux checks nixbot builds (routed to magnetite from darwin)
just check-fast auto off x86_64-linux

# Checks for the current system
just check-fast

# Full nix flake check (the VM tests are under vmTests and are not part of it)
just nix check

# Rehearse the effect programs and the interpreter's generated scripts against stubs
nix build .#checks.x86_64-linux.deploy-docs-rehearsal
nix build .#checks.x86_64-linux.release-rehearsal
nix build .#checks.x86_64-linux.effects-interpreter
nix build .#checks.x86_64-linux.publish-evidence-rehearsal
nix build .#checks.x86_64-linux.flake-update-rehearsal

# Test the docs package
just docs test-package docs
just docs test
just docs linkcheck

# Preview a release (semantic-release --dry-run with the production plugins)
GITHUB_TOKEN="$(gh auth token)" just ci release-package docs --dry-run

# Deploy HEAD as the Cloudflare Preview named after the current branch
just docs deploy-preview

# Inspect Cloudflare state (newest first, default limit 10)
just docs deployments
just docs versions
just docs tail
```

## Troubleshooting

**nixbot/nix-build fails:** rebuild the named check locally with `nix build -L .#checks.<system>.<name>`.
To repeat a build that failed for a temporary reason, such as a browser test that timed out on a busy Mac, sign in to nixbot and restart it there; that takes write access to the repository.
A new commit repeats it only if its files differ, because nixbot reuses the result of an identical tree, a failed one included.

**nixbot/effects fails on a pull request:** one of the effect dependencies failed to build, usually a rehearsal.
Build `deploy-docs-rehearsal`, `release-rehearsal`, or `publish-evidence-rehearsal` with `-L` to see the program output against the stubs.

**The browser-evidence run fails:** its log names the step.
`evidence unavailable` means the build should have a report but has no realisable one (a failed build that never produced it logs `no report` and succeeds instead).
`conflict` means another receipt already holds that key, and an upload or comment failure names the key or HTTP status.
A rerun is idempotent: it finds the same receipt and logs `unchanged`.
A comment the GitHub API refuses can mean nixbot's GitHub App lacks `Pull requests: Read and write`; after granting it, wait out nixbot's 48-minute installation token cache or restart nixbot before rerunning.

**The docs-preview check run fails:** its summary carries the error, for example a docs attribute that did not build or a failed Preview deploy.

**The release-plan check run fails:** its summary names the reason; for a conflict with `main`, rebase the pull request; for a failed package, the summary carries the tail of that package's semantic-release output.

**A closed pull request's Preview still serves:** Cloudflare can keep serving a deleted Preview's URL for hours ([cloudflare/developer-platform#73](https://github.com/cloudflare/developer-platform/issues/73)); the `docs` effect's `pull_request_closed` run log shows whether `deploy-docs` logged `DEPLOY-DOCS-PREVIEW: deleted`.

**An effect on `main` reports superseded:** a newer commit landed on `main` before the run started; the run for that commit does the work.

**GitHub Actions logs:**

```bash
gh run list --workflow test-cluster.yaml --limit 1
gh run view <run-id> --log-failed
```

## See also

- [CI/CD Setup](/about/contributing/ci-cd-setup/) - Gating, effects, and secrets
- [Testing Guide](/about/contributing/testing/) - How to run tests and testing philosophy
- [Test Harness Reference](/development/traceability/test-harness/) - CI-local parity matrix
- [Justfile Recipes](/reference/justfile-recipes/) - Local recipe reference
- [CI Philosophy](/development/traceability/ci-philosophy/) - Design principles
- [Troubleshooting CI Cache](/development/operations/troubleshooting-ci-cache/) - Cache issues
