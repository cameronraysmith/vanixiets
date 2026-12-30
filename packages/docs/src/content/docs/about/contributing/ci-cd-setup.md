---
title: CI/CD Setup
description: How nixbot builds, checks, and deploys vanixiets, and why deploy secrets are held only by code from main
sidebar:
  order: 6
---

vanixiets builds on [nixbot](https://github.com/Mic92/nixbot) running on magnetite, lands changes through the gitea-mq merge queue, and deploys through hercules-ci-style effects.
The repository has no GitHub Actions workflows.

nixbot builds vanixiets's checks in `sciexp/orbifold`, from which the public repository is written.
It builds the same checks in the public repository, for each publication and for each pull request there (`flake.lib.nixbotProjects`).
It runs no effect there: none is enabled in `modules/effects/vanixiets/effects.nix`, and magnetite's nixbot refuses an effect of a repository without a secrets file, which this one has not.
What this page says of effects holds once they are enabled.

## The rule: secrets are only held by code from main

Effects are the only CI programs that receive deploy secrets (the Cloudflare API token, the GitHub release token, the R2 token for browser evidence, and the flake updater App's key).
onPush effects run only for pushes to `main`, onEvent effects, including `build_finished`, are always evaluated from `main`, and onSchedule effects are evaluated and run from `main`'s tip, so the code that holds a secret has always already been reviewed and landed.
Secrets are declared per trigger, so a pull request trigger receives only the secrets it declares: the `release-packages` pull request trigger declares none.

An effect contains no behaviour of its own.
Each effect is a data entry naming a program, and every behaviour lives in that program, which a hermetic rehearsal check runs against stubs.
There is no separate dry-run implementation of an effect; pre-merge confidence comes from those rehearsals.

## Gating

`nixbot.toml` at the repository root sets:

```toml
attribute = "checks"
effects_on_pull_requests = false
```

nixbot reads the effects gating keys from the default branch, never from the ref being built, so a pull request cannot grant itself effects.
With `effects_on_pull_requests = false` and `effects_branches` left at its empty default:

- a push to `main` runs the onPush effects;
- no pull request runs its own onPush effects, whether it comes from a fork or from a branch in this repository;
- a push to any other branch, including a merge-queue batch branch, runs no effects.

The comments in `nixbot.toml` cite the nixbot functions that implement each rule.

## What pull requests and merge-queue batches run

A pull request or batch build evaluates and builds `checks`, scoped by `evalSystems` in `modules/nixos/nixbot.nix` to `checks.x86_64-linux` and `checks.aarch64-darwin`; aarch64-linux is never evaluated.
The darwin checks, the `darwin-<host>` machine checks included, are required like every other check: magnetite dispatches them to stibnite, which builds them on battery or AC at Background QoS.
A failed darwin attribute fails the build, and so does a darwin attribute no Mac could build, so with stibnite asleep or unreachable nothing lands.
In an emergency, `attribute = "checks.x86_64-linux"` in `nixbot.toml` restricts nixbot to the Linux checks from the first commit that carries it, with no deploy.

For each enabled onPush effect gated off on that ref, nixbot builds the effect's dependencies as a check and still posts the `nixbot/effects` status.
Where that context is required, it is therefore satisfied without running anything that reads a secret.

The required contexts in the public repository are `nixbot/nix-eval` and `nixbot/nix-build`.
`nixbot/effects` is not among them, because nixbot reports it only for a flake that has effects; `sciexp/orbifold` has some and requires it.
Two active default-branch rulesets gate it: ours requires those two; the App's requires `gitea-mq`, which it posts only after enqueue.
`checks.x86_64-linux.nixbot-wiring` keeps them required (`modules/checks/README.md` §Gated checks that need no runtime host).

A commit whose effect definitions do not evaluate gets a failed `nixbot/effects`; the error is on the build's page in nixbot.

A commit with the same tree as one nixbot is still building shares that build and waits for its results, and nixbot keeps the waiting commits in memory only.
If nixbot restarts before the effects have settled, a waiting merge-queue batch commit never gets `nixbot/effects`, and the queue stands still on that batch although the build on nixbot's page is green.
Take the pull request out of the queue with `gh pr merge <PR> --disable-auto` and put it back with `gh pr merge <PR> --auto --rebase`; for a stack, remove the `merge-queue` label from its topmost pull request and add it again.
A new batch commit with the same tree reuses the finished build and gets all three statuses; one with another tree is built.

### Rehearsals

Each effect lists the rehearsal checks for its program among its inputs, so every pull request and batch builds them as part of the required `nixbot/effects` gate:

- `checks.<system>.deploy-docs-rehearsal` runs every `deploy-docs` mode (`production`, `preview`, `pull-request`, `pull-request-closed`, `versions`, and `deployments`) against a stub cf.
  The stub also executes each invocation with the real pinned cf and the identical argv, so an argv cf would reject fails the check.
  It executes `deploy` with `--dry-run`, and `previews deploy`, `previews delete`, `workers versions list`, and `workers deployments list` against a loopback fake Cloudflare API.
  The check covers:
  - the superseded production run, and a build whose Worker settings bind a KV namespace;
  - the untrusted `--payload` hardening, including symlink refusal and a payload `cloudflare.config.ts` that never runs;
  - the pull request trust rule: a same-repository bot pull request, and fork pull requests with a writer as actor or author, get a preview, an untrusted fork is skipped as `neutral`, and a missing `isFork` fails;
  - `succeeded`, `skipped_local`, failed, and missing docs attributes, a malformed event, a failed deploy, and the `docs-preview` check-run lifecycle;
  - a pull request found closed or superseded before the upload, which is skipped without any Cloudflare or nixbot API request;
  - a pull request closed during the upload, whose Preview is withdrawn;
  - a failed pull request state lookup;
  - teardown of an existing Preview, of one that never existed, and a failed delete;
  - `--limit` truncation of the listings;
  - missing secrets failing before any network call.
- `checks.<system>.release-rehearsal` runs `release-packages --rev` with the production semantic-release plugin list against a local git fixture and a stub GitHub API.
  These runs include the floating major and minor tags from `semantic-release-major-tag`, a superseded rev that main has moved past, and a diverged rev outside main's history.
  The check also runs `release-packages plan` on fixture pull requests through the installation-token path, and asserts that a forecast leaves the fixture remote's tags and refs untouched and creates no release.
  The `plan` runs cover:
  - a minor, a major, and no bump;
  - a pull request that edits the release configuration (forecast from main's configuration, its plugin never run);
  - a closed or superseded pull request, which is skipped without cloning;
  - a failed pull request state lookup, a merge conflict, a head mismatch, and a missing forge token;
  - a release PAT in the environment that is never used.
- `checks.<system>.publish-evidence-rehearsal` runs `publish-evidence event` and `publish-evidence main` against a loopback nixbot API, a chroot store, a stub comment endpoint, and a stub S3 endpoint.
  The S3 endpoint verifies the temporary credentials' JWT claims and SigV4 signature, refuses writes under a read-only credential, and refuses keys outside each credential's prefix.
  The check covers:
  - report selection and validation;
  - a `main` upload to `ttl-90d` with the receipt last and create-only, and a later `main` build with the same report that uploads nothing;
  - `main` mode's lookup failures (a commit with no build, a missing `NIXBOT_API_URL`, and a missing or non-`main` `--rev`);
  - an unaffected pull request whose report `main` already published, which uploads and comments nothing;
  - an affected pull request uploaded to `ttl-30d` with a comment and marker, its retry, and a second build with the same report;
  - the same affected run delivered as a `pull_request` event;
  - a reused build whose comment names the head it was reused for and whose marker records it;
  - a reused build that returns to `main`'s report and supersedes the comment;
  - a rejected event kind such as `pull_request_closed`;
  - a refused comment, a corrupted remote receipt, and a failed upload;
  - a pull request that returns to `main`'s report and supersedes its comment, also without an API token and with a malformed marker;
  - credential confinement, including that no pull request run writes into `ttl-90d`;
  - a build without a pull request;
  - a failing baseline probe;
  - missing R2 secrets;
  - the parent secret's absence from every request.
- `checks.<system>.flake-update-rehearsal` runs the `flake-update` and `flake-update-nixpkgs` programs, built by the same function as production with only a stand-in `nix`, against a fake GitHub on loopback with a test App key generated in the build.
  The fake GitHub serves its API itself, and git's smart HTTP protocol through `git http-backend`.
  The check runs two rounds over a lock with `nixbot`, `nixpkgs`, `playwright-web-flake`, `systems` and `utils`, each running `flake-update` and then `flake-update-nixpkgs`.
  - Every run of the two rounds must sign a JWT the fake forge verifies against the test key and App id, and mint a token restricted to the repository and to `contents` and `pull_requests` write.
    It must make every later API and git request with that token and never with the checkout's, and revoke the token at exit.
  - In the first round `flake-update` must leave `update-nixbot`, `update-systems` and `update-utils` one commit ahead of `main`, authored and committed by the App's bot user, with a pull request each and no `update-nixpkgs` or `update-playwright-web-flake`.
    Then `flake-update-nixpkgs` must add `update-nixpkgs` the same way and update no other input.
    Auto-merge must be requested for each of these pull requests except `update-nixbot`'s.
  - The second round must change no branch head.
  - An installation lookup answering 404 must fail the run with no push and no pull request call.
  - After every run no file in the checkout, its git objects, the forge or `$HOME` may hold a line of the key, and the program's private directory must be gone.
    While nixbot's script runs, no `FLAKE_UPDATER_*` variable or file may hold the key.

The `docs` effect lists `deploy-docs-rehearsal`, `release-packages` lists `release-rehearsal`, `browser-evidence` lists `publish-evidence-rehearsal`, and `flake-update` and `flake-update-nixpkgs` list `flake-update-rehearsal`.
The rehearsals run the real programs without a token or network access, so a change that breaks the release, deploy, preview, or teardown path fails before it reaches `main`.

`checks.<system>.effects-interpreter` covers the one piece of code between nixbot and a program: the script the interpreter generates for each effect trigger.

### Docs previews

The `docs` effect's pull request trigger deploys each pull request's docs as a Cloudflare Preview, and its pull-request-closed trigger deletes that Preview; see [docs](#docs) below.
The preview reports as the `docs-preview` check run, which is not a required context and never blocks a merge.

### Release plan

The `release-packages` effect's pull request trigger forecasts, per package, what semantic-release would publish if the pull request landed, and reports it as the `release-plan` check run on the head commit; see [release-packages](#release-packages) below.
It is not a required context and never blocks a merge.

### Fork pull requests

nixbot's `prApproval` (configured in `modules/nixos/nixbot.nix`) is enabled and holds pull requests from authors outside the `OWNER`, `MEMBER`, and `COLLABORATOR` associations until somebody approves CI for them.
Pull requests whose head branch lives in this repository are always trusted, bots included, since pushing that branch already required write access.
**Never press Approve on one: the approval holds for all later commits of the pull request, not only for the one you read.**
Read the commit, and bring it into `sciexp/orbifold`, the repository that vanixiets is written from, where the checks run on what was read.

## Landing

A person changes vanixiets in `sciexp/orbifold`, below `platform/vanixiets`, and proposes the change there with `just commits propose`.
The public repository is written from there.
Renovate opens its pull requests in the public repository, and the merge queue lands them there.
`just member sync vanixiets` then brings them back into `sciexp/orbifold`; until that has landed, no commit made there is published.

In a repository that the queue serves, a change reaches `main` through a pull request and the merge queue, gitea-mq:

1. nixbot builds the checks of the pull request.
2. Once they are green and the pull request is enqueued, gitea-mq tests it in a batch with others.
3. When the batch is green, `main` moves to the tested commit. A pull request that conflicts or fails leaves the queue.
4. nixbot runs the effects, which are the deploys and releases.

To land a pull request, enqueue it once; its checks may still be running.

- **A pull request on its own:** `gh pr merge <PR> --auto --rebase`.
- **A stack registered with GitHub:** put the label `merge-queue` on the topmost pull request that should land. Never switch auto-merge on for a member of a stack, because it could then be queued against its parent branch instead of `main`.

`just publish` refuses in a checkout of the public repository (`pkgs/by-name/vanixiets-publish/README.md`).

Enqueuing is the permission to merge.
An approval on GitHub does not land anything.
Mergify lands nothing either: `.github/mergify.yml` only assigns each pull request to its author and approves the owner's own when they carry the label `author-approved`.

gitea-mq tests batches of queued pull requests and lands a batch by fast-forwarding `main` to the exact tested commit.
Landing runs through gitea-mq at https://mq.scientistexperience.net, App id 4875422, which serves `sciexp/orbifold`, `sciexp/ironstar` and `sciexp/vanixiets`, with `batchMax = 20` and `skipQueueIfUpToDate = true` (`modules/nixos/gitea-mq.nix`).
That page answers only devices in the fleet's private tincr network, so the link of the `gitea-mq` check on a pull request shows everybody else a refusal; the check's own text on GitHub gives the state of the queue entry.
A Mac or NixOS host gets the refusal too until its next activation after the page became private, which gives it the page's private address, and a phone gets it whenever it is not connected to that network.
From outside, the server accepts only GitHub's deliveries, `POST /webhook/github`, whose signature gitea-mq checks (`modules/lib/web-services.nix`).
`gh-queue-open-prs` evaluates every open PR against the ruleset-derived required set and enqueues the green ones in bulk; `gh-queue-open-prs -n` reports without acting.
`gh-queue-open-prs -R sciexp/vanixiets --only 12 15` enqueues these two and no other, and nothing when one of them is not open or not green.
It switches auto-merge on, so the repository has to allow it.
It does not serve `sciexp/orbifold`, where `just commits propose` judges the commits and enqueues them.
The resulting push to `main` reuses the batch's build, and nixbot then runs the effects for that commit.

A batch forms once the queue has settled: 15 seconds with no new enqueue (`GITEA_MQ_BATCH_SETTLE`, a local patch in `modules/nixos/gitea-mq-batch-settle.patch`), at once when 20 pull requests are queued (`batchMax`), and at most 2 minutes after the oldest queued pull request (`GITEA_MQ_BATCH_SETTLE_MAX`).
So pull requests enqueued together, such as one `gh-queue-open-prs` run, share one build instead of the first one forming a batch of its own.
A pull request that does not merge cleanly onto the batch is ejected while the batch is built, and gitea-mq removes its auto-merge; it re-enters the queue only when enqueued again.

Batches can land in quick succession, so an effect may start after `main` has already moved past the commit it was built for.
The production deploy and the release handle this the same way: a `lock` orders runs across builds, and the program exits 0 without acting when its `--rev` is no longer `main`'s head, leaving the work to the run for the newer commit.
The `browser-evidence` effect does not skip a superseded commit: evidence for each landed commit is kept under its own build's keys, and its lock only serialises runs.

## Effects

Effects are data.
`modules/effects/vanixiets/effects.nix` declares them as entries of the flake option `vanixiets.effects.<name>`, each naming its program, its rehearsals, and its `triggers`.
An entry has at least one of the triggers `main`, `pullRequest`, `pullRequestClosed`, `buildFinished`, and `schedule`, and each trigger sets the program's literal arguments, the secrets it reads, its lock, and whether it receives nixbot's forge token.

One interpreter, `modules/effects/vanixiets/registry.nix`, turns each trigger into a nixbot effect: `main` into `herculesCI.onPush.default.outputs.effects.<name>`, `pullRequest` into `herculesCI.onEvent.pull_request.<name>`, `pullRequestClosed` into `herculesCI.onEvent.pull_request_closed.<name>`, `buildFinished` into `herculesCI.onEvent.build_finished.<name>`, and `schedule` into the schedule `herculesCI.onSchedule.<name>` with the one effect `outputs.effects.<name>`.
A `schedule` trigger carries its UTC `when` (`minute`, `hour`, `dayOfWeek`, `dayOfMonth`) and whether the run gets nixbot's pushable checkout of `main` (`checkout`); nixbot registers schedules after a green non-pull-request build of `main` and runs each occurrence from `main`'s tip, and `nbo schedule run <name> <name> -f` starts one by hand.
A `buildFinished` trigger also carries nixbot's delivery conditions (`when`), such as the build statuses it is delivered for.
These conditions select builds rather than authorize anyone.
The trust gate for pull request builds is nixbot's CI approval (`prApproval` in `modules/nixos/nixbot.nix`), which holds a pull request from outside the repository; nobody approves one ([Fork pull requests](#fork-pull-requests)).
The script the interpreter generates for each trigger does three things, in order:

1. for `main` triggers, runs the fail-closed guard (`mainOnlyGuard` from `modules/lib/effect-run-context.nix`), which asks nixbot for an identity token and refuses to run unless the token says the event is a push to `refs/heads/main`.
   Any other run is skipped with exit 0 before a secret is read, and a missing or unreadable token fails the effect;
2. exports each secret the trigger declares, failing with a specific error on the first one that is absent, null, or empty;
3. execs the program with the trigger's arguments, followed by `--rev <commit>` for `main` triggers.

`checks.<system>.effects-interpreter` renders synthetic entries with every trigger kind through the same function and runs the generated scripts against stubs.
It asserts:

- the guard's skip on a non-main run;
- the exported secrets, and that a trigger never receives another trigger's secrets;
- the failure on a missing secret;
- the forge token of each trigger;
- the exact argv the program receives, including `--rev` for `main` only.

The check also pins the `onSchedule` output, an entry's `when`, checkout request and absence of an identity-token audience.

Programs that report a GitHub check run share one program for it, `github-check-run` (`modules/apps/ci/github-check-run.{nix,sh}`, also `apps.github-check-run`).
`github-check-run create --repo <owner/name> --name <check> --head-sha <sha>` creates an `in_progress` check run and prints its id; `github-check-run complete --repo <owner/name> --id <id> --conclusion <success|neutral|failure> --title <title> --summary <summary> [--details-url <url>]` completes it.
It authenticates with `GITHUB_FORGE_TOKEN` and fails on any non-2xx response; `deploy-docs pull-request` and `release-packages plan` both call it, and both complete their check run from an exit trap that never masks the program's exit status.

nixbot does not guarantee the order in which it delivers pull request events, and each event's payload describes the pull request as it was when the event was delivered, not when the effect runs.
A fast merge can deliver `pull_request_closed` before the `pull_request` event for the pull request's last green head, so both pull request modes check the pull request's live state before acting, with the shared `github-pull-request` program (`modules/apps/ci/github-pull-request.{nix,sh}`, also `apps.github-pull-request`).
`github-pull-request state --repo <owner/name> --number <n> --head-sha <sha>` reads the pull request from the GitHub API with `GITHUB_FORGE_TOKEN` and prints one word: `current` when it is open and its head is `<sha>`, `closed` when it is closed or merged, and `superseded` when it is open at a different head.
An API or argument failure exits 1.
A mode that finds its pull request anything but `current` completes its check run as `neutral` and exits 0 without acting.

### docs

The `docs` effect runs the `deploy-docs` program on all three triggers:

| Trigger | nixbot effect | Program | Lock |
|---------|---------------|---------|------|
| `main` | `herculesCI.onPush.default.outputs.effects.docs` | `deploy-docs production --rev <commit>` | `deploy-docs` |
| `pullRequest` | `herculesCI.onEvent.pull_request.docs` | `deploy-docs pull-request` | `docs-preview-{pr}` |
| `pullRequestClosed` | `herculesCI.onEvent.pull_request_closed.docs` | `deploy-docs pull-request-closed` | `docs-preview-{pr}` |

`deploy-docs production` deploys the static assets of the nix-built `vanixiets-docs` payload with `cf deploy` to 100% of production traffic, with the Worker settings `packages/docs/cloudflare.config.ts` gave the build, after checking that they name the `infra-docs` Worker and its custom domain and bind nothing but the assets.
It leaves the domain itself as Cloudflare has it, so its token needs no right to a zone; a changed domain is set by hand.
It skips with exit 0, logging `DEPLOY-DOCS-ACTION: superseded`, when `main`'s head is no longer its commit.

The two pull request triggers are onEvent effects: nixbot evaluates them from `main`, never from the pull request, so pull-request code never holds their secrets.
On a pull request event, `deploy-docs pull-request`:

1. creates an `in_progress` GitHub check run named `docs-preview` on the pull request's head commit with `github-check-run`, using nixbot's forge token;
2. asks `github-pull-request state` whether the pull request is still open at the event's head commit; when it is `closed` or `superseded`, it completes the check run as `neutral` ("Docs preview skipped", "pull request #<number> is <state>; no preview"), logs `DEPLOY-DOCS-PREVIEW: skipped (<state>)`, and exits 0 without fetching or deploying anything, and a failed state lookup fails the run;
3. decides whether to trust the pull request from the event's `pullRequest.isFork`, `actor.permission`, and `pullRequest.author.permission`:
   - a pull request whose head branch is in this repository is trusted, bots included, since pushing that branch already required write access;
   - a fork is trusted only when the actor or the author has `write` or `admin`, so a maintainer previews a fork by adding any label to it;
   - an untrusted fork completes the check run as `neutral` ("Docs preview skipped", naming the reason and that remedy) and exits 0 without fetching or deploying anything;
   - an event without a boolean `isFork` fails;
4. fetches the pull request's nixbot build from nixbot's API, without evaluating any pull-request code, and requires the build to have succeeded and its `checks.x86_64-linux.package-vanixiets-docs-payload` attribute to be `succeeded` or `skipped_local` (nixbot reports a cached output as `skipped_local`);
5. deploys that payload's static assets with `cf previews deploy <assets> --preview-name pr-<number>` as the Cloudflare Preview `pr-<number>` of the `infra-docs` Worker.
   It deploys from a `cloudflare.config.ts` it writes itself, holding the Worker name, the payload's shape-checked compatibility settings and nothing else, so the payload adds no code, domain or binding.
   `cf` applies the Worker's Previews base configuration to the Preview, which is why that configuration stays unset (ADR-0013);
6. checks the pull request's state again:
   - if the pull request closed during the upload, the program deletes the Preview `pr-<number>` exactly as `pull-request-closed` does, logs `DEPLOY-DOCS-PREVIEW: withdrawn (closed during upload)`, and completes the check run as `neutral`, failing if the delete fails;
   - otherwise it completes the check run as `success` with the Preview URL, `https://pr-<number>-infra-docs.sciexp.workers.dev`, as its details link.
     It keeps the Preview when a newer head has superseded this one, since that head's run updates the same Preview.

Any failure completes the check run as `failure` with the error in its summary.

The program applies the trust rule itself because bots report no permission even when their head branch is in this repository, and a nixbot condition cannot express "same repository or a writer".
Each run for a pull request updates the same Preview, whose URL always serves its latest deployment.

When the pull request is closed or merged, `deploy-docs pull-request-closed` deletes the Preview with `cf previews delete pr-<number> --worker infra-docs --force` and logs `DEPLOY-DOCS-PREVIEW: deleted (pr-<number>)`.
A pull request that never got a Preview, such as a skipped fork or a failed build, logs `DEPLOY-DOCS-PREVIEW: absent (pr-<number>)` and exits 0.
Both pull request triggers share `lock = "docs-preview-{pr}"`, so teardown waits for an upload still in flight for the same pull request.
The lock serialises the two triggers but does not order them.
When teardown runs first, the later `pull-request` run finds the pull request `closed` and skips.
When the pull request closes while an upload is in flight, the uploading run withdraws the Preview it just uploaded.

Cloudflare applies these properties to [Previews](https://developers.cloudflare.com/workers/previews/):

- a Worker holds at most 100 Previews on the Free plan and 500 on paid plans, and a Preview holds at most 100 deployments.
  At either limit Cloudflare deletes the least recently deployed Preview or the oldest deployment to make room;
- Preview URLs are public, and their `workers.dev` URLs send `X-Robots-Tag: noindex`;
- deletion can lag: a Preview's URL has been observed to keep serving for hours after its deletion reported success ([cloudflare/developer-platform#73](https://github.com/cloudflare/developer-platform/issues/73)).

The previews are informational: a failed, skipped, or undeleted preview never blocks a merge.

`deploy-docs` owns its interface: `production --rev <sha>`, `preview --rev <sha> --name <name> [--payload <dir>]` (both with an optional `--deployed-by <name>`), `pull-request`, `pull-request-closed`, `versions [--limit <n>]`, `deployments [--limit <n>]`, and `tail`.
It sanitizes a Preview name to at most 40 lowercase letters, digits, and hyphens.
It reads only `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID` from the environment (plus nixbot's event variables and forge token in the pull request modes), and fails before any network call when a secret is missing.
`deploy-docs --help` prints the usage.

### release-packages

The `release-packages` effect runs the `release-packages` program on two triggers:

| Trigger | nixbot effect | Program | Secrets | Lock |
|---------|---------------|---------|---------|------|
| `main` | `herculesCI.onPush.default.outputs.effects.release-packages` | `release-packages --rev <commit>` | `GITHUB_TOKEN` | `release-packages` |
| `pullRequest` | `herculesCI.onEvent.pull_request.release-packages` | `release-packages plan` | none (forge token only) | `release-plan-{pr}` |

`release-packages --rev <commit>` clones the repository, checks out the commit as `main`, discovers packages with `list-packages-json`, and runs the `release` program for each, which runs semantic-release with the production plugins.
It skips with exit 0 and logs `RELEASE-PACKAGES-ACTION: superseded` when `main` has moved past its commit, and refuses a commit outside `main`'s history.
`list-packages-json` lists only packages whose `package.json` declares a non-null `release` key, so a workspace package opts in to releases explicitly; a `package.json` that fails to parse fails the run, naming the file.

`release-packages plan` runs on every pull request once its head has built green, forks included once CI is approved for them, and reports the `release-plan` check run on the head commit:

1. it creates the check run with `github-check-run`, using nixbot's forge token;
2. it asks `github-pull-request state` whether the pull request is still open at the event's head commit; when it is `closed` or `superseded`, it completes the check run as `neutral` ("Release plan skipped", "pull request #<number> is <state>; no forecast"), logs `RELEASE-PLAN: skipped (<state>)`, and exits 0 without cloning, and a failed state lookup fails the run;
3. it clones the public repository without a token, fetches `refs/pull/<number>/head`, and requires it to equal the head commit in nixbot's event;
4. it simulates the merge into `main` with `git merge-tree`, failing on a conflict, and checks out the merge commit as `main` with the index and working tree reset to `main`'s tree.
   So semantic-release analyses the pull request's commits while its configuration and plugins come from `main`'s files;
5. it runs the `release` program for each package with semantic-release's `--dry-run`, with nixbot's installation token as `GITHUB_TOKEN`, and with git's URLs for the repository rewritten to a local bare clone.
   So semantic-release's push-permission check and every other git network operation reach that clone and nothing is ever pushed;
6. it logs `RELEASE-PLAN: <package> <last|none> -> <next|no release>` per package and completes the check run as `success` with a package, last, next, and bump table, or as `failure` with the reason.

semantic-release logs `Published release <version> on <channel> channel` even under `--dry-run` (semantic-release 25.0.9 `index.js`, line 221), but the forecast publishes nothing; the `RELEASE-PLAN` lines and the check run are its output.

The release PAT is never given to this trigger and plan mode never reads it.
The forecast is informational and never blocks a merge.
See [Semantic Release Preview](/about/contributing/semantic-release-preview/) for reading the forecast and previewing a release locally.

### browser-evidence

The `browser-evidence` effect runs the `publish-evidence` program, which publishes the docs browser report nixbot already built (`checks.x86_64-linux.package-vanixiets-docs-test-e2e-report`) as JSON metadata and the attachments of its test attempts:

| Trigger | nixbot effect | Program | Lock |
|---------|---------------|---------|------|
| `main` | `herculesCI.onPush.default.outputs.effects.browser-evidence` | `publish-evidence main --upload --rev <commit>` | `browser-evidence` |
| `pullRequest` | `herculesCI.onEvent.pull_request.browser-evidence` | `publish-evidence event --upload` | `browser-evidence` |
| `buildFinished` | `herculesCI.onEvent.build_finished.browser-evidence` | `publish-evidence event --upload` | `browser-evidence` |

All three triggers share the `browser-evidence` lock, so no two runs overlap on a pull request's comment and marker.
A per-pull-request `{pr}` lock is not usable here: nixbot also delivers `build_finished` for builds without a pull request, and it skips an event whose lock names `{pr}` when the event has no pull request.

nixbot delivers `pull_request` after every pull request build that settles succeeded, whether it built afresh or reused an earlier build of an identical tree.
It delivers `build_finished` only for a newly finished build.
The `buildFinished` trigger is restricted to failed builds (`when.status = [ "failed" ]`), since a failing suite still leaves a report.
Each settled pull request build therefore gets at most one run:

| Pull request build | Succeeded | Failed |
|--------------------|-----------|--------|
| fresh | `pullRequest` | `buildFinished` |
| reused | `pullRequest` | none |

A reused failed build gets no run, so its head has no comment of its own; the earlier build's comment remains.
For a reused build the comment names the build's revision and adds `(reused for head <head>, same tree)`.
A label event also delivers `pull_request` for the pull request's latest build, and that repeat run finds its upload and comment already in place.

Neither onEvent trigger sets `when.permission`, which nixbot satisfies with the actor's or pull request author's permission: bots such as Renovate report none, so the condition skipped their pull requests.
The trust gate is nixbot's CI approval instead, and the program never evaluates or executes pull request code.
A landing on `main` reuses the merge-queue build and nixbot sends no `build_finished` for a reused build, so the `main` trigger looks the landed commit up in nixbot's builds API instead.

Neither mode evaluates or builds anything.
Both realise the recorded report output, validate it with the program's own validator, and upload only `run.json`, `completion.json`, the attachments its test attempts reference, and a `receipt.json` (schema version 3).
The attachments are PNG screenshots, WebM videos, Markdown error contexts and ZIP traces.
The receipt identifies the report by attribute and output path and names no build.
Objects go to the R2 bucket `sciexp` under `projects/vanixiets/browser-evidence/<tier>/v1/<obs>/`, where `<obs>` is derived from the report's attribute and Nix output path only.
Every build with the same report writes the same keys, each tier receives a report at most once, and an identical existing receipt logs `PUBLISH-EVIDENCE: unchanged`.
`main` and failed builds without a pull request use the `ttl-90d` tier; bucket lifecycle rules in `modules/terranix/cloudflare.nix` delete each tier's objects by age.

A pull request build first checks whether `main` has already published this exact report, by probing for its receipt under `ttl-90d`.
If so, the pull request is unaffected: the program uploads nothing, posts no comment, and logs `PUBLISH-EVIDENCE: unaffected (report <obs> already published from main)`.
Otherwise it uploads to `ttl-30d` and posts one comment through nixbot's `pr-comment` API, and it edits that same comment on later builds.
The comment has the verdict, the build, links to the attachments and receipt, the retention, and a note that no identical report has been published from `main` in the last 90 days.
A report that differs from every report published from `main` in the last 90 days is treated as affected, for example when `main`'s evidence has expired or its publish run failed.

The report's output path is input-addressed, so a dependency bump in the site's closure is affected even when its screenshots are pixel-identical to `main`'s.
`vanixiets-docs-deps` is built from the whole workspace `bun.lock`, so a dependency change in another workspace package, such as `@vanixiets/evidence-worker`, currently counts as affecting the docs report too; per-application dependency derivations would remove that.
Another application would add its own report derivation, one per (project, kind), judged independently; the program's single report attribute is the point to extend.

Because `pr-comment` can only upsert, the program records its comment in a marker object under `ttl-30d/pr/`; a later unaffected build that finds a current marker replaces the comment with a superseded note and logs `PUBLISH-EVIDENCE: superseded #<number>`.
When two builds of one pull request finish out of order, the one that finishes last decides the comment.

The program never uses the R2 token for requests.
Each run signs temporary credentials valid for 15 minutes, read-write on its own tier's prefix and, for a pull request, read-only on `projects/vanixiets/browser-evidence/ttl-90d/`.
It then unsets the token.
With only these credentials left, a pull request run cannot write into `main`'s tier.
The Worker `sciexp-evidence` (`packages/evidence-worker/`, deployed with wrangler) serves the evidence read-only at `https://evidence.vanixiets.net/vanixiets/browser-evidence/<tier>/v1/<obs>/<file>`, the object key after `projects/`: GET and HEAD only, `.png`, `.json`, `.webm`, `.md` and `.zip` only, no directory listing, with `nosniff` and a content security policy.
`vanixiets.net` is dedicated to untrusted CI content and hosts no authentication, sessions, or cookies.

A failed upload or comment fails the effect run.
nixbot runs event effects from the default branch and posts no forge status for them (`nixbot/nixbot/event_effects.py`).
A pull request that changes this effect or its program is therefore first exercised after it lands, and a failed `pullRequest` or `buildFinished` run never blocks a merge.
A failed `main` run fails `nixbot/effects` on the `main` push.

Posting the comment requires nixbot's GitHub App to have the repository permission `Pull requests: Read and write`.
nixbot caches installation tokens for 48 minutes (`nixbot/nixbot/forge/github.py:153-154`), so a permission change on the App takes effect once the cached token expires or after nixbot restarts.
See [Docs browser evidence](https://github.com/sciexp/vanixiets/blob/main/packages/docs/tests/report/README.md#publication) for reading the evidence.

### flake-update

The `flake-update` and `flake-update-nixpkgs` effects refresh the flake inputs that track a branch, each on its own branch and pull request:

| Trigger | nixbot effect | Program | Lock |
|---------|---------------|---------|------|
| `schedule` (Saturday, 08:00 UTC, with a checkout) | `herculesCI.onSchedule.flake-update.outputs.effects.flake-update` | `flake-update` | `flake-update` |
| `schedule` (Saturday, 09:00 UTC, with a checkout) | `herculesCI.onSchedule.flake-update-nixpkgs.outputs.effects.flake-update-nixpkgs` | `flake-update-nixpkgs` | `flake-update` |

The programs (`modules/effects/vanixiets/flake-update.{nix,sh}`) run nixbot's own `flakeUpdate` script from the locked `nixbot` input with `perInput = true`.
For each input it takes, the script rebuilds the branch `update-<input>` from `main`, runs `nix flake update <input> --commit-lock-file`, and force-pushes only when the result differs from the branch on GitHub.
It also opens a pull request titled `Update <input>` whose body is the lock change, treating GitHub's "already exists" answer as success.
`flake-update` takes every root input of `main`'s `flake.lock` except `playwright-web-flake` and `nixpkgs`; `flake-update-nixpkgs` takes `nixpkgs` alone, because a `nixpkgs` update can change stdenv and rebuild everything the hosts build, and runs an hour after `flake-update`, which puts the shorter builds ahead of the `nixpkgs` rebuild in nixbot's queue.
The selections are `flake.lib.flakeUpdateSelections`.

Both programs run once a week, so updates that fail wait together on Saturday morning.
An earlier `nixpkgs` update is run by hand with `nbo schedule run flake-update-nixpkgs flake-update-nixpkgs -f`.
For any other single input, `iets` or `llm-agents` say, run `nix flake update <input>` in a checkout of current `main` and publish the lock change as an ordinary pull request: `nbo schedule run flake-update flake-update -f` takes no input name, so it refreshes every input and rebuilds every open `update-<input>` branch that is behind `main`.

When `main` already has an input's update, the branch is deleted; one failing input does not stop the others, and the run fails naming them.
nixbot reads the schedules in UTC with no time zone, so `flake-update` starts at 03:00 New York time in winter and 04:00 in summer and the `nixpkgs` run at 04:00 and 05:00.
nixbot does not apply `lock` to scheduled effects, so a run that overruns the hour overlaps the next.
magnetite's store collection (`harmonia-gc`) runs hourly, and builds go on while it deletes.
With `mergeAlone`, which is false for now, each run switches GitHub's auto-merge on for its pull requests, except the `nixbot` input's; [Which updates merge by themselves](#which-updates-merge-by-themselves) says what follows.

Both write as the GitHub App `vanixiets-flake-updater`, whose commits carry the author and committer `vanixiets-flake-updater[bot] <246545483+vanixiets-flake-updater[bot]@users.noreply.github.com>`.
Each run reads the App id and key (`FLAKE_UPDATER_APP_ID`, `FLAKE_UPDATER_PRIVATE_KEY`), signs a nine-minute JWT with `gh-token`, looks up the App's installation on the repository named by the checkout's `origin`, and mints a one-hour installation token restricted to that repository with `contents` and `pull_requests` write.
It deletes its copy of the key and unsets both variables before nixbot's script starts, hands the token to the script in a private secrets file, and revokes the token on exit.
nixbot's own App, which may only read contents, never writes these branches.

To run one now, `nbo schedule run flake-update flake-update -f` or `nbo schedule run flake-update-nixpkgs flake-update-nixpkgs -f`.
nixbot does not catch up an occurrence it missed while down, and it registers a change to the schedule only after a green non-pull-request build of `main`.

What the repository guarantees here is limited to what it controls: the declared schedule, checkout request and secrets, the generated entry point, the program's credential handling, arguments and commit identity, and the rehearsal.
When nixbot fires the schedule, how its sandbox isolates a run, GitHub's token semantics, the App's installation and permissions, and whether a refreshed input builds are not.
In particular the key is in the run's sandbox for the whole run, in nixbot's read-only secrets file even after the program drops its own copies.
Also, nixbot scopes secrets per repository rather than per effect, so any effect declared on `main` could name them.
The per-trigger `secrets` list is a convention that review enforces.

## Dependency updates

[Renovate](https://docs.renovatebot.com/) runs on magnetite as the NixOS `services.renovate` unit, configured by the `renovate` aspect (`modules/nixos/renovate.nix`), and reads a repository's rules from its `.github/renovate.json`.
It serves the repositories that `modules/lib/renovate-settings.nix` lists, today `sciexp/ironstar` and this one.
Both are written from `sciexp/orbifold`; what is merged in one of them is brought in there with `just member sync`.

It acts as the GitHub App `sciexp-renovate`, which belongs to `sciexp` and has to be installed on each of them.
The token of a run is asked for with their names, so it opens these alone, whatever else the App is installed on.
The App may write contents, pull requests and issues, and read metadata, commit statuses and checks.
It has no right to change a workflow, so the rules leave the pinned GitHub Actions to a person, and none to read GitHub's security alerts, so Renovate doesn't ask for them.
Each run's privileged `ExecStartPre` mints a one-hour installation token from the App's private key, the `renovate-github-app-secret-key` clan vars generator on magnetite, and the key itself never reaches Renovate's process; `RuntimeMaxSec` stops a run at 55 minutes, before the token expires.
To replace the key, generate a new one on the App's settings page, store it with `clan vars set magnetite renovate-github-app-secret-key/key.pem`, delete the old one on GitHub, and redeploy magnetite.

The timer starts a run every hour at 17 minutes past, plus up to ten minutes of random delay, and systemd starts no second run while one is active.
To run it now, `systemctl start renovate.service` on magnetite; `journalctl -u renovate.service` shows the run.
`systemctl stop renovate.service renovate.timer` ends it and keeps it off until the next deployment or start of the machine.
Renovate pull requests go through nixbot like any other.

### Which updates merge by themselves

**For now none does.** The last rule in `.github/renovate.json` holds every pull request of Renovate for a person, and `mergeAlone = false` in `modules/effects/vanixiets/flake-update.nix` those of the flake-update effects.
The person enqueues the green ones, with `gh-queue-open-prs` for example.
The rest of this section says what holds once both are taken back.

Renovate and the flake-update effects switch GitHub's auto-merge on for the pull requests they open, and gitea-mq takes one up once all its required checks are green; nobody presses anything.
A merge changes no host: servers take a release a person signs, and a Mac takes its next activation.
`just member sync vanixiets` brings it into `sciexp/orbifold`, from which releases are made.
No release goes out between the two.
Renovate runs every hour, opens its pull requests at any hour, and they merge as soon as they are green.
A tick on the Dependency Dashboard opens one at once.
A red pull request never enters the queue, and one that fails inside a batch is put out of it with its auto-merge switched off.
The queue stays the only way in, although Renovate also tries to merge a green pull request itself.
The rulesets refuse that merge while the required `gitea-mq` check is missing, and gitea-mq posts that check on an ordinary pull request only after it has moved `main` to the tested batch, which already contains the pull request's commits.
Auto-merge follows the branch, not one commit: a new head merges too once it is green, unless it arrives while the old one is queued, when gitea-mq switches auto-merge off.
The updater switches auto-merge on again at its next weekly run, and Renovate with its next commit to the branch; to put a pull request back sooner, once its failure is understood, run `gh pr merge <PR> --auto --rebase`.

A person enqueues these:

| Update | Why |
|--------|-----|
| Anything that writes `bun.lock`, the `playwright-web-flake` tag included | The site's deploy and the package releases run from it on each push to `main`, with the Cloudflare and GitHub tokens |
| The `nixbot` flake input | nixbot builds everything here and holds the keys that publish; its source diff is read before it is enqueued |
| The flake inputs `clan-core`, `gitea-mq`, `hermes-agent`, `iets`, `niks3`, `nix-grpc-store`, `sops-nix` and `tincr`, in one pull request a week, on Saturday | They run with a key or a login, or decide what our hosts run, and come from the newest commit |
| [Pinned packages](#package-pins) that are new, in one pull request a week, on Saturday | Nobody has added the new pin to the lists yet; a person reads what changed |
| Updates that wait for approval on the Dependency Dashboard | Approval opens the pull request; the review it asks for comes before enqueueing |

The pinned packages that `.github/renovate.json` names come each in a pull request of its own and merge by themselves once the release is three days old.
A new major version merges like any other.
The date is the one GitHub or the npm registry gives a release; for Tern it is the one in its supplier's record.
`claude-code`, `dbt-fusion`, `impressive` and `moshi-hook` have no date that Renovate reads, so they merge without that wait.
Pins of a commit have none either; they come on Saturday, each in a pull request of its own.
`checks.<system>.renovate-config` fails when the rules let one that has a date merge sooner.

Every commit Renovate pushes is complete, so nixbot passes it without a fix-up commit: post-upgrade tasks in `.github/renovate.json` run in the same branch before the commit.

| Update | Tasks in the same commit |
|--------|--------------------------|
| A `flake.nix` reference bumped by a custom regex manager (an input pinned to a version tag) | `nix flake lock` |
| A `package.json` dependency (bun manager) | `nix run .#regenerate-bun-nix` |
| A `pkgs/by-name/<package>/pin.json` version (`custom.jsonata` manager; see [Package pins](#package-pins)) | `nix run .#realize-pin -- <package> <version>` |
| A crate of `sciexp/ironstar` (all of them in one pull request) | `nix run .#crate2nix-regen` |
| The `playwright-web-flake` tag | `nix flake lock`, `nix run .#bun-deps -- repin-playwright`, `bun install --ignore-scripts`, `nix run .#regenerate-bun-nix`, so npm `playwright` equals the flake's driver version |

npm `playwright` and `@playwright/test` are never updated on their own; they follow the flake input.
An npm package is raised once its release is three days old, and so is an input pinned to a tag.
`bunfig.toml` holds bun to the same age, also when a person runs it and for the packages that only come along.
Renovate may run only the commands in its `allowedCommands` (`flake.lib.renovateSettings`, `modules/lib/renovate-settings.nix`), and a command it refuses still yields a pushed, incomplete commit, so `checks.x86_64-linux.renovate-allowed-commands` fails when any task command in `.github/renovate.json` is not on that list.

Each flake input has one place that raises it:

| Input | Raised by |
|-------|-----------|
| nixpkgs, and every input that `sciexp/orbifold` takes from the same source | `sciexp/orbifold`, in the locks of all its projects at once |
| One pinned to a version tag | Renovate's custom regex managers, at any hour |
| `nixpkgs-linux-builder` and `nuenv` | a person, for the reasons `flake.nix` gives |
| Every other | Renovate's `nix` manager, on Saturday: one pull request that merges by itself, and one for a person |

The first two groups and the third are named in `.github/renovate.json` as left alone by the `nix` manager.
Which inputs that manager then proposes was not yet shown by a run.
The manager needs Renovate 44.258.1 or later, since an older one passes its GitHub token to `nix` as a command-line argument, readable by any process (renovatebot/renovate#48289); the unit's assertion refuses one.
The scheduled [`flake-update` and `flake-update-nixpkgs` effects](#flake-update) stay switched off.

#### Trying the rules on a workstation

`renovate --platform=local --dry-run=lookup`, run in a checkout that holds the rules as `.github/renovate.json`, lists what Renovate would propose and writes nothing.
It asks git for the newest commit of many repositories, so keep git from the credentials of the person at the machine:

```bash
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0
git config --show-origin --get-all credential.helper
```

The second line must print nothing.
Without this, git on a Mac asks the keychain, which opens a dialog on the screen.
Never give the run the token of a person's login: Renovate puts it into git's arguments, where every process on the machine can read it.
Public repositories need none for git; without a token GitHub's API answers only 60 requests an hour, so a run can stop short.

### Package pins

A package with `pkgs/by-name/<package>/pin.json` declares in that file its version, its upstream, the hash of every artifact it fetches, and the companion files that move with the version.
The upstream is a GitHub release, an npm or PyPI package, or a vendor's release manifest read through one of the custom datasources in `.github/renovate.json`.
`modules/lib/_pins.nix` evaluates the pin into the fetches the package builds from.
Renovate's `custom.jsonata` manager matches `pkgs/by-name/*/pin.json`, so adding a pin is all it takes for Renovate to track a package. It merges by itself once `.github/renovate.json` and vanixiets' record in `sciexp/orbifold` name it.
Packages without a pin keep their `update.sh` updater, or have none, and Renovate never touches them; [Bumping a package](/development/operations/bump-procedure/) covers both routes.

The pin rule in `.github/renovate.json` gives each package outside the weekly pull request one branch, `renovate/<package>`, and one pull request titled `chore(deps): update <package> to <version>`, straight to its newest stable version, whose version must contain a dot.
A rule after it labels an update that crosses a major version `major`.
The rule's one post-upgrade task, `nix run .#realize-pin -- <package> <version>`, runs in the branch before the commit, and Renovate commits only the task's writes that match its `fileFilters`: `pin.json`, `hashes.json`, `pkgs/by-name/apm-skills-compose/skills.json` and the `apm.yml` files under `modules/home/ai/plugins`.
realize-pin derives each hash from the upstream's checksum file or by prefetching, writes `version` first, then each hash and companion file, and `realizedVersion` last, and stops after ten minutes.
When it fails, Renovate still commits its own edit of `version` and reports an artifact error on the pull request.
`checks.<system>.pin-realized`, required on x86_64-linux and aarch64-darwin, then fails because that pin's `realizedVersion` differs from its `version`, naming the pin, so an unrealized version cannot land.
The allowlist admits the task through one anchored pattern, `^nix run \.#realize-pin -- [a-z0-9][a-z0-9-]* [0-9A-Za-z][0-9A-Za-z.+_-]*$`, and `checks.x86_64-linux.renovate-allowed-commands` renders the templated command with the name and version of every pin in the tree before matching it, and requires the pattern to reject the version `1.0.0;id`.

The other pin pull requests open at any hour, once a release that has a date is three days old, and those of a commit on Saturday.
A run opens at most 4. Two limits hold that: the instance's `prCommitsPerRunLimit = 4` with one run per hour, and `prHourlyLimit: 4` in `.github/renovate.json`, which counts every pull request Renovate created on a `renovate/` branch in the current clock hour, so Renovate's other pull requests share those 4.
Nothing limits how many are open at once (`prConcurrentLimit: 0`).
realize-pin's prefetches and hash builds run on magnetite inside the Renovate unit, under its `Nice = 10`, `CPUWeight = 20`, `MemoryHigh = 4G` and `MemoryMax = 8G`.
Every pin pull request needs stibnite, the aarch64-darwin builder, reachable to go green; [Which updates merge by themselves](#which-updates-merge-by-themselves) says which then merge.
The first decision, a Monday and Thursday window from 14:00 to 17:59 UTC with at most 2 pull requests per hour and 6 open, was superseded on 2026-11-25 by hourly runs (design D7 of the `automate-package-version-bumps` change).

greptimedb-bin, which runs as `services.greptimedb.package` on magnetite, gets no branch until its update is approved on Renovate's Dependency Dashboard; the review it needs before approval and before enqueueing is in [Bumping a package](/development/operations/bump-procedure/#2-realize-a-version).
Any pinned package can also be realized by hand at any time with `just nix update-package <package> <version>`.

What the repository guarantees here is limited to what it controls:

- the pin contract and its type;
- the fetch plan the build and realize-pin share;
- what realize-pin reads and writes;
- the Renovate configuration and allowlist entry it declares;
- the checks that guard them.

It does not guarantee:

- when Renovate runs, which releases it finds and how it orders them;
- what an upstream publishes and whether its checksum file matches its artifacts;
- whether the deployed Renovate honours the configuration;
- whether a release builds on a platform.

Whether a release builds on a platform is recorded by nixbot's required checks on x86_64-linux and aarch64-darwin, and only while a builder for that platform is reachable.

## Secrets

Effect secrets are declared once, in `flake.lib.vanixietsEffectSecrets` (`modules/effects/vanixiets/secrets.nix`).
The `vanixiets-effects-secrets` clan vars generator's prompts and the secrets JSON it composes are generated from that schema; the generator runs on magnetite and nixbot receives the result as a systemd credential.
Each trigger's `secrets` is typed as an enum of the schema's names, and the interpreter derives each trigger's `secretsMap` from it, so a trigger can read exactly the secrets it declares and no other trigger's.
`checks.x86_64-linux.nixbot-wiring` asserts that the union of every trigger's `secrets` across all entries equals the schema, so no secret is prompted for without being used and none is used without being prompted for.

| Secret | Used by |
|--------|---------|
| `CLOUDFLARE_API_TOKEN` | `docs`: `main`, `pullRequest`, and `pullRequestClosed` |
| `CLOUDFLARE_ACCOUNT_ID` | `docs`: `main`, `pullRequest`, and `pullRequestClosed`; `browser-evidence`: `main`, `pullRequest`, and `buildFinished` |
| `GITHUB_TOKEN` (fine-grained PAT, read and write) | `release-packages`: `main` only |
| `R2_EVIDENCE_ACCESS_KEY_ID`, `R2_EVIDENCE_SECRET_ACCESS_KEY` (R2 token, Object Read & Write on `sciexp` only) | `browser-evidence`: `main`, `pullRequest`, and `buildFinished` |
| `FLAKE_UPDATER_APP_ID`, `FLAKE_UPDATER_PRIVATE_KEY` (GitHub App `vanixiets-flake-updater`, `contents` and `pull_requests` write) | `flake-update`: `schedule`; `flake-update-nixpkgs`: `schedule` |

The `pullRequest` triggers of `docs` and `release-packages` also set `forgeToken = true`, which gives them nixbot's per-run GitHub App installation token as `GITHUB_FORGE_TOKEN` for their `docs-preview` and `release-plan` check runs; that token is not an entry of the schema.
The `browser-evidence` program also reads `NIXBOT_API_URL` and `NIXBOT_API_TOKEN`, which nixbot sets for each effect run, to query its build API and post the pull request comment; neither is an entry of the schema.

To rotate a value, regenerate the generator's prompts with `clan vars generate --regenerate` and redeploy magnetite.

## Running the same programs locally

Local runs use `secrets/shared.yaml` through `sops exec-env` for Cloudflare credentials, and every docs recipe runs `deploy-docs` rather than cf directly, so local runs share the cf invocation the rehearsal checks:

```bash
# Deploy HEAD as the Cloudflare Preview named after the current branch (or: just docs deploy-preview <name>)
just docs deploy-preview

# Deploy HEAD to production (normally done by the docs effect);
# exits 0 without deploying unless HEAD is main's head on GitHub
just docs deploy-production

# Inspect Cloudflare state (newest first, default limit 10)
just docs deployments
just docs versions
just docs tail

# Preview a release with semantic-release's own dry run (needs GITHUB_TOKEN)
just ci release-package docs --dry-run
```

Build what CI builds:

```bash
nix build .#checks.x86_64-linux.some-check
just check-fast
just nix check
```

## References

- nixbot: https://github.com/Mic92/nixbot
- Renovate: https://docs.renovatebot.com/
- Cloudflare Workers: https://developers.cloudflare.com/workers/
- Cloudflare CLI (`cf`): https://developers.cloudflare.com/cf/
- Wrangler CLI: https://developers.cloudflare.com/workers/wrangler/
- semantic-release: https://semantic-release.gitbook.io/
