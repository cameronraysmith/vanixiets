---
title: Justfile Recipes
description: Complete reference for all justfile recipes organized by functional group
sidebar:
  order: 4
---

This reference documents all justfile recipes available in the infra repository.
Run `just --list` to see available recipes or `just help` for usage information.

## Quick reference

| Group | Count | Purpose |
|-------|-------|---------|
| [activation](#activation) | 4 | System/home configuration activation |
| [nix](#nix) | 15 | Core nix operations |
| [terraform](#terraform) | 3 | Terraform/terranix infrastructure |
| [clan](#clan) | 7 | Machine building and testing |
| [docs](#docs) | 23 | Documentation site and diagrams (`docs` module) |
| [secrets](#secrets) | 9 | SOPS secrets management (`secrets` module) |
| [CI/CD](#cicd) | 25 | CI/CD operations and release management |

## Activation

Unified activation commands using nh via flake apps: `activate` at the root, and the `host` module.
All recipes accept nh flags: `--dry` (preview), `--ask` (confirm), `--verbose`.

| Recipe | Arguments | Description | CI-tested |
|--------|-----------|-------------|-----------|
| `activate` | `*FLAGS` | Auto-detect platform and activate current machine | No |
| `host darwin` | `hostname *FLAGS` | Activate darwin configuration | No |
| `host os` | `hostname *FLAGS` | Activate NixOS configuration | No |
| `host home` | `username *FLAGS` | Activate home-manager configuration | No |
| `host update-ask` | `host *FLAGS` | Build a clan machine from `origin/main`, diff its closure and update it only after a yes | No |
| `host upgrade-cask` | `cask` | Upgrade one Homebrew cask | No |
| `host bootstrap` | `*ARGS` | Idempotent post-nix bootstrap | No |
| `host bootstrap-verify` | `*ARGS` | Verify host nix, flakes, direnv and flake metadata | No |

**Examples:**

```bash
# Preview changes before applying
just activate --dry

# Apply with confirmation prompt
just activate --ask

# Activate specific darwin host
just host darwin stibnite

# Activate home-manager for user
just host home crs58 --dry
```

## Nix

Core nix operations for building, checking, and managing the flake.

| Recipe | Arguments | Description | CI-tested |
|--------|-----------|-------------|-----------|
| `flake-info` | - | Print nix flake inputs and outputs | No |
| `lint` | - | Lint nix files with pre-commit | No |
| `dev` | - | Manually enter dev shell | No |
| `clean` | - | Remove build output link (no garbage collection) | No |
| `build` | `profile` | Build nix flake (runs lint and check first) | No |
| `check` | - | Run nix flake check (full, including VM tests) | No |
| `check-fast` | `nom? push? system? remote?` | Build `checks.<system>` via nix-fast-build, skipping cached derivations; a non-native `system` runs on `remote` (`magnetite` default, or `pyrite`) | No |
| `verify` | - | Verify system configuration builds after updates | No |
| `bisect-nixpkgs` | - | Bisect nixpkgs commits (automatic mode) | No |
| `bisect-nixpkgs-manual` | `command` | Bisect nixpkgs commits (manual mode) | No |
| `update` | - | Update all nix flake inputs | No |
| `update-package` | `package version?` | Realize `version` with `nix run .#realize-pin` when `pkgs/by-name/<package>/pin.json` exists (and exit with how to obtain one when `version` is omitted); otherwise run the package's updateScript, which takes no `version` | No |

**CI:** nixbot builds `checks.x86_64-linux` and `checks.aarch64-darwin`, both required, directly rather than calling these recipes; `just check-fast auto off x86_64-linux` builds the same x86_64-linux set, and `just check-fast` on a Mac builds the darwin set.

**check-fast:** parameters are positional (`nom push system remote`); `nom` is `auto|on|off`, `push=on` uploads built paths to niks3, and `system` defaults to the native system.
A non-native `system` evaluates and builds on the `remote` host with `--no-download --retries 2`: `magnetite` adds `--remote magnetite.zt --eval-workers 4`, and `pyrite` adds `--remote pyrite.zt --eval-workers 2 --eval-max-memory-size 2048`.
Any other `remote` value fails before evaluation with the allowed values.
On both hosts `nix-eval-jobs` takes a host-wide evaluation lock, so a remote run that overlaps another evaluation waits and prints `nix-eval-jobs: waiting for the host evaluation lock held by ...` every 30 seconds.

## Terraform

Terraform/terranix infrastructure management for cloud resources.
Recipes manage Hetzner, GCP, and Cloudflare resources through the terranix configuration in `modules/terranix/`.

| Recipe | Arguments | Description | CI-tested |
|--------|-----------|-------------|-----------|
| `terraform run` | | Render the configuration, initialize, and run `tofu apply`, which asks for confirmation | No |
| `terraform init` | | Link `terraform/config.tf.json` to the configuration rendered from the current tree and run `tofu init` | No |
| `terraform plan` | `*ARGS` | Run `terraform init`, then save a plan to `terraform/tfplan` | No |
| `terraform apply` | `*ARGS` | Run `terraform init`, then apply the saved `terraform/tfplan` without asking again | No |
| `terraform destroy` | `*ARGS` | Run `terraform init`, then run `tofu destroy` | No |

**Note:** `terraform run` and `terraform init` delete `terraform/.terraform.lock.hcl` first, so `tofu init` records the providers bundled by nix instead of checking them against a lock file written for other provider versions.

## Clan

Commands for clan-based machine management.

| Recipe | Arguments | Description | CI-tested |
|--------|-----------|-------------|-----------|
| `test-quick` | - | Build the fleet, home-export, secret-encryption and terraform validation checks | No |
| `test-integration` | - | Run VM integration tests (Linux only) | No |

## Docs

The `docs` module: the documentation site (Starlight, Cloudflare Workers) and its diagrams.

| Recipe | Arguments | Description | CI-tested |
|--------|-----------|-------------|-----------|
| `docs install` | - | Install workspace dependencies (bun install) | No |
| `docs dev` | - | Start documentation development server | No |
| `docs build` | - | Build the documentation site, after `docs diagrams-build` | No |
| `docs preview` | - | Preview the built documentation site | No |
| `docs format` | - | Format documentation code with Biome | No |
| `docs lint` | - | Lint documentation code with Biome | No |
| `docs check` | - | Check and fix documentation code with Biome | No |
| `docs linkcheck` | - | Validate internal and external links | No |
| `docs test` | - | Run all documentation tests | No |
| `docs test-unit` | - | Run documentation unit tests | No |
| `docs test-e2e` | - | Run documentation E2E tests | No |
| `docs test-e2e-report` | - | Show the E2E test report | No |
| `docs test-coverage` | - | Generate documentation test coverage report | No |
| `docs test-package` | `package` | Test a workspace package (install, tests, build) | No |
| `docs deploy-preview` | `name?` | Upload HEAD as the Cloudflare Preview `<name>` (default: the branch) | No |
| `docs deploy-production` | - | Deploy to production with `wrangler deploy` | No |
| `docs deployments` | `limit?` | List recent Cloudflare deployments | No |
| `docs tail` | - | Tail live logs from Cloudflare Workers | No |
| `docs versions` | `limit?` | List recent Cloudflare versions | No |
| `docs diagrams-build` | - | Compile all typst and topology diagrams to SVG and optimize for web | No |
| `docs diagrams-compile` | `name` | Compile a single typst diagram (without optimization) | No |
| `docs diagrams-watch` | - | Watch typst diagrams for changes and recompile | No |
| `docs topology-generate` | - | Regenerate the committed fleet map under `packages/docs/diagrams/topology/` | No |

**CI:** nixbot builds the docs tests as `checks.<system>.package-vanixiets-docs-test-*` rather than calling these recipes.
`docs deploy-preview` and `docs deploy-production` run the same `deploy-docs` flake app as CI, with credentials from `secrets/shared.yaml`.
In CI the `deploy-docs` onPush effect deploys production on each push to `main`, and the `deploy-docs-preview` onEvent effect uploads pull request previews.

## Secrets

The `secrets` module: SOPS-based secrets, including maintenance of the legacy `.sops.yaml` + `secrets/` tree; see the [secrets guide](/guides/secrets-management/#changing-recipients-and-rotating-keys) for the procedures that use them.

| Recipe | Arguments | Description | CI-tested |
|--------|-----------|-------------|-----------|
| `secrets show` | - | Show existing secrets using sops | No |
| `secrets check` | - | Check secrets are available in sops environment | No |
| `secrets edit` | `file` | Edit a sops encrypted file | No |
| `secrets get` | `key` | Show specific secret value from shared secrets | No |
| `secrets run` | `+command` | Run command with all shared secrets as env vars | No |
| `secrets validate` | - | Validate all sops encrypted files can be decrypted | No |
| `secrets ghsecrets` | `repo?` | Update GitHub secrets from sops | No |
| `secrets update-all-keys` | - | Re-apply `.sops.yaml` rules to every file under `secrets/` (`sops updatekeys`) | No |
| `secrets provision-bridge-key` | `identity bw_item?` | Encrypt a user's Bitwarden-derived age key to the NixOS bridge recipients (`secrets/bridge/<identity>-age-key.enc`) | No |

## CI/CD

CI/CD operations and release management.

| Recipe | Arguments | Description | CI-tested |
|--------|-----------|-------------|-----------|
| `ci list-packages-json` | `*ARGS` | List, as JSON, the packages whose package.json declares a `release` configuration | No |
| `test-package` | `package` | Test package (install, tests, build) | No |
| `ci release` | `*args` | Run the `release` flake app with passthrough arguments | No |
| `ci release-package` | `package --dry-run?` | Release a package with semantic-release; `--dry-run` runs semantic-release's `--dry-run` | No |
| `ci renovate` | `dry_run?` | Preview renovate's decisions (dry run by default) | No |

**CI:** releases run only in the `release-packages` effect on pushes to `main`, which calls the `release` flake app directly.
Preview a release locally with `just ci release-package docs --dry-run`: semantic-release's `--dry-run` with the production plugins, so `GITHUB_TOKEN` is required.

## See also

- [Testing Guide](/about/contributing/testing/) - How to run tests and testing philosophy
- [Test Harness Reference](/development/traceability/test-harness/) - CI-local parity matrix
- [Flake Apps](/reference/flake-apps/) - Flake app reference
- [CI Jobs](/reference/ci-jobs/) - CI job to recipe mapping
- [Getting Started](/guides/getting-started/) - Initial setup guide
