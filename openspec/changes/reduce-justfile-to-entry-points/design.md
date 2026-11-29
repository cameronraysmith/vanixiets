## Context

Measured on 2026-11-28; every count and list below is from `logs/justfile-inventory-20261128-161612.md`, which has the per-recipe table, the reference sites and the rename map.

- `justfile`: 2,144 lines, 182 recipes, 19 `[group]`s plus 4 ungrouped recipes, 2 private. 36 recipes are shebang scripts (842 body lines); 16 more exceed 3 body lines without a shebang; 40 short recipes still hold shell control or a `{{ if }}` conditional.
- Nothing reads it: `modules/formatting.nix` runs nixfmt only, prek runs treefmt and gitleaks, `just --fmt --check` fails today (2-space bodies; `--fmt` writes 4).
- Inline scripts call commands the default dev shell lacks (`jq` in 8 recipes, `gh`, `kubectl`, `bw`, `cachix`, `curl`, `act`, `gitleaks`, host-provided `nix-eval-jobs`, `launchctl`, `home-manager`, `darwin-rebuild`, `nixos-rebuild`).
- Use: the session archive shows 875 `just` calls by agents in 60 days, concentrated in eleven recipes (`comment-gate` 142, `lint` 122, `obs-sql` 72, `activate` 61, `obs-promql` 58, `check-ifd` 49, `drv-diff` 48, `agents-relock` 27, `agents-skills-index` 25, `agents-context` 24, `update-package` 23); atuin shows personal use of `activate` and `upgrade-cask` only.
- Precedent for the target shape: `publish` and `rebuild-join` are one line each, `nix run "git+file://$PWD?rev=$(git rev-parse origin/main)#<app>" -- "$@"` over `pkgs/by-name/vanixiets-publish` (Python with `test_publish.py`); `comment-gate` runs `pkgs/by-name/comment-gate` (Python with fixtures). `clan-update-ask` landed on `main` on 2026-11-28 (PR 4565, `1f8245515bf2`) as the first recipe written under this rule, and serves as its prototype: `pkgs/by-name/clan-update-ask` is a `writeShellApplication`, shellcheck-clean with no exclusions, whose `runtimeInputs` are clan (the clan-core input's default package, reached through the by-name scope's `inputs`), coreutils, git, jq, nix, dix and openssh; `modules/apps/clan-update-ask.nix` makes it an app; its recipe is one line pinned to `origin/main`; its size class is in `modules/checks/packages.nix`. D12 records what it taught.
- Callers outside the justfile: `.github/workflows/test-cluster.yaml` runs `just k3d-integration-ci`; the `.#k3d-full` and `.#k3d-integration-ci` apps run `just` recipes and carry `pkgs.just` in their runtime inputs; Renovate on magnetite runs `just bun-repin-playwright` as a post-upgrade task (`.github/renovate.json`), allowed by `modules/nixos/renovate.nix`'s `allowedCommands`, which the `renovate-allowed-commands` check pins.
- Living specs naming recipes: `repository-shape-interface`, `secret-custody-interface`, `skill-marketplace-publication-interface`, `bare-metal-install-path`, `fleet-package-set-interface`, `host-composition-interface`, `host-user-attachment-interface`, `refactor-identity-oracle-interface`, `third-party-plugin-dependency` (24 lines in 9 specs).
- A hand-maintained page, `packages/docs/src/content/docs/reference/justfile-recipes.md`, lists recipes by group with counts that already disagree with the justfile.
- `just` 1.59.0 is the version of the dev shell and the nixpkgs pin. The reference copies read are `casey/just` at `62784c2` (README, CHANGELOG) and `project-oak/oak` at `2f98570d`.

## Goals / Non-Goals

**Goals:**
- A recipe is a short, logic-free entry point; logic lives where shellcheck, declared dependencies and tests reach it.
- A pure check holds that rule and shrinks its exception list to empty as families migrate.
- Dead recipes are gone before anything is migrated or renamed.
- The justfile is a root of the most-used entry points plus namespaced topic modules, and every live reference names a recipe that exists.

**Non-Goals:**
- Changing what any surviving recipe does. Migration moves logic; behaviour changes are separate changes.
- Rewriting historical text: `openspec/changes/archive/`, `docs/notes/`, `logs/` and completed task evidence in active changes keep the names they were written with.
- Replacing `just` for people or agents; replacing GitHub Actions workflows.

## Decisions

### D1: What a recipe may contain

