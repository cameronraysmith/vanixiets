# nixbot configuration

nixbot's own `docs/` directory, `examples/nixbot.toml` and `nixosModules/nixbot.nix` are the authority for the version you run.

- [`nixbot.toml` schema](#nixbottoml-schema)
- [Attribute scoping patterns](#attribute-scoping-patterns)
- [Server-side options](#server-side-options)
- [Enabling a repository](#enabling-a-repository)
- [Private repositories and access](#private-repositories-and-access)
- [GitHub App configuration](#github-app-configuration)
- [Builders](#builders)
- [Status checks](#status-checks)
- [Effect pipeline configuration](#effect-pipeline-configuration)
- [Merge gating](#merge-gating)
- [An existing buildbot-nix installation](#an-existing-buildbot-nix-installation)

## `nixbot.toml` schema

The file lies at the repository root, and every key is optional; a repository that is content with the defaults needs none.
nixbot reads it from the tree it builds, so a pull request that changes `attribute` is built with its own value.
It reads `build_branches`, `effects_branches`, `effects_on_pull_requests` and `require_approval` from the default branch instead, so a pull request cannot grant itself builds or effects.
A file that is not valid TOML, or that has a value of the wrong type, is treated as absent and every key takes its default.

- `attribute` (string, default `"checks"`): the flake attribute path that is evaluated and built.
- `flake_dir` (string, default `"."`): the directory the flake is in, relative to the repository root.
- `lock_file` (string, default `"flake.lock"`): the lock file used during evaluation.
- `build_branches` (list of globs, default unset): branches whose pushes are built, replacing the globs the instance configures. The default branch and merge-queue branches always build.
- `effects_branches` (list of globs, default empty): branches beyond the default branch whose pushes run effects, for example `["release/*", "staging"]`.
- `effects_on_pull_requests` (boolean, default `false`): whether pull requests run their effects. Those effects receive the same secrets as the default branch's, so a pull request could change an effect to leak them; enable it only where every contributor is trusted or no secrets are configured.
- `require_approval` (boolean, default `true`): `false` opts the repository out of the instance's approval of outside contributors (see "Server-side options").

## Attribute scoping patterns

`checks`, the default, covers every system the flake defines checks for.
The instance narrows it: `evalSystems` decides which systems are evaluated, and `buildSystems` which are built.
An attribute that evaluates to a system outside `buildSystems` is dropped, so it neither fails the build nor holds it up.
One that fails to evaluate fails `nixbot/nix-build` whatever its system, so narrow `evalSystems` too: it is empty by default, which evaluates every system, while `buildSystems` defaults to the host's own.

`attribute = "checks.x86_64-linux"` restricts one repository to one system, whatever the instance evaluates.
Use it where the other systems' checks must not gate, or as a temporary switch while no builder for them is reachable.
`evalSystems` narrows only the paths `checks`, `packages`, `devShells` and `formatter`; any other path is used as written.

`attribute` is one path, so it cannot name two systems.
A repository with several systems leaves it at `checks` and lets the instance's system lists select.
To build other outputs, such as packages or machine configurations, re-export them under `checks`.

## Server-side options

The NixOS module is `nixosModules.nixbot` of the nixbot flake, with its options under `services.nixbot`.
One service receives webhooks, evaluates, builds through the local nix daemon, posts statuses, runs effects and serves the web UI; its state is in PostgreSQL, which the module provisions locally by default.

```nix
services.nixbot = {
  enable = true;
  domain = "ci.example.org";
  admins = [ "github:alice" ];

  buildSystems = [ "x86_64-linux" "aarch64-darwin" ];
  evalSystems = [ "x86_64-linux" "aarch64-darwin" ];

  evalWorkerCount = 4;
  evalMaxMemorySize = 3072;

  github = {
    enable = true;
    appId = 123456;
    appSecretKeyFile = "/run/secrets/nixbot-github-app-key";
    webhookSecretFile = "/run/secrets/nixbot-github-webhook";
    oauthId = "<oauth-client-id>";
    oauthSecretFile = "/run/secrets/nixbot-github-oauth";
    repoAllowlist = [ "example-org/example-repo" ];
    topic = null;
  };

  nginx.enableACME = true;
};
```

The numbers above are placeholders to replace by a measurement on a comparable host, never on one that is running CI:

- `evalWorkerCount` (default: the core count) and `evalMaxMemorySize` (MiB per worker, default 2048) are the evaluator's shared memory budget. Size them together, as `SKILL.md`, "Workers and memory", describes. `evalConcurrency` (default 1) is how many evaluations run at once, each with its own budget.
- `buildConcurrency` (default: the CPU count) caps the attributes built at once. An attribute that waits for a remote builder holds a slot, so a cap sized only for local cores can leave local builds waiting while a remote builder is asleep.
- `buildTimeout` (default 3 hours) and `buildMaxSilentTime` (default 20 minutes) end a stuck build. Keep `buildTimeout` below a merge queue's own check timeout, so that the stuck attribute is reported rather than the queue's timeout.

`admins` entries carry their provider, such as `github:alice`; a bare name never matches.
`prApproval.enable` holds GitHub pull requests from outside contributors until a maintainer approves them; `prApproval.trustedAssociations` lists the author associations that need no approval.
`uploaders`, and the `niks3` and `cachix` options built on it, push what was built to a binary cache.
An upload failure is logged and never fails a build, and with no uploader configured nothing is pushed and nothing says so.

## Enabling a repository

A repository is built once three things hold: the GitHub App is installed on it, `userAllowlist` and `repoAllowlist` do not exclude it, and an admin has switched the project on in the web UI or with `nbo repo enable github/<owner>/<repo>`.
`topic` is only an import aid: on the first start with an empty database, repositories that carry the topic (default `build-with-buildbot`) are enabled, and afterwards it is ignored.
Set it to `null` to import nothing.

nixbot can serve GitHub, Gitea and GitLab at the same time; each is enabled separately under `services.nixbot.github`, `.gitea` and `.gitlab`.

## Private repositories and access

Anonymous visitors can read public projects.
Private repositories and their builds are shown only to users who can access them on the forge, and `privateRepoViewers` extends that to users who log in through OIDC.
Restarting or cancelling a build needs a login with write access to the repository, or being the author of the pull request.

## GitHub App configuration

nixbot authenticates as a GitHub App, which needs these repository permissions:

- Checks: read and write, to report results as check runs
- Contents: read, to clone; write only where effects push to branches
- Metadata: read
- Pull requests: read, to receive the event; write only where effects open pull requests or comment
- Issues: read, only for effects that a pull-request comment starts

An App owned by an organization also needs the organization permission Members: read.
Subscribe the App to the events Push, Pull request, Check run, Check suite and, for comment effects, Issue comment.

Events arrive through the App's own webhook at `https://<domain>/webhooks/github`, whose secret must equal the content of `webhookSecretFile`; no per-repository webhook is created.
The login callback is `https://<domain>/auth/github/callback`.
A permission added later takes effect only after each installation of the App has accepted it.

## Builders

nixbot has no workers of its own.
It builds through the nix daemon of its host, and other systems or more capacity come from ordinary nix remote builders (`nix.buildMachines`).
List a system in `buildSystems` only when a builder for it is configured.
The number of parallel jobs on each remote builder is its `maxJobs`.
A builder takes VM tests only when it lists `kvm` and `nixos-test` in its `supportedFeatures`, and container tests only when it lists `uid-range` and `nixos-test`.

## Status checks

nixbot posts one status per phase:

- `nixbot/nix-eval` succeeds when the evaluator ran to its end. It fails when the evaluation as a whole did, for example because the flake does not parse, an input is missing, or the evaluator ran out of memory or time.
- `nixbot/nix-build` succeeds when no attribute failed. An attribute that did not evaluate counts as failed here, beside those that did not build.
- `nixbot/effects` reports the effects that ran, or on a ref where effects do not run, whether their definitions evaluate and their dependencies build.

Each failed attribute also gets its own status, up to `failedBuildReportLimit` (default 47).
On GitHub these are check runs with a working re-run button; Gitea and GitLab get commit statuses.
`statusContextPrefix` (default `nixbot`) sets the part before the slash.

To reproduce a `nixbot/nix-eval` failure, evaluate the same scope locally, for example with `nix flake check --no-build`.
To reproduce an attribute's failure, build it alone: `nix build .#checks.x86_64-linux.<name>`.

Logs are on the build's page, through `nbo log <build> <attribute>`, and through the HTTP API, which the instance documents at `/api/openapi.json`.

## Effect pipeline configuration

A build's effects start after all its attributes succeeded.
They run in parallel unless `after` orders them or a `lock` serializes them; `nix-native-effects.md` describes defining them.
By default only pushes to the default branch, and tags, run effects.
Every other build evaluates the effects and builds their dependencies without running them.

`services.nixbot.effects.perRepoSecretFiles` maps repositories to JSON secret files, by exact name or for a whole organization:

```nix
services.nixbot.effects.perRepoSecretFiles = {
  "github:example-org/specific-repo" = "/run/secrets/specific-repo-effects.json";
  "github:example-org/*" = "/run/secrets/example-org-effects.json";
};
```

An exact match takes priority over the wildcard.
The file is loaded as a systemd credential, and the effect reads its secrets from `/run/secrets.json` in its sandbox.

Scheduled effects come from the `onSchedule` entries of the default branch and are refreshed when that branch is built.
Their times are UTC.

## Merge gating

Require `nixbot/nix-eval` and `nixbot/nix-build` in the default branch's ruleset, and `nixbot/effects` where the flake defines effects.
A build of a flake with no effects posts no `nixbot/effects` status, so requiring it there leaves every pull request waiting.

nixbot always builds the branches that merge queues create, `gh-readonly-queue/*` and `gitea-mq/*` among them, so a queue can wait for the same names.
Where a merge queue lands pull requests, external handoff follows `git-stacked-pr-integration` §Queue authorization, including its installation hold.
In a repository that lands through Mergify's pull-request rules instead, list the same statuses, the remaining workflow checks and any required review:

```yaml
pull_request_rules:
  - name: merge when all checks pass
    conditions:
      - check-success=nixbot/nix-eval
      - check-success=nixbot/nix-build
      - check-success=check-fast-forward
      - "#approved-reviews-by>=1"
    actions:
      merge:
        method: merge
```

Here `check-fast-forward` is a workflow job that verifies that the pull request can land without a merge commit.
Where a merge queue lands pull requests, such rules authorize nothing.

## An existing buildbot-nix installation

nixbot is a rewrite of buildbot-nix; set up nixbot for anything new, and move an existing buildbot-nix installation with nixbot's `docs/MIGRATION.md`.
These differences matter most to the repositories it builds:

- The old file name `buildbot-nix.toml` still works where no `nixbot.toml` exists.
- The statuses were `buildbot/nix-eval` and `buildbot/nix-build`. Either update the required checks of every repository, or keep the old names with `statusContextPrefix = "buildbot"`.
- Projects were switched on and off by a repository topic; nixbot switches them in its web UI.
- Workers, their passwords and `workers.json` have no equivalent; nix remote builders replace them.
- The `fullyPrivate` mode with oauth2-proxy has no equivalent; the built-in login replaces it.
- Build history does not carry over.
