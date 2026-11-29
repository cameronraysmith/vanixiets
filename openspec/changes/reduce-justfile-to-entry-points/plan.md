# Justfile entry points: build plan

> **For agentic workers:** Use superpowers:subagent-driven-development
> to implement this plan task-by-task.

**Goal:** Reduce the justfile to entry points over checked packages, in eleven namespaced modules, with two checks holding the rule.

**Architecture:** Delete dead recipes, land `justfile-entry-points` and `justfile-references` with today's violators as hash-pinned exceptions, split the justfile into `justfiles/<module>.just` one module per commit, then move each family's logic into a `pkgs/by-name` package, each commit shrinking the exception lists (design D11).

**Tech Stack:** just 1.59.0, `writeShellApplication`, `writers.writePython3Bin`, flake-parts checks with `testSizes`, treefmt-nix `programs.just`, jj with the shared join, `just publish`.

---

## Rules for every commit

- One commit per row of the table below, built with `flock /tmp/vanixiets-jj.lock jj new --no-edit -d 'trunk()'`, added to the join, squashed path-scoped with `--keep-emptied`, published with `just publish` (one pull request per commit, queued in order where the table says it depends on the previous one).
- **Atomic with its references.** A commit that removes or renames a recipe edits, in the same commit, every live reference design D7 lists, found with the inventory's pattern: `rg -n --hidden "(\`|^\s*|\$\s*|-c\s+|run:\s*|&&\s*|;\s*|\(|[\"'])just\s+<name>\b" packages README.md docs modules pkgs .github openspec/specs openspec/changes -g '!openspec/changes/archive/**' -g '!docs/notes/**' -g '!.github/deprecated/**'`. Living specs are edited with their row in `development/traceability/satisfaction.md`. Committed outputs generated from edited skills or agent context are regenerated in the same commit.
- **Gates for every commit:** `prek run --files <changed files>` (treefmt, gitleaks, comment-gate) and `just comment-gate <change>`; from commit 4 on, `nix build .#checks.x86_64-linux.justfile-entry-points`; from commit 5 on, `.#checks.x86_64-linux.justfile-references`; for a commit touching `openspec/specs`, `openspec validate --specs --strict`; for a commit touching `packages/docs`, `.#checks.x86_64-linux.package-vanixiets-docs-test-linkcheck`; for a commit touching skills or agent context, `.#checks.x86_64-linux.skills-marketplace-drift` and `.#checks.x86_64-linux.agent-skills-index`.
- **Where to build:** every check named here is x86_64-linux only and builds on magnetite: nixbot builds it on the pull request, and before publishing it can be built there with `ssh magnetite.zt nix build --builders '' '<source>#checks.x86_64-linux.<name>'` against a source copied with `nix flake archive --to ssh-ng://magnetite.zt`. Darwin package builds and `just --list` runs happen on stibnite.
- **Size classes:** each new check is declared `class = "medium"; measured = false;` in `testSizes.checks` beside its definition (expected small: one `just --dump` or a package run over fixtures), and each new package's `package-<name>` entry in `modules/checks/packages.nix` is `class = "small"; measured = false;`, as `clan-update-ask`'s is; three nixbot runs then set the measured class. None is expected to approach 5 minutes, so no run needs notice.
- **Deploys:** commits marked *activation* change skill or agent-context text that each host receives at its next activation; the transitional aliases keep the old names working until then, so no activation is forced. Commits marked *magnetite* need magnetite deployed with `just host update-ask magnetite` before the next dependent commit merges, and every alert or notice posted since that deploy started is read and its cause recorded.

## Commits