- **Choice**: A recipe body is at most 3 lines (`N = 3`), counted on the dumped body, and each line is one of:
  1. one command running a flake app or package: `{{nix_cmd}} run .#<app> -- "$@"`, or pinned per D3;
  2. one command of the dev shell or the host with literal arguments and recipe parameters (`prek run --all-files`, `bun run build`, `sops {{file}}`, `chainsaw test kubernetes/tests/local-k3d/`);
  3. `@just --list <module>` in a module's `[private]` default recipe.
  Attributes are not logic and are encouraged: `[working-directory(...)]` (replaces `cd x &&`), `[env(NAME, VALUE)]` (replaces `VAR=value cmd`), `[positional-arguments]` with `"$@"` (replaces `{{ if x == "" { "" } else { ... } }}` forwarding), `[confirm(...)]` for destructive entry points, `[group]`, `[doc]`, `[private]`, `[default]`.
  **Logic** is anything that decides or composes: a shebang or `[script]` recipe; shell control operators `|`, `||`, `&&`, `;`, a trailing `\`; `if`, `case`, `for`, `while`, `trap`; command substitution other than the two allowed pins `$(git rev-parse origin/main)` and `$(nix eval --raw --impure --expr builtins.currentSystem)`; a just conditional `{{ if … }}`; more than one command whose output or status another uses. Several sequential commands with none of these (`rm -f terraform/.terraform.lock.hcl` then `nix run .#terraform`) are not logic and fit in N.
  **Allowed exceptions without a list entry**: setting environment through `[env]` and running one command; a recipe that only depends on other recipes (`all: build test`); `@just --list <module>`.
- **Rationale**: every current entry-point recipe fits once `cd … &&` becomes `[working-directory]`, `@echo` banners go and conditionals become `"$@"`; three lines admit a lock-file cleanup before a run without admitting a script.
- **Alternatives considered**: `N = 1` (forces packages for two-step sequences that are not logic); `N = 5` (admits a `cd`, a substitution and a fallback in plain lines); extracting shebang bodies and shellchecking them in place (lints, but declares no dependencies and allows no test).

### D2: Where logic goes

