---
title: Justfile Recipes
description: Every public justfile recipe with its parameters and description, generated from the justfile
sidebar:
  order: 4
---

This page is generated from `just --dump --dump-format json` by `just docs reference` (`pkgs/by-name/justfile-reference`), and `checks.x86_64-linux.justfile-reference-fresh` fails while it differs from the justfile.
A recipe's description is its doc comment, so change the recipe rather than this page.
`just --list` lists the root recipes and the modules, and `just <module>` lists a module's recipes.

## Root recipes

| Recipe | Parameters | Description |
|--------|------------|-------------|
| `just activate` | `*FLAGS` | Auto-detect platform and activate current machine; --main activates a clean clone of origin/main instead of the working copy, and --rev REV a clean clone of the branch, tag, pr/N or commit id REV fetched from origin, refusing a commit not on main unless --unmerged is given and one from before the post-quantum re-encryption of the secrets; nh flags such as --dry (preview), --ask (confirm) and --verbose pass through |
| `just check-fast` | `nom="auto" push="off" system="" remote="magnetite"` | Build checks.&lt;system&gt; through nix-fast-build, skipping cached derivations; positional nom (auto\|on\|off), push (off\|on: upload to niks3), system, remote. A non-native system evaluates and builds on remote, magnetite or pyrite (any other value fails first), waiting on that host's evaluation lock. nixbot builds checks.x86_64-linux and checks.aarch64-darwin directly: check-fast auto off x86_64-linux builds the same Linux set, and check-fast on a Mac the darwin set |
| `just check-ifd` | `systems="" workers="4" mem="4096"` | Evaluate every check of the given systems, or with systems empty of every system the flake publishes checks for, with import-from-derivation disallowed, as nixbot's CI does; nothing is built |
| `just comment-gate` | `rev` | Judge the comments one jj change adds, as the commit hook judges a staged commit, with the gate as of origin/main |
| `just default` |  | Default command when 'just' is run without arguments |
| `just drv-diff` | `before after allow="" systems="x86_64-linux aarch64-darwin" vm-systems="x86_64-linux aarch64-linux"` | Diff the drvPaths of every toplevel, home activationPackage, check and VM test between two commits with stock nix; every difference must be declared in allow |
| `just drv-diff-rejudge` | `dir allow=""` | Re-judge a recorded drv-diff run against the current allow-lists without evaluating anything |
| `just help` |  | Display help |
| `just lint` |  | Lint nix files |
| `just prose-findings` | `commit` | Print every finding of the prose gate in the tree of a commit, and their number by area |
| `just prose-gate` | `rev` | Judge the Markdown and comment lines one jj change adds or edits for stock phrases and long sentences, with the gate as of origin/main |
| `just publish` | `+args` | Publish a jj change as a pull request, with the publish app as of origin/main |
| `just rebuild-join` | `+args` | Restack a development join's chains onto main@origin and rebuild the join, with the app as of origin/main |
| `just release` | `*args` | Release a built main commit, by default the newest proposed one, to every host that follows releases, at once: print what it adds, ask for yes, and sign it with the plugged-in steering key; the app runs as of origin/main |

## agents

Build the agent skills and context: install, relock, skills-index, marketplace, context, ...

| Recipe | Parameters | Description |
|--------|------------|-------------|
| `just agents context` |  | Compose this repo's agent-context-\* apm packages into the repo-root AGENTS.md (vanixiets tier only). |
| `just agents context-full` |  | Compose every agent-context-\* tier (core + vcs + vcs-jj + vanixiets) into the repo-root AGENTS.md. |
| `just agents context-sizes` |  | Print every fragment's bytes, the total and the budget of each user-level agent context file and of this repository's AGENTS.md; fails when one is over its budget |
| `just agents install` | `*args` | Materialize this repository's own apm skill packages from the committed lockfile; pass --shadow-user-skills where home-manager already delivers skills |
| `just agents marketplace` |  | Regenerate the committed marketplace files from the apm.yml manifests and the group directories; skills-marketplace-drift fails until they are committed |
| `just agents marketplace-remote` | `*args` | Install all marketplace groups from GitHub (default ref main) with apm in an isolated HOME; needs the network; options --ref REF, --repo OWNER/REPO |
| `just agents openspec-regen` |  | Regenerate the vendored openspec claude assets from the pinned llm-agents input |
| `just agents relock` | `*args` | Re-resolve the apm skill packages' `#main` pins and rewrite the committed lockfile |
| `just agents skills-index` |  | Regenerate pkgs/by-name/apm-skills-compose/skills.json, the committed skill index the compose's tree oracle checks; new skill directories must be git-tracked first |