| # | Commit | Content | Extra gates | Depends on | Deploy |
|---:|---|---|---|---|---|
| 1 | `refactor(just): delete recipes for workflows, files and caches that are gone` | 19 recipes: `ci-run-watch`, `ci-status`, `ci-logs`, `ci-logs-failed`, `ci-validate`, `ci-debug-job`, `test-flake-workflow`, `list-workflows`, `ratchet-pin`, `ratchet-unpin`, `ratchet-update`, `ratchet-upgrade`, `seed-dotenv`, `debug-build`, `debug-list`, `get-kubeconfig`, `test-cachix`, `cache-darwin-system`, `export`; `ratchet_base`, `gha_workflows`; `check-secrets` stops naming cachix. References: `development/traceability/test-harness.md`, `reference/ci-jobs.md`, `reference/justfile-recipes.md` | docs linkcheck | — | none |
| 2 | `refactor(just): delete duplicate, stale and unused recipes` | 30 recipes: `clan-show`, `clan-metadata`, `test`, `new-secret`, `home-manager-build`, `home-manager-switch`, `home-manager-bootstrap-build`, `home-manager-bootstrap-switch`, `darwin-bootstrap`, `darwin-build`, `nixos-build`, `build-machine`, `build-all`, `k3d-deploy-foundation`, `k3d-deploy-infrastructure`, `nixos-bootstrap`, `nixos-vm-sync`, `bootstrap-shell`, `nix-flake-io`, `sops-load-agent`, `list-packages`, `validate-package`, `check-cached`, `darwin-test`, `nixos-test`, `nixidy-full`, `openwiki-refresh`, `scan-secrets`, `scan-staged`, `gc-dry` (`gc` passes `--dry` through to `nh clean all`). References: `development/context/constraints-and-rules.md` (`just test` → `just check-fast`), `reference/justfile-recipes.md` | docs linkcheck | 1 | none |
| 3 | `refactor(just): remove the container recipes` | 13 `container-*` recipes and `_containers`; `about/contributing/multi-arch-containers.md` names the `nix build`/`nix run .#<name>Container-<target>` and `.copyToDockerDaemon` commands instead | docs linkcheck | 2 | none |
| 4 | `feat(checks): judge justfile recipes as entry points` | `modules/checks/justfile-entry-points.nix` (dump walk, D1 patterns, module and `import?`/`mod?` rules, hash-pinned exceptions for today's violators, fixture with each violation and each allowed form), `testSizes`; the placement rule for a command in the entry-point document and `modules/checks/README.md` | the check itself; a scratch mutant of one pattern fails it | 3 | none |
| 5 | `feat(checks): judge that named recipes exist` | `modules/checks/justfile-references.nix` (extraction, aliases checked from `just --dump`, `pkgs.just` runtime-input rule, generic-example list, exceptions for the `k3d-full` and `k3d-integration-ci` apps, fixture), `testSizes` | the check; a scratch dangling reference fails it | 4 | none |
| 6 | `refactor(just): share variables and format the justfile` | `justfiles/common.just` with `nix_cmd`, `nix_stock`, imported by the root; treefmt `programs.just.enable` in `modules/formatting.nix`; the justfile reformatted (bodies to 4 spaces; dumped bodies, so exception hashes, unchanged) | `.#checks.x86_64-linux.treefmt`; `just --fmt --check` | 5 | none |
| 7 | `refactor(just): move the observability recipes into an obs module` | `obs promql`, `obs sql`, `obs langfuse`; docs reference | docs linkcheck | 6 | none |
| 8 | `refactor(just): move the terraform recipes into a terraform module` | 5 recipes; docs, active changes' open tasks | docs linkcheck | 7 | none |
| 9 | `refactor(just): move the nixidy recipes into a nixidy module` | 5 recipes; `modules/apps/cluster/k3d-integration-ci.sh`, `nixidy-push.sh`, docs | the derivation of `apps.x86_64-linux.k3d-integration-ci.program` builds (`nix build '<drv>^out'` with the drv from `builtins.getContext` of the program string; `nix build` of the program attribute itself fails on its string context) | 8 | none |
| 10 | `refactor(just): move the k3d recipes into a k3d module` | 15 recipes; `.github/workflows/test-cluster.yaml`, `modules/apps/cluster/k3d-full.sh`, `k3d-integration-ci.sh`, docs | `gh workflow run test-cluster.yaml --ref <branch> -f force_run=true` on the pull request's branch (the workflow runs only on dispatch, never on a pull request) | 9 | none |
| 11 | `refactor(just): move the CI recipes into a ci module` | `renovate`, `release`, `release-package`, `list-packages-json`; `modules/devshells/default.nix` comment, `modules/apps/cluster/list-packages-json.sh`, docs | docs linkcheck | 10 | none |
| 12 | `refactor(just): move the secrets recipes into a secrets module` | 9 recipes incl. `ghsecrets`; alias `run-with-secrets`; specs `secret-custody-interface`, `bare-metal-install-path`; skill `preferences-secrets`; docs | specs validate; skills checks | 11 | activation |
| 13 | `refactor(just): move the bun recipes into a bun module` | 11 recipes; alias `bun-repin-playwright` (Renovate's post-upgrade task); `pkgs/by-name` help text; active changes' open tasks | `.#checks.x86_64-linux.renovate-allowed-commands` | 12 | none |
| 14 | `refactor(just): move the docs and diagram recipes into a docs module` | 23 recipes incl. `test-package`; aliases `docs-lint`, `docs-check`; agent context `10-repository-overview`; `pkgs/by-name/vanixiets-docs`; docs | skills checks; docs linkcheck | 13 | activation |
| 15 | `refactor(just): move the agent recipes into an agents module` | 8 recipes; aliases `agents-install`, `agents-relock`, `agents-skills-index`, `agents-marketplace`, `agents-marketplace-remote`, `agents-context`; `modules/home/ai/plugins/README.md`, agent context 20/50/60, `modules/apps/apm-skills-install.sh`, `pkgs/by-name/apm-skills-compose`, `skills-marketplace`; specs `skill-marketplace-publication-interface`, `third-party-plugin-dependency`; regenerated marketplace and index | specs validate; skills checks | 14 | activation |
| 16 | `refactor(just): move the host recipes into a host module` | `darwin`, `os`, `home`, `upgrade-cask`, `update-ask`, `bootstrap`, `bootstrap-verify`; `modules/apps/bootstrap/home-bootstrap.sh`, `modules/darwin/homebrew.nix`; specs `secret-custody-interface`, `host-user-attachment-interface`; docs | specs validate | 15 | activation |
| 17 | `refactor(just): move the nix recipes into a nix module` | 19 recipes, `check-integration` among them, which needs no exception once its banners are dropped (two builds); aliases `check`, `eval-identity`, `test-quick`; agent context 10/15/16, skill `nix-flake-pr-cycle`; `modules/apps/{drv-diff,eval-cost,nix-classic-identity,nix-eval-jobs-identity}.nix`, `modules/lib/{composition,fleet-topology,home-package-names}.nix`; specs `repository-shape-interface`, `refactor-identity-oracle-interface`, `fleet-package-set-interface`, `host-composition-interface`; docs | specs validate; skills checks | 16 | activation |
| 18 | `docs: generate the justfile recipe reference` | `pkgs/by-name/justfile-reference` (`writeShellApplication` with `just` and `jq`) and its app write `reference/justfile-recipes.md` from `just --dump --dump-format json`; entry-point recipe `just docs reference`; the committed page; `checks.x86_64-linux.justfile-reference-fresh`; notes from the old page folded into recipe doc comments | `justfile-reference-fresh`, and failing after an unregenerated doc-comment change; `package-justfile-reference`; `justfile-entry-points`; `justfile-references`; docs linkcheck | 17 | none |
| 19 | `refactor(just): run the check recipes from vanixiets-check` | `pkgs/by-name/vanixiets-check` (`fast`, `ifd`, `uncached`, `uncached-machine`, `identity`, `flake`; `inheritPath = true` for the host's `nix-eval-jobs`), app, entry-point recipes, argument-mapping and `ifd` error-extraction check | `nix build .#vanixiets-check`; its check; same result lines as before on one revision (stibnite) | 18 | none |
| 20 | `refactor(just): run the bun recipes from bun-deps` | `pkgs/by-name/bun-deps` (Python: `holds`, `check-holds`, `repin-holds`, `repin-playwright`, `bump`, `update-latest-stable`), app, hold-scan fixture check | `nix build .#bun-deps`; its check | 18 | none |
| 21 | `feat(renovate): allow the bun-deps repin as a post-upgrade task` | `modules/nixos/renovate.nix` `allowedCommands` accepts `nix run .#bun-deps -- repin-playwright` beside the old pattern | `renovate-allowed-commands`; `nix build .#nixosConfigurations.magnetite.config.system.build.toplevel` on magnetite | 20 | magnetite |
| 22 | `refactor(renovate): repin playwright through bun-deps` | `.github/renovate.json` post-upgrade task | `renovate-allowed-commands`; magnetite's deployed unit holds the new pattern | 21 deployed | none |
| 23 | `refactor(renovate): stop running just in post-upgrade tasks` | old pattern and `pkgs.just` out of `runtimePackages`; alias `bun-repin-playwright` removed | `renovate-allowed-commands`; magnetite toplevel | 22 | magnetite |
| 24 | `refactor(just): run the renovate preview from renovate-preview` | `pkgs/by-name/renovate-preview` (Python), summary fixture check | its check; same table as before on one tree | 18 | none |
| 25 | `refactor(just): run the secrets recipes from vanixiets-secrets` | `pkgs/by-name/vanixiets-secrets` (`provision-bridge-key`, `validate`, `show`, `update-all-keys`, `ghsecrets`), pinned to `origin/main`; stub `bw`/`sops` check that the derived key never reaches argv or disk, with a mutant | its check | 18 | none |
| 26 | `refactor(just): run activation from vanixiets-activate` | `pkgs/by-name/vanixiets-activate` (dispatch to `.#darwin`/`.#os`/`.#home`, Homebrew step; `inheritPath = true` for Homebrew) | `nix build .#vanixiets-activate` on stibnite and magnetite; dry path selects `.#darwin` on stibnite | 18 | none |
| 27 | `refactor(just): run update-package from its package` | `pkgs/by-name/update-package`, `pin.json`/`nix-update` fixture check; `home-package-names`, `gc` as entry points | its check | 18 | none |
| 28 | `refactor(just): move the skills index and comment-gate revision into their packages` | write mode for the skills index; `comment-gate --rev`; `comment-gate` recipe pinned to `origin/main` | `.#comment-gate` and its fixtures; same verdict as before on one change | 18 | none |
| 29 | `refactor(just): build the docs diagrams from docs-diagrams` | `pkgs/by-name/docs-diagrams` (`build`, `topology`) | `nix build .#docs-diagrams`; generated SVGs unchanged | 18 | none |
| 30 | `refactor(just): deploy the local k3d cluster from the k3d-full app` | `k3d-deploy` logic into the `k3d-full` app; `k3d-full` and `k3d-integration-ci` stop calling `just` and drop `pkgs.just`; their `justfile-references` exceptions removed | `gh workflow run test-cluster.yaml --ref <branch> -f force_run=true` on the pull request's branch; app closures without `just` | 18 | none |
| 31 | `refactor(just): remove the transitional aliases` | the twelve aliases; generic examples left in fleet-wide skills join the check's example list | both checks | 17, every host activated at or after 17 | none |
| 32 | `chore(checks): settle the justfile exception lists` | every remaining entry removed or given a dated reason beside it | both checks | 19–31 | none |
| 33 | `docs(openspec): propose extending clan-update-ask` | follow-up change with design D13's seed requirements, own Linear story | `openspec validate --strict` | — | none |

Commits 19, 20, 24–30 are independent of each other once 18 has landed and may be built in parallel, each in its own change; 21–23 follow 20 in order, each waiting for the previous deploy.

## Task 1: Delete recipes (commits 1–3)

- [ ] **Step 1:** Re-run the inventory (dump, references, 60-day use) and confirm the 62 recipes still have no live reference beyond the ones these commits edit.
- [ ] **Step 2:** Commit 1: delete the 19 recipes and two variables, edit the three docs pages; run the gates; publish.
- [ ] **Step 3:** Commit 2: delete the 30 recipes, make `gc` pass flags through, edit the two docs pages; run the gates; publish.
- [ ] **Step 4:** Commit 3: delete the container recipes, rewrite the containers page; run the gates; publish.

## Task 2: Checks (commits 4–5)

- [ ] **Step 1:** Write the fixture justfile first and the judge until it reports exactly the fixture's violations.
- [ ] **Step 2:** Generate the exception list from the dump (module path, sha256 of the dumped body) and confirm the check passes on the tree and fails on a scratch shebang recipe.
- [ ] **Step 3:** Same for `justfile-references`: fixture, extraction, alias resolution, generic-example list, the two app exceptions.
- [ ] **Step 4:** Add the placement rule for a command to the entry-point document and the checks README; publish 4, then 5.

## Task 3: Split (commits 6–18)

- [ ] **Step 1:** Commit 6: `common.just`, treefmt `programs.just`, reformat; confirm exception hashes unchanged.
- [ ] **Step 2:** For each module in table order: create the module file, move and rename its recipes, rewrite `cd x &&`, `VAR=` and `{{ if }}` forwarding, drop `@echo` banners, add its aliases, remove the exception entries the rewrite clears, update every reference with the pattern above, edit living specs and satisfaction rows, regenerate generated outputs; run the gates; publish.
- [ ] **Step 3:** Commit 18: generated reference page.

## Task 4: Families (commits 19–30)

- [ ] **Step 1:** Per family: write its behaviour check against fixtures or stubs first and see it fail against an empty package.
- [ ] **Step 2:** Write the package (`inheritPath = false` unless the table says otherwise; stock `nix` declared where a drvPath is handed on), its app, and the entry-point recipe; remove its exception entries.
- [ ] **Step 3:** Run the old and new recipe on the same tree where the run changes no state and compare outputs (log under `logs/`).
- [ ] **Step 4:** For 21–23: publish 21, deploy magnetite, read alerts; publish 22; publish 23, deploy magnetite, read alerts.

## Task 5: Close-out (commits 31–33)

- [ ] **Step 1:** Confirm from the deploy record that every host activated at or after commit 17; publish 31.
- [ ] **Step 2:** Publish 32.
- [ ] **Step 3:** Propose the follow-up change (33).