- **Choice**: `pkgs/by-name/<name>/package.nix`. Shell logic is `writeShellApplication` with every command in `runtimeInputs` (shellcheck runs at build, `set -euo pipefail` is implied, the declared commands are put first on PATH). Logic that parses JSON or logs, compares versions, or runs past about a page is `writers.writePython3Bin` (flake8 at build), with tests beside it as `vanixiets-publish` and `comment-gate` have. Related recipes fold into one package with subcommands (D8). Where behaviour can go wrong (argument mapping, parsing, a secret's path through a pipe), a check under `modules/checks/` runs the package against fixtures or stubs, with a `testSizes.checks` entry and a negative control. The package is exposed as a flake app where it is run from a recipe, as `modules/apps/clan-update-ask.nix` does. `writeShellApplication` keeps the caller's PATH after the declared commands (`inheritPath ? true` in the pinned nixpkgs), so an undeclared command still resolves on a host that has it; recipe packages set `inheritPath = false` and declare every command, stock `nix` included (D12), and keep `true`, with the reason beside `runtimeInputs`, only where the host's `nix-eval-jobs` or `/opt/homebrew/bin/brew` must be used (D14).
- **Rationale**: the package build is the regulator inline scripts lack: shellcheck, declared dependencies, and a place for tests. Recipes stop depending on whatever the caller's PATH holds for the declared commands.
- **Alternatives considered**: scripts under `scripts/` called by path (no declared dependencies, no build); flake apps defined inline in `modules/apps/*.nix` without a package (the repository's newer apps already go through `pkgs/by-name`).
- **Boundary**: first-party source; the package is source, the store path is delivered at build, so a change to a package is effective at the next `nix run`, with no activation.

### D3: Which revision a recipe runs

- **Choice**: A recipe runs `git+file://$PWD?rev=$(git rev-parse origin/main)#<app>` when its package acts outside the working tree (a forge, a remote host, a secret file, the shared jj state) or judges the change under review: `publish`, `rebuild-join`, `clan-update-ask`, `comment-gate`, the docs deploys, `provision-bridge-key`. It runs `.#<app>` when its subject is the working copy's own outputs: builds, evaluations, diffs, checks, `activate` on this host, regeneration of committed files.
- **Rationale**: `nix run .#<app>` evaluates the shared working copy, dirty and holding other agents' unpublished changes, so the tool that runs is whatever that tree holds at that moment; a dirty join must not change the tool that publishes it, deploys from it or judges it. A tool whose subject is the working copy must see the working copy.
- **Alternatives considered**: pin everything (tools under development could not be tried from the recipe); pin nothing (a change could weaken its own gate). A change to a pinned package is tried with `nix run .#<app>` directly until it lands.
- **Boundary**: source-versus-delivered: the pinned recipe runs what `origin/main` delivers, not the source in the working copy.

### D4: The check

- **Choice**: `checks.x86_64-linux.justfile-entry-points`, a `runCommand` over a fileset of `justfile` and `justfiles/*.just`, running `just --dump --dump-format json` (no recipe runs; `--dump` parses without evaluating backticks) and walking `.recipes` and `.modules.<m>.recipes` recursively. It fails, naming the module path, on a recipe with `shebang: true` (which a `[script]` recipe also dumps, with a `script` attribute), a body of more than N lines, or a body line matching the logic patterns of D1; on a module whose `settings.working_directory` is not the repository root; and on an `import?` or `mod?` statement in the source. An exception list in the check module maps a recipe's module path to the sha256 of its dumped body; an entry fails the check when its recipe no longer violates (so the list shrinks as families migrate), when its body hash differs (so an excepted recipe cannot grow unnoticed), or when it names no recipe. The check also judges a committed fixture justfile with one recipe per violation kind and one of each allowed form, and fails unless each violation is reported and each allowed form passes (negative control).
- **Size and system**: small expected (one `just --dump` and `jq` over two small inputs); declared `class = "medium"; measured = false;` until three nixbot runs measure it, as `modules/checks/README.md` requires; x86_64-linux only, since the derivation does not depend on the system.
- **Fact established**: that every recipe in the tracked justfile tree is an entry point, so no shell logic sits where no shellcheck, no dependency declaration and no test reaches it. No evaluation, build or existing check reads recipe bodies; prek and treefmt do not touch the justfile.
- **Alternatives considered**: a prek hook (local only, skippable, not on the pull-request gate); `just --fmt --check` (formatting only); an exception list in the justfile via `[metadata(...)]` (1.42.0; too easy to add in the same edit that adds the script).
- **Trust boundary**: form, not behaviour. It cannot stop an exception being added, only make the addition a reviewable diff in a check module.

### D5: Delete dead recipes first

- **Choice**: Delete 42 recipes (348 body lines, 7 inline scripts), each with no live reference beyond ones the deleting commit removes and no agent or atuin use in 60 days:
  - broken: `ci-run-watch`, `ci-status`, `ci-logs`, `ci-logs-failed`, `ci-validate`, `ci-debug-job` (default workflow `ci.yaml` renamed `cd.yaml` in 14899b1e4, 2026-04-16; CI runs on nixbot), `test-flake-workflow`, `list-workflows` (`ci.yaml`/job `nixci` gone; `act` undeclared), `ratchet-pin`, `ratchet-unpin`, `ratchet-update`, `ratchet-upgrade` (`.github/workflows/flake.yaml` does not exist), `seed-dotenv` (`.template.env` removed in e5b3790dc), `debug-build`, `debug-list` (`.#debug` is the flake-parts debug output), `get-kubeconfig` (`secrets/shared.yaml` has no `KUBECONFIG`);
  - retired cachix: `test-cachix`, `cache-darwin-system`, `export`;
  - duplicates: `clan-show`, `clan-metadata` (= `flake-info`), `test` (= `check`), `new-secret` (body identical to `edit-secret`), `home-manager-build`, `home-manager-switch`, `home-manager-bootstrap-build`, `home-manager-bootstrap-switch`, `darwin-bootstrap` (= the `.#home`, `.#home-bootstrap`, `.#darwin` apps), `darwin-build`, `nixos-build`, `build-machine` (= `build <attr>`), `build-all` (hard-codes 4 of 10 hosts, against the host-list requirement), `k3d-deploy-foundation`, `k3d-deploy-infrastructure` (one-line wrappers of `nix run .#k8s-deploy-local-k3d-*`);
  - stale: `nixos-bootstrap` (hand partitioning over ssh from the 2024 init; the bare-metal install path supersedes it), `nixos-vm-sync`, `bootstrap-shell`, `nix-flake-io` (112 lines, never used or referenced), `sops-load-agent`, `list-packages`, `validate-package`, `check-cached`.
  Further deleted, on the use and duplication evidence of D14: `darwin-test`, `nixos-test` (they bypass the `.#darwin` and `.#os` apps), `nixidy-full`, `openwiki-refresh`, `scan-secrets`, `scan-staged` (gitleaks runs in prek), `gc-dry` (`gc` takes `--dry`), and the 13 `container-*` recipes with the `_containers` variable (D14). That makes 62 recipes deleted and 120 kept. `test-integration` stays, as an exception entry, until `k3s-nixos-vm-tests` restores or removes the checks it builds.
- **Rationale**: each later step (check baseline, module split, migration, documentation) costs work per recipe.
- **Alternatives considered**: deleting every recipe with no reference (69), which would remove recipes in recent use.

### D6: Modules

- **Choice**: The root `justfile` keeps the eleven most-used or cross-cutting entry points, `default`/`help`, `activate`, `lint`, `check-fast`, `check-ifd`, `comment-gate`, `drv-diff`, `drv-diff-rejudge`, `publish`, `rebuild-join`, then a module table. Eleven modules, each `justfiles/<name>.just`, loaded as `[doc("…")] [group("…")] mod <name> 'justfiles/<name>.just'`, each with `set working-directory := '..'`, `import 'common.just'` and a `[private] [default] list: @just --list <name>`:
  | module | from groups | recipes | examples |
  |---|---|---:|---|
  | `nix` | nix, clan (rest) | 19 | `just nix check`, `just nix update-package`, `just nix composition` |
  | `host` | activation, bootstrap (rest) | 7 | `just host darwin`, `just host update-ask magnetite` |
  | `agents` | agents (rest) | 8 | `just agents relock`, `just agents context` |
  | `bun` | bun | 11 | `just bun holds`, `just bun repin-playwright` |
  | `docs` | docs, diagrams, `test-package` | 23 | `just docs build`, `just docs deploy-preview` |
  | `k3d` | k3d | 15 | `just k3d integration-ci` |
  | `nixidy` | nixidy | 5 | `just nixidy build` |
  | `secrets` | secrets, sops, `ghsecrets` | 9 | `just secrets update-all-keys`, `just secrets ghsecrets` |
  | `terraform` | terraform | 5 | `just terraform plan` |
  | `obs` | observability | 3 | `just obs sql`, `just obs promql` |
  | `ci` | `renovate`, `release`, `release-package`, `list-packages-json` | 4 | `just ci renovate` |
  `test-package` runs a workspace package's bun test suites, so it joins `docs`, whose packages it tests; `ghsecrets` sets repository secrets from sops, so it joins `secrets`.
  `justfiles/common.just` holds `nix_cmd` and `nix_stock` and is imported by the root and by every module, because variables do not cross modules (1.56.0: "Don't resolve submodule variables to parent module variables"); duplicate imports are allowed since 1.37.0. The module path is explicit because `docs/`, `secrets/` and `terraform/` directories exist at the root, where the default lookup (`<name>.just`, `<name>/mod.just`, `<name>/justfile`) would land.
  The full recipe-to-module map is in the inventory log.
- **Rationale**: entry points by topic; a family's edits touch one small file, not a 2,144-line file several agents share; `just --list` shows eleven recipes and eleven modules instead of 182 recipes.
- **Alternatives considered**: more, finer modules (`k8s` vs `k3d`+`nixidy`, `diagrams` apart from `docs`) or fewer (`dev` holding everything not root); groups only, in one file (no namespacing, no conflict relief).
- **Features and their versions** (all in 1.59.0): `mod` stable 1.31.0 (path form 1.20.0, directory path 1.31.0); `import` stable 1.18.0, `import?`/`mod?` 1.21.0, duplicate imports 1.37.0; `set working-directory` 1.33.0, const expressions there 1.46.0; `[working-directory]` attribute 1.38.0; `[group]` on modules 1.33.0; `[doc]` 1.27.0, on modules 1.32.0; `[default]` 1.43.0; `[private]` modules hidden from `--list` 1.47.0; aliases to module recipes 1.40.0, listed in `--list` 1.56.0, aliases to modules 1.55.0, full recipe path for alias targets in `--show` 1.57.0; `[positional-arguments]` 1.29.0; `[confirm]` 1.17.0, prompt 1.23.0; `[env]` 1.47.0; `[parallel]` 1.42.0, `--jobs` 1.56.0; `[script(…)]` 1.32.0 (unstable), `[script]` and `set script-interpreter` 1.33.0, stable 1.44.0; `--fmt` stable 1.50.0 with `--check`; `--dump` JSON `private` 1.37.0, `source` 1.39.0, `module_path` 1.50.0, `--json` synonym 1.48.0; `--global-justfile` 1.18.0.
- **Where oak's idioms are older**: oak repeats `[working-directory: ".."]` on recipes in `containers.just` where the module-level `set working-directory` (1.33.0) suffices; it describes modules with a comment above `mod` where `[doc]` (1.32.0) and `[group]` (1.33.0) on the `mod` item now place modules in `--list` groups; one module's `default` recipe is public where `[private]` plus `[default]` (1.43.0) hides it; its shebang recipe with `set -euo pipefail` predates `[script("bash", "-euo", "pipefail")]` (1.44.0), though this design forbids both. Oak's `import? "justfile.local"` is D9.
- **Observed in 1.59.0**: in a scratch justfile, an alias at the root to `nix::lint` dumps `"target": "lint"` without the module path; the reference check needs only the alias's name, which the dump gives, and `just --show <alias>` prints the full recipe path (since 1.57.0) where the target matters.

### D7: References move in the commit that moves the name

- **Choice**: A commit that removes or renames a recipe updates, in the same commit, every live reference: `packages/docs` (the generated recipe reference, D10), READMEs, skills and agent-context fragments under `modules/home/ai/plugins/**`, `.github/workflows`, `.github/renovate.json` with `modules/nixos/renovate.nix`, Nix code and help text under `modules/` and `pkgs/`, `modules/devshells/default.nix` comments, living specs (edited directly, with their row in `packages/docs/src/content/docs/development/traceability/satisfaction.md` and `openspec validate --specs --strict`, as `openspec/config.yaml` allows for restating behaviour on main), and unchecked tasks and open text in active changes. History keeps its names: `openspec/changes/archive/`, completed task evidence, `docs/notes/`, `logs/`.
  The surface for the module split is 444 lines in 140 files (inventory log: docs 43 files, skills and agent context 11, modules 24, pkgs 5, CI 2, living specs 9, active changes 46).
  A sibling check, `checks.x86_64-linux.justfile-references`, extracts `just <name> [<name>]` invocations (with the backtick, line-start, `$ `, `-c `, `run:`, `&&`, `;`, `(` or quote prefix the inventory used) from those live locations and fails, naming file and line, when one names no recipe, module recipe or alias; it also fails when a package under `pkgs/by-name/` or an app under `modules/apps/` lists `pkgs.just` as a runtime input, so recipes call packages and never the reverse. The one exception kept past the migration is `pkgs/by-name/justfile-reference` (D10), which reads the justfile with `just --dump` and runs no recipe. Size and system as D4. Fact established: that the names the repository tells people and agents to type exist, which nothing else observes.
  Fleet-wide skills under `modules/home/ai/plugins/**` also serve other repositories and give generic examples (`preferences-style-and-conventions` suggests "a task runner like `just test`"). The check keeps a list of such file and name pairs, each with its reason and each failing when its file no longer contains the name, so an example is excused by a reviewable entry, never by narrowing the scanned locations. The list covers two kinds only: generic examples in fleet-wide skills, and illustrative examples in decision records (ADR 0002 shows hypothetical recipe names to illustrate its pattern, and a dated record is not rewritten).
  In Markdown the check reads only inline code spans and fenced code blocks, and in a `#` comment only its code spans, because a command a reader is meant to run is code-formatted there, while the prefixes alone match prose such as "just in case" or "(just one server)".
  It does not read `openspec/changes/`: proposals in flight name recipes that do not exist yet, and the archive names recipes that no longer do.
  Transitional root aliases cover only names delivered later than the merge: skills and agent context reach a host's agents at that host's activation. Twelve names: `check`, `eval-identity`, `agents-install`, `agents-relock`, `agents-skills-index`, `agents-marketplace`, `agents-marketplace-remote`, `agents-context`, `test-quick`, `docs-lint`, `docs-check`, `run-with-secrets`. They go in a close-out commit once the deploy record shows every host activated at or after the split. A thirteenth, `bun-repin-playwright`, keeps Renovate's post-upgrade task on magnetite working between the `bun` module's commit and the Renovate switch of D11, and goes with that switch.
  Where a skill or agent-context source feeds a committed generated file (the compiled agent context, the skills marketplace and index, which `skills-marketplace-drift` and `agent-skills-index` judge), the same commit regenerates it.
- **Rationale**: a name and its references moving together is the only way the references check can pass at every commit; aliases kept forever would double the surface and hide stale text.
- **Alternatives considered**: permanent aliases for every renamed recipe (about 109 more names in `--list`); no aliases (agents on hosts not yet activated read names that fail).
- **Boundary**: source-versus-delivered: skills and agent context are delivered at activation, Renovate's allowlist at magnetite's deploy; both are the reason for ordering in the migration plan.

### D8: Migration families, in order

Longest and most used first; each family is one package with subcommands where its recipes belong together, one commit (or one per package), with its references.

1. `clan-update-ask`: landed (PR 4565) in this shape; it is the prototype of D12, not a migration. It moves to `just host update-ask` at the split, and its extension is the follow-up of D13.
2. check: `check-fast` (30 lines), `check-ifd` (28), `check-uncached` (14), `check-uncached-machine` (11), `eval-identity` (5), `check` (4) into `pkgs/by-name/vanixiets-check` (shell) with `fast`, `ifd`, `uncached`, `uncached-machine`, `identity`, `flake` subcommands; 84 agent calls in 60 days. Test: the `--remote` and evaluator argument mapping and the error extraction of `ifd` against fixtures.
3. bun: `_bun-hold-scan` (69), `bun-update-latest-stable` (34), `bun-holds` (11), `bun-repin-playwright` (11), `_json-cmd` (10), `bun-bump-all` (6) and the one-liners into `pkgs/by-name/bun-deps` (Python: range arithmetic and JSON) with `holds`, `check-holds`, `repin-holds`, `repin-playwright`, `bump`, `update-latest-stable`. Test: hold scan over fixture `package.json`/`renovate.json`. Renovate's post-upgrade task becomes `nix run .#bun-deps -- repin-playwright`, in the order D11 gives.
4. renovate: `renovate` (138) into `pkgs/by-name/renovate-preview` (Python: the summary table from the JSON log; the token check stays shell-side or moves in) with a fixture test of the summary.
5. secrets: `provision-bridge-key` (39), `validate-secrets`, `show`, `update-all-keys` into `pkgs/by-name/vanixiets-secrets` (shell). Test with stub `bw` and `sops`: the derived key never appears on argv or disk, as `secret-custody-interface` requires.
6. activation: `activate` (9) and `activate-darwin`'s Homebrew step into `pkgs/by-name/vanixiets-activate` (shell), dispatching to `.#darwin`, `.#os`, `.#home`.
7. nix maintenance: `update-package` (20) into `pkgs/by-name/update-package` (shell; `pin.json` versus `nix-update`) with a fixture test; `home-package-names` and `gc-dry` become one-line entry points.
8. agents: `agents-skills-index` (11) into a write mode of `apm-skills-compose` or a small `apm-skills-index-write` package; `comment-gate`'s revision resolution (7) into the `comment-gate` package (`--rev`), pinned per D3.
9. docs and diagrams: `diagrams-build` (23), `topology-generate` (8) into `pkgs/by-name/docs-diagrams` (shell: typst, d2, svgo) with `build` and `topology`.
10. k3d: `k3d-deploy` (40) into the `.#k3d-full` app's script, and the app and `.#k3d-integration-ci` stop calling `just` (`nixidy-full` is deleted, D14).
11. containers: no package; the 13 recipes are deleted (D14), and the containers documentation names the `nix run .#<name>Container-<target>` and `.copyToDockerDaemon` commands that `.github/workflows/containers.yaml` and a person use.

### D9: No `import? "justfile.local"`

- **Choice**: Neither `import? "justfile.local"` nor a home-directory import in the committed justfile. Personal recipes live in `just --global-justfile` (`just -g`, `$XDG_CONFIG_HOME/just/justfile`, 1.18.0).
- **Rationale**: the working copy is shared by concurrent agents, so a file there changes every agent's command surface mid-task; a recipe name it duplicates is an error without `allow-duplicate-recipes`, which breaks every `just` call in the working copy; the checks read the tracked tree only, so a local file makes local and gate disagree; jj snapshots an untracked file unless it is ignored.
- **Alternatives considered**: oak's two optional imports (fit a single-developer clone, not a shared working copy).

### D10: The recipe reference page is generated

- **Choice**: `packages/docs/src/content/docs/reference/justfile-recipes.md` is generated from `just --dump --dump-format json` (module, recipe, parameters, doc comment) by the `justfile-reference` package, written into the tree by `just docs reference` and committed, and `checks.x86_64-linux.justfile-reference-fresh` fails while the committed page differs from the package's output; it replaces the hand-maintained page. Notes the old page carried about a recipe move into that recipe's doc comment, so they reach the generated page.
- **Rationale**: the page already disagrees with the justfile; generating it removes one rename surface. It is generated and checked rather than generated at docs build because that is how this repository keeps generated files (`fleet-topology-fresh` with `just docs topology-generate`, `skills-marketplace-drift` with `just agents marketplace`), because local `astro dev` and the docs linkcheck then keep the page, which eight pages link to, and because a justfile edit then rebuilds only the check rather than the docs derivation and its tests.
- **Alternatives considered**: deleting the page and pointing at `just --list`; generating it at docs build (no page in local builds, and every justfile edit rebuilds the docs).

### D11: Order of work

- **Choice**: delete dead recipes (D5) → land both checks with today's violators as exceptions (D4, D7) → split into modules (D6), mechanically, body text unchanged except `cd x &&` to `[working-directory]`, `VAR=` to `[env]`, `{{ if }}` forwarding to `"$@"`, `@echo` banners dropped, with every rename, its references and the transitional aliases in one commit per module, and `just --fmt` applied → migrate families (D8), each commit removing its exception entries → remove the transitional aliases.
  For Renovate: first deploy magnetite with `allowedCommands` accepting `nix run .#bun-deps -- repin-playwright`, then change `.github/renovate.json`, then remove the old pattern and `pkgs.just` from `runtimePackages`.
- **Rationale**: deleting first shrinks everything after it; the checks before the split judge the split; splitting before migrating means each family migration edits one small module and never renames again, and families can migrate in parallel without colliding in one file.
- **Alternatives considered**: migrate before splitting (every migration edits the shared 2,144-line file, and the exception list is rekeyed at the split anyway); split first, then delete (renames and documents 62 recipes about to go).

### D12: What the `clan-update-ask` prototype settles

Each lesson below is a decision for every recipe package of its kind; the interface requirements carry those that a reader or a check can observe.

1. **Pinning has a mechanism, not only a policy.** `nix run .#x` evaluates the shared, dirty tree (D3). A package that acts beyond the working tree runs from the `origin/main` pin.
2. **A package that drives clan works on a throwaway clone.** clan resolves any `file:` or `git+file:` flake to the live working tree whatever its `rev`, and acts on it: inventory migrations, vars generators, secret upload. Such a package clones the repository with `git clone --shared` at `origin/main` into a temporary directory removed on exit, passes the clone as `--flake`, sets `CLAN_NO_COMMIT=1`, and warns if the clone's status is non-empty afterwards. The same applies to any tool that writes into the flake it is given.
3. **Flake-input tools are declarable.** The by-name scope passes the flake's `inputs`, so a package lists `inputs.<input>.packages.${stdenv.hostPlatform.system}.<pkg>` in `runtimeInputs` instead of relying on PATH. No family needs a tool it cannot declare for this reason.
4. **A package that hands an evaluated drvPath to a later store operation declares stock `pkgs.nix` in `runtimeInputs`**, as `clan-update-ask` does. iets in classic mode computes drvPaths in `nix eval` and `nix derivation show` without writing the `.drv` (iets `docs/reference/classic.md:560-565` at the pinned `cdc7dca5`), while iets `nix build` and `nix-eval-jobs` write them; stock Nix 2.35.6 `nix eval` writes them unless `--read-only` (`primops.cc:1859`). Reproduced on stibnite; the repository context states it in agent-context fragment 16. A drvPath from the host's `nix` on an iets host can therefore name a `.drv` that is not in the store when `nix build '<drv>^*'` or a copy reads it.
5. **Remote work runs on the target.** A package that builds for another host evaluates here (the `drvPath` from the clone) and builds and diffs there (`nix build --eval-store auto --store ssh-ng://<user>@<fqdn> '<drv>^*'`, then the diff over ssh); building here and copying back took 15 minutes for magnetite, on the target 24 s, evaluation included. It works against a darwin target as a non-root deploy user.
6. **Commands run on another host are not covered by `runtimeInputs`.** They are whatever the target's PATH holds, so the package checks for each (`command -v dix`) and declares a fallback (`nix store diff-closures`), or fails with a message naming the missing command.

- **Boundary**: source-versus-delivered: lessons 5 and 6 concern the target host's delivered system, which the package's build cannot see.

### D13: Extending `clan-update-ask`: a follow-up change under the same rules

- **Choice**: The extension planned for `clan-update-ask` goes in a follow-up change, bound to its own Linear story and to D2, D3 and D12, proposed by task 6.1 with the requirements below as its seed. It does not go in this change.
- **Rationale**: it changes what a deploy tool shows and when it refuses, a behaviour change this change's non-goals exclude; its acceptance needs updates of real servers (magnetite, cinnabar) and a darwin host, which would hold the justfile restructuring open; and it touches only `pkgs/by-name/clan-update-ask`, so it does not conflict with the module split or the other families.
- **Seed requirements** (interface stratum; trust boundary: what the package can read from the clone's evaluation, the new system's store paths and the target over ssh; not that the update then succeeds):
  - *Secrets manifest diff.* Under the closure diff, the tool SHALL print each secret the new system declares or no longer declares, with its path, owner, group and mode, against the running system's. Scenario: WHEN a vars generator's file changes owner from `root` to a service user THEN the line shows the path with both owners and is marked as a hard stop.
  - *Unit actions.* For a NixOS target, the tool SHALL print the units that `switch-to-configuration dry-activate` of the new system would stop, start, restart and reload, run on the target. Scenario: WHEN the update changes a service's unit file THEN that unit appears under restart.
  - *Boot artefacts.* The tool SHALL print whether the kernel, initrd and bootloader of the new system equal the running system's. Scenario: WHEN only a userland package changes THEN all three print as unchanged.
  - *Accounts.* The tool SHALL print declared users and groups whose uid or gid differs from the target's `getent` result, or which the target lacks. Scenario: WHEN a new user is declared with uid 1001 and uid 1001 belongs to another account on the target THEN the line names both.
  - *CI idle on magnetite.* Before asking, for magnetite the tool SHALL print whether any nixbot build or evaluation is running, ignoring nixbot's permanent `niks3 push --stdin` worker. Scenario: WHEN an evaluation is running THEN the tool prints it and the prompt says so.
  - *Hard stops.* When a secret's owner or mode changes, or the kernel changes on a server, the tool SHALL require the host name typed in full instead of `y`. Scenario: WHEN a hard stop is shown and the answer is `y` THEN the host is not activated and the tool says which hard stop applied.
  - *Checked behaviour.* A check SHALL run the tool's comparison logic against fixture manifests, unit lists and `getent` outputs, with a negative control per hard stop. Scenario: WHEN the owner comparison is mutated to ignore owners THEN the check fails.
- **Alternatives considered**: add the requirements to this change (couples a deploy-tool behaviour change to a mechanical restructuring); extend the tool ad hoc (no requirements, no check, against D2).

### D14: Scope settled before building

Each item was decided with the person steering on 2026-11-28, on the evidence in the inventory log.

- **N is 3** (D1): every entry point fits; a smaller budget would force packages for sequences that are not logic.
- **`just` stays the entry layer for the root and for nix, host, agents, bun, docs, secrets, obs, terraform, k3d and nixidy**: those are typed daily or called by CI. **The `containers` module is dropped**: no use in 60 days, references only in its own docs page, and `containers.yaml` builds and pushes without it; its docs name the `nix run` commands instead. **`ci` shrinks to `renovate`, `release`, `release-package`, `list-packages-json`**.
- **Kept although unreferenced**: `upgrade-cask` and `bun-outdated` (recent use; one-line entry points). **Folded**: `bun-update-latest-stable` into `bun-deps` (recent use, 34 lines of logic). **Deleted**: `darwin-test`, `nixos-test`, `nixidy-full`, `openwiki-refresh`, `scan-secrets`, `scan-staged`, `gc-dry` with `gc --dry` replacing it (no use; duplicates or covered by prek). **Kept with references**: `verify`, `test-quick`, `test-package`, `release-package`. **Left to its change**: `test-integration`.
- **Cachix**: `test-cachix`, `cache-darwin-system` and `export` are deleted; `ghsecrets` stays while `containers.yaml` and `pr-merge.yaml` consume the secrets it sets, and `check-secrets` stops naming cachix.
- **The root set is the eleven of D6**; `obs sql` and `obs promql` live in `obs` with no alias, being referenced in one docs page only.
- **Aliases are transitional only** (D7): twelve for activation-delivered names plus `bun-repin-playwright` for Renovate; none permanent.
- **No `import? "justfile.local"`** (D9); personal recipes go in `just -g`.
- **Order is delete, checks, split, migrate** (D11), detailed commit by commit in `plan.md`.
- **Formatting is enforced by treefmt's `programs.just`** (present in the pinned treefmt-nix, running `just --fmt --unstable` per file, with an `indentation` option), enabled in the scaffold commit with just's default 4-space indentation, so `just --fmt --check` and the existing `treefmt` check agree.
- **`comment-gate` runs from `origin/main`** (D3); a change to the gate is tried with `nix run .#comment-gate`.
- **The recipe reference page is generated** (D10).
- **`justfile-references` is built** (D7), so a missed reference fails.
- **Renovate's post-upgrade task calls `nix run .#bun-deps -- repin-playwright`**, and `pkgs.just` leaves its `runtimePackages`, in the D11 order.
- **`inheritPath = false` by default** for recipe packages, `nix` (stock, D12 item 4) declared; `true` with the reason beside `runtimeInputs` only for packages that must use the host's `nix-eval-jobs` or Homebrew (the check, activation and `upgrade-cask` families).
- **The `clan-update-ask` extension is a follow-up change** (D13).

## Risks / Trade-offs

- [Risk] An agent on a host not yet activated runs an old name → Mitigation: the twelve transitional aliases; the close-out removes them only after the deploy record shows every host activated.
- [Risk] Renovate runs `just bun-repin-playwright` against a main that renamed it, pushing an incomplete commit (`modules/nixos/renovate.nix` notes a refused command still pushes) → Mitigation: the allowlist-first order of D11; `renovate-allowed-commands` already fails on a task the allowlist does not match.
- [Risk] The logic patterns misfire on a legitimate line (a `|` inside a quoted argument) → Mitigation: the fixture with allowed forms; a misfire is fixed in the pattern, not with an exception.
- [Risk] The reference check flags prose → Mitigation: references are read only in code spans and code blocks of Markdown and outside comments elsewhere; the prefixes alone matched prose such as "just in case" in today's documentation.
- [Trade-off] About 109 names change. Accepted: references move in the same commits and the checks make a missed one fail.
- [Trade-off] Pinned recipes cannot test a change to their own package; `nix run .#<app>` does.
- [Trade-off] `just --list` shows modules, not recipes; `just --list --list-submodules` or `just <module>` shows the rest.

## Migration Plan

1. Deletion commit(s): the D5 list and their references; `just --list` and the references grep show none left.
2. Checks: `justfile-entry-points` and `justfile-references` with `testSizes` entries and the fixture; exception list = today's violators (inline scripts, long bodies and short recipes with control, most of which the split clears).
3. Split, one commit per module, with aliases and references, after a scaffold commit that enables treefmt's just formatter (D14).
4. Families of D8, in order, each removing its exception entries; Renovate's allowlist deploy to magnetite before its `renovate.json` change.
5. Close-out: transitional aliases removed after every host has activated past the split; the exception list is empty or each remaining entry is a decision recorded beside it.
Deployment: magnetite for the Renovate allowlist; every host's next activation delivers renamed skill and agent-context text. Rollback: each commit reverts alone; reverting the split restores the old names and the aliases are harmless meanwhile. The commit-by-commit order, checks, build hosts and deploys are in `plan.md`.

## Open Questions

None; D14 records how each was settled.