## bun

Keep the bun dependencies in step with Renovate: holds, repin-playwright, update-latest-stable, ...

| Recipe | Parameters | Description |
|--------|------------|-------------|
| `just bun bump-all` |  | Bump every dependency in every workspace to latest stable, playwright included; hits the npm registry |
| `just bun check-holds` |  | Verify every workspace package.json range still satisfies Renovate's holds; read-only, exits 1 after listing each violation |
| `just bun holds` |  | Print Renovate's version holds from modules/lib/renovate-rules.json, one name&lt;TAB&gt;range row per matched package; prints nothing when no rule carries allowedVersions |
| `just bun lockfile-reconcile` |  | Reconcile bun.lock with the current package.json files without touching node_modules |
| `just bun outdated` |  | Preview the outdated dependencies across all workspaces that update-latest-stable would bump, playwright excluded |
| `just bun regenerate-nix` |  | Regenerate bun.nix from bun.lock with the pinned bun2nix CLI; needs the devshell (bun2nix and treefmt on PATH), else run nix run .#regenerate-bun-nix |
| `just bun repin-holds` |  | Re-pin any range that breaks a Renovate hold down to the highest published version the hold allows, preserving the original range operator |
| `just bun repin-playwright` |  | Pin playwright and @playwright/test in packages/docs/package.json to the version of the playwright-web-flake input, so its browsers match; remediation for the e2e browser revision check |
| `just bun update-latest-stable` |  | Bump all non-playwright dependencies to latest stable, restore the Renovate holds, reconcile bun.lock and regenerate bun.nix |

## ci

Preview Renovate and release packages: renovate, release, release-package, list-packages-json

| Recipe | Parameters | Description |
|--------|------------|-------------|
| `just ci list-packages-json` | `*ARGS` | List packages in JSON format, as the release-packages effect enumerates them |
| `just ci release` | `*args` | Run the release flake app with passthrough arguments (modules/apps/release/release.{nix,sh}) |
| `just ci release-package` | `package [--dry-run]` | Release a package with semantic-release; --dry-run runs semantic-release's own --dry-run with the production plugins, so GITHUB_TOKEN is still required. Releases otherwise run only in the release-packages effect on pushes to main, which calls the release flake app directly |
| `just ci renovate` | `[--token-file token_file]` | Preview renovate's decisions on the working tree; writes nothing. --token-file FILE adds GitHub's tags and releases |

## cluster

Test the NixOS clusters in virtual machines on this computer, a Mac or Linux with kvm: test, up

| Recipe | Parameters | Description |
|--------|------------|-------------|
| `just cluster test` | `cluster *FLAGS` | Run a cluster test (local, from-git, from-git-cilium, from-git-stream) on the computer one sits at, a Mac or Linux with kvm; shows the cases as they pass, keeps the whole output under logs/cluster/; --again runs a test that has passed |
| `just cluster up` | `cluster` | Start a cluster test's machines, leave them running until Ctrl-C, and print how to reach kubectl, a shell on the server and the database's page |

## docs

Build, test and deploy the documentation site and its diagrams: build, test, deploy-preview, topology-generate, ...

| Recipe | Parameters | Description |
|--------|------------|-------------|
| `just docs build` |  | Build the documentation site |
| `just docs check` |  | Check documentation code with Biome (lint, formatting and import order); read-only, writes nothing |
| `just docs check-fix` |  | Apply Biome's lint, formatting and import-order fixes to documentation code, rewriting files in place; in a checkout shared with other sessions it rewrites their unrouted files too |
| `just docs deploy-preview` | `name=$(git branch --show-current)` | Deploy documentation as the Cloudflare Preview &lt;name&gt; (default: the branch) with the deploy-docs app CI runs, credentials from secrets/shared.yaml; CI uploads pull request previews with the deploy-docs-preview effect |
| `just docs deploy-production` |  | Deploy documentation to Cloudflare Workers (production) with the deploy-docs app CI runs, credentials from secrets/shared.yaml; exits 0 without deploying unless HEAD is main's head on GitHub. CI deploys each push to main with the deploy-docs effect |
| `just docs deployments` | `limit="10"` | List the most recent Cloudflare deployments of infra-docs |
| `just docs dev` |  | Start documentation development server |
| `just docs diagrams-build` |  | Compile all typst and fleet-topology D2 diagrams to SVG and optimize for web (pkgs/by-name/docs-diagrams) |
| `just docs diagrams-compile` | `name` | Compile a single typst diagram (without optimization) |
| `just docs diagrams-watch` |  | Watch typst diagrams for changes and recompile |
| `just docs format` |  | Format documentation code with Biome, rewriting files in place; in a checkout shared with other sessions it rewrites their unrouted files too |
| `just docs install` |  | Install workspace dependencies; outside CI this rewrites bun.lock in place when a package.json no longer matches it |
| `just docs linkcheck` |  | Validate internal and external links in documentation |
| `just docs lint` |  | Lint documentation code with Biome; read-only, writes nothing |
| `just docs preview` |  | Preview the built documentation site |
| `just docs reference` |  | Regenerate the committed recipe reference, packages/docs/src/content/docs/reference/justfile-recipes.md, from just --dump with the justfile-reference app as of origin/main, rewriting that file in place; justfile-reference-fresh fails until it is committed |
| `just docs tail` |  | Tail live logs from the infra-docs Worker |
| `just docs test` |  | Run all documentation tests; nixbot builds them as checks.&lt;system&gt;.package-vanixiets-docs-test-\* |
| `just docs test-coverage` |  | Generate documentation test coverage report |
| `just docs test-e2e` |  | Run documentation E2E tests |
| `just docs test-e2e-report` |  | Open Playwright HTML report from last E2E test run |
| `just docs test-package` | `package` | Test a workspace package (install, unit tests, coverage, build, e2e) |
| `just docs test-unit` |  | Run documentation unit tests |
| `just docs topology-generate` |  | Regenerate the committed fleet map (packages/docs/diagrams/topology/) from flake.lib.fleetTopology with pkgs/by-name/docs-diagrams, rewriting those files in place; fleet-topology-fresh fails until a placement change has run this |
| `just docs versions` | `limit="10"` | List the most recent Cloudflare versions of infra-docs |

## host

Activate and bootstrap hosts: darwin, os, home, update-ask, repair, upgrade-cask, bootstrap, bootstrap-verify

| Recipe | Parameters | Description |
|--------|------------|-------------|
| `just host bootstrap` | `*ARGS` | Idempotent post-nix bootstrap: install direnv if missing, report status; for a first-contact nix install use make bootstrap |
| `just host bootstrap-verify` | `*ARGS` | Verify host nix, flakes, direnv and flake metadata (mirror of make verify) |
| `just host darwin` | `hostname *FLAGS` | Activate darwin configuration; --main activates a clean clone of origin/main instead of the working copy, and --rev REV a clean clone of the branch, tag, pr/N or commit id REV fetched from origin, refusing a commit not on main unless --unmerged is given and one from before the post-quantum re-encryption of the secrets; nh flags such as --dry (preview), --ask (confirm) and --verbose pass through |
| `just host darwin-vm-test` | `name *FLAGS` | Run one darwin clone test in a disposable Tart clone; --mutant NAME runs a mutant, --keep keeps a failed clone |
| `just host darwin-vm-test-bake` | `*FLAGS` | Make vanixiets-darwin-base, the suspended base darwin clone tests clone; --disk-size GB, --flake PATH |
| `just host home` | `username *FLAGS` | Activate home-manager configuration; --main activates a clean clone of origin/main instead of the working copy, and --rev REV a clean clone of the branch, tag, pr/N or commit id REV fetched from origin, refusing a commit not on main unless --unmerged is given and one from before the post-quantum re-encryption of the secrets; nh flags such as --dry (preview), --ask (confirm) and --verbose pass through |
| `just host os` | `hostname *FLAGS` | Activate NixOS configuration; --main activates a clean clone of origin/main instead of the working copy, and --rev REV a clean clone of the branch, tag, pr/N or commit id REV fetched from origin, refusing a commit not on main unless --unmerged is given and one from before the post-quantum re-encryption of the secrets; nh flags such as --dry (preview), --ask (confirm) and --verbose pass through |
| `just host repair` | `host commit *FLAGS` | Put a commit of this clone on one NixOS server when the forge, the build service or the private network is down: built on the server, reached at its public or ZeroTier address (--address overrides), returned when it is worse than before; it uploads no secret and needs no root key |
| `just host test-account-reset-app` | `app` | Reset one application state on a logged-out test account, by flake.testAccountAppResets name |
| `just host test-account-reset-home` |  | Empty the home of a logged-out test account except its key, and recreate the stock folders |
| `just host test-account-shell` | `*ARGS` | Start a shell for a test account without the host shell contributions; --report prints what the host still gives it, -c runs one command |
| `just host update-ask` | `host` | Build a clan machine from the main of the source setting as fetched when the command runs, with the program of that commit, diff its closure against the running system, and update it only after a yes, since clan has no confirmation step before activation, unlike nh --ask |
| `just host upgrade-cask` | `cask` | Upgrade one cask, including a `version :latest` cask such as wezterm@nightly (activation never upgrades) |

## k3d

Run the local k3d cluster and its integration tests: up, deploy, full, integration-ci, ...

| Recipe | Parameters | Description |
|--------|------------|-------------|
| `just k3d bootstrap-secrets` | `*ARGS` | Bootstrap the secrets required before first deployment (idempotent), from SOPS_AGE_KEY, which must hold only the &k3d-local identity |
| `just k3d configure-dns` | `*ARGS` | Configure CoreDNS to answer &lt;name&gt;.&lt;a.b.c.d&gt;.sslip.io in-cluster with a.b.c.d, forwarding only other sslip.io names to public DNS resolvers |
| `just k3d deploy` |  | Deploy to the k3d cluster in stages: foundation (CNI) first, since infrastructure pods cannot schedule before it is ready, then infrastructure |
| `just k3d down` |  | Delete local k3d cluster |
| `just k3d full` | `*ARGS` | Full k3d workflow: create cluster, bootstrap secrets, deploy all layers |
| `just k3d integration` | `*ARGS` | Full integration test: cluster creation, deployment, GitOps sync, and validation; runs integration-ci, so local and CI runs share one code path that needs no clone of the private manifest repository, no PAT and no network |
| `just k3d integration-ci` | `*ARGS` | Full CI integration test from local manifests (file:///manifests, no GitHub credentials): cluster, GitOps sync, tests |
| `just k3d status` |  | Show k3d cluster status |
| `just k3d test` |  | Run all kubernetes tests (foundation + infrastructure) |
| `just k3d test-coverage` | `*ARGS` | Run tests with coverage report showing tested vs deployed resources |
| `just k3d test-foundation` |  | Run only foundation tests |
| `just k3d test-infrastructure` |  | Run only infrastructure tests |
| `just k3d up` |  | Create local k3d cluster with OrbStack and bootstrap secrets; DNS is configured in deploy, after the Cilium CNI is ready |
| `just k3d wait-argocd-sync` | `*ARGS` | Wait for all ArgoCD Applications to reach Synced + Healthy status |
| `just k3d wait-ready` | `*ARGS` | Wait for kluctl-deployed foundation and infrastructure pods to be ready |

## nix

Build, check, update and measure the flake: check, check-quick, update-package, eval-identity, eval-cost, ...

| Recipe | Parameters | Description |
|--------|------------|-------------|
| `just nix bisect-nixpkgs` |  | Bisect nixpkgs commits to find which one broke the build (automatic mode) |
| `just nix bisect-nixpkgs-manual` | `command="status"` | Bisect nixpkgs commits (manual mode: start, step, status, reset) |
| `just nix build` | `profile` | Build nix flake |
| `just nix check` |  | Check nix flake |
| `just nix check-integration` |  | Run integration tests (VM tests - Linux only): the VM test framework, then every machine booting |
| `just nix check-quick` |  | Run fast validation checks (fleet pins, home exports, secrets, terraform) |
| `just nix classify-ready` |  | Print each check declared measured = false with its runs, medians, slowest run, the class its median gives and its testSizes entry's file:line |
| `just nix clean` |  | Remove build output link (no garbage collection) |
| `just nix composition` | `name` | Print each named module a host or home composes, with its route and importing file (modules/lib/composition.nix), and for a home the systems it is built for |
| `just nix dev` |  | Manually enter dev shell |
| `just nix eval-cost` | `attr before after runs="2" mode="drv"` | Measure one attribute's evaluation cost at two commits with stock nix, alternating before and after in fresh processes; mode=drv evaluates &lt;attr&gt;.drvPath, mode=keys its attribute names |
| `just nix eval-identity` | `systems="x86_64-linux aarch64-darwin" rev="" workers="2" evaluators="commit"` | Run both iets identity oracles at one commit; any difference fails |
| `just nix flake-info` |  | Print nix flake inputs and outputs |
| `just nix gc` | `keep="5" keep_since="7d" [--dry]` | Execute nix store garbage collection; --dry previews it |
| `just nix home-package-names` | `system=""` | Print the sorted package names of every home configuration for the current system (or SYSTEM's, given a builder that can realise them), from the working copy's flake, not origin/main, since the working copy is what it reports on; diff two runs to review a relocation |
| `just nix uncached` | `config` | List derivations that would be built (not cached) for a system configuration |
| `just nix uncached-machine` | `hostname` | Preview uncached derivations for a machine (its class read from flake.lib.hosts) |
| `just nix update` |  | Update nix flake |
| `just nix update-package` | `package version=""` | Update a package: realize-pin for a pinned package, its updateScript otherwise |
| `just nix verify` |  | Verify system configuration builds after updates (run before activate) |
| `just nix would-build` | `*args` | List what would really be built: the derivations no cache has that have a build step, longest first, with why and the last build's time; scripts, unpackings and downloads are only counted |

## nixidy

Render and push the local-k3d GitOps manifests: build, info, push, sync, bootstrap

| Recipe | Parameters | Description |
|--------|------------|-------------|
| `just nixidy bootstrap` | `*ARGS` | Bootstrap the ArgoCD app-of-apps, handing the cluster from kluctl to ArgoCD; needs just k3d full done, the manifests pushed to local-k3d and ArgoCD credentials for that private repository |
| `just nixidy build` | `*ARGS` | Build nixidy manifests for local-k3d environment (renders to ./result) |
| `just nixidy info` |  | Show nixidy environment info |
| `just nixidy push` | `*ARGS` | Push rendered manifests to the local-k3d private repository, after nixidy build; LOCAL_K3D_REPO overrides the target path |
| `just nixidy sync` | `*ARGS` | Build and push manifests in one step |

## obs

Query the fleet telemetry store and Langfuse: promql, sql, langfuse

| Recipe | Parameters | Description |
|--------|------------|-------------|
| `just obs agent-alerts` |  | List the fleet alerts meant for agents: the open ones, and those that ended in the last day |
| `just obs langfuse` | `*args` | Read agent traces from Langfuse Cloud, read-only: just obs langfuse [--table] traces\|trace\|session\|search\|api ... |
| `just obs promql` | `*args` | PromQL against magnetite's telemetry store: just obs promql [--table] '&lt;query&gt;' [--start T --end T --step D] |
| `just obs sql` | `db *args` | SQL against a database of magnetite's telemetry store: just obs sql &lt;db&gt; [--table] '&lt;sql&gt;' |

## secrets

Read, edit and rotate the sops secrets: show, check, edit, get, run, validate, ghsecrets, update-all-keys, provision-bridge-key

| Recipe | Parameters | Description |
|--------|------------|-------------|
| `just secrets check` |  | Check secrets are available in sops environment. |
| `just secrets edit` | `file` | Edit a sops encrypted file |
| `just secrets get` | `key` | Show specific secret value from shared secrets |
| `just secrets ghsecrets` | `repo=github_repo` | Update github secrets for repo from environment variables |
| `just secrets keys` |  | Write a page of all recorded keys to logs/keys.md, made anew each time; nothing is decrypted |
| `just secrets provision-bridge-key` | `identity bw_item=("sops-" + identity + "-user-ssh")` | Encrypt a user's Bitwarden-derived age key to the NixOS bridge recipients (secrets/bridge/&lt;identity&gt;-age-key.enc), for home-manager key delivery on NixOS |
| `just secrets run` | `+command` | Run command with all shared secrets as environment variables |
| `just secrets show` |  | Show existing secrets using sops |
| `just secrets update-all-keys` |  | Re-apply .sops.yaml's creation rules to every file in the legacy secrets/ tree (sops updatekeys); the secrets guide's procedure for changing recipients and rotating keys uses it |
| `just secrets validate` |  | Validate all sops encrypted files can be decrypted |

## terraform

Plan and apply the terranix cloud resources (Hetzner, GCP, Cloudflare; modules/terranix/): run, init, plan, apply, destroy

| Recipe | Parameters | Description |
|--------|------------|-------------|
| `just terraform apply` | `*ARGS` | Apply a saved terraform plan (reads terraform/tfplan) |
| `just terraform destroy` | `*ARGS` | Run terraform destroy |
| `just terraform init` |  | Link terraform/config.tf.json to the configuration rendered from the current tree, then initialize; deletes terraform/.terraform.lock.hcl first, so tofu init records the providers nix bundles instead of checking them against a lock file written for other provider versions |
| `just terraform plan` | `*ARGS` | Save terraform plan for review (writes terraform/tfplan) |
| `just terraform run` |  | Run terraform via the terranix flake app (init + apply, arguments not supported); deletes terraform/.terraform.lock.hcl first, so tofu init records the providers nix bundles instead of checking them against a lock file written for other provider versions |

## See also

- [Testing Guide](/about/contributing/testing/) - How to run tests and testing philosophy
- [Test Harness Reference](/development/traceability/test-harness/) - CI-local parity matrix
- [Flake Apps](/reference/flake-apps/) - Flake app reference
- [CI Jobs](/reference/ci-jobs/) - CI job to recipe mapping
- [Getting Started](/guides/getting-started/) - Initial setup guide
