<!--
Raw capture of the exploration that grounds this change: a decision log over the measured state of the justfile, written before proposal.md and design.md.
-->

# Brainstorm: the justfile as entry points over checked packages

## Background (measured 2026-11-28)

Inventory: `logs/justfile-inventory-20261128-161612.md`, from `just --dump --dump-format json` (just 1.59.0) over the working copy. `clan-update-ask` was rewritten during the survey from a 36-line inline script into `pkgs/by-name/clan-update-ask` and a one-line recipe running it from `origin/main`, and landed on `main` the same day (PR 4565): the prototype of the shape this change proposes, whose lessons are developed in design D12.

- 182 recipes in one 2,144-line `justfile`, 19 `[group]`s plus 4 ungrouped recipes (2 private).
- 36 recipes are shebang scripts, 842 body lines between them. No shellcheck reads them (`modules/formatting.nix` enables only nixfmt; prek runs treefmt and gitleaks), they declare no commands, and no test runs them. 16 more recipes have more than 3 body lines without a shebang (`nixos-bootstrap` has 35).
- 40 short recipes still contain shell control (`cd … && …`, `$(…)`, `||`) or a `{{ if … }}` conditional; most of them are `cd packages/docs && bun run …`, which `[working-directory]` replaces.
- Commands the inline scripts run that the default dev shell lacks: `jq` (8 recipes; the shell has `jaq`), `gh`, `kubectl`, `bw`, `cachix`, `curl`, `act`, `gitleaks`, `nix-eval-jobs` (host-provided), `launchctl`, `home-manager`, `darwin-rebuild`, `nixos-rebuild`.
- Agent use over 60 days (session archive, 875 calls): `comment-gate` 142, `lint` 122, `obs-sql` 72, `activate` 61, `obs-promql` 58, `check-ifd` 49, `drv-diff` 48, `agents-relock` 27, `agents-skills-index` 25, `agents-context` 24, `update-package` 23. Personal shell use (atuin, 60 days) is small: `activate` 4, `upgrade-cask` 3.
- 69 recipes have no live reference (docs, skills, agent context, CI, Nix code, specs, active changes); 61 of them also had no use in 60 days.
- Broken recipes: the `ci-*` family defaults to `ci.yaml`, renamed `cd.yaml` on 2026-04-16 when CI moved to nixbot; the `ratchet-*` family points at `.github/workflows/flake.yaml`, which does not exist; `seed-dotenv` copies `.template.env`, removed 2025-10-26; `debug-build`/`debug-list` treat the flake-parts `debug` output as a package set; `test-integration` builds two checks that do not exist; `get-kubeconfig` reads a `KUBECONFIG` key `secrets/shared.yaml` does not hold.
- Retired feature: cachix (`test-cachix`, `cache-darwin-system`, `export`; `ghsecrets` and `check-secrets` still read its token, which only `containers.yaml` consumes). No recipe mentions cognee or beads. The k3d and nixidy recipes are live: `test-cluster.yaml` runs `just k3d-integration-ci`, and the `.#k3d-full` and `.#k3d-integration-ci` apps call `just` recipes themselves.
- Duplicates: `clan-show`/`clan-metadata` of `flake-info`, `test` of `check`, `new-secret` of `edit-secret` (identical bodies), the `home-manager-*`, `darwin-*` and `nixos-*` build/switch recipes of the `.#darwin`, `.#os`, `.#home` apps and of `build`; `build-all` hard-codes 4 of the 10 hosts.
- Hand-maintained reference page: `packages/docs/src/content/docs/reference/justfile-recipes.md` lists recipes by group with counts that already disagree with the justfile.
- Inverse dependencies: `modules/apps/cluster/k3d-full.sh` and `k3d-integration-ci.sh` call `just` recipes; `.github/renovate.json` runs `just bun-repin-playwright` as a post-upgrade task on magnetite, where `modules/nixos/renovate.nix` holds the allowlist.
- Living specs name recipes: `repository-shape-interface` (`check-uncached-machine`, `just composition`), `secret-custody-interface` (`just --summary` lists `update-all-keys` and `provision-bridge-key`; `just activate-darwin`), `skill-marketplace-publication-interface` (`just agents-marketplace-remote`).

## Decision chain

**Q1. What is a recipe allowed to be?**
An entry point: the name a person or agent types, its parameters, and one command. Anything that decides (a branch, a loop, a fallback, a pipeline, a captured value used later) is logic and goes to a package where shellcheck, declared dependencies and a test can reach it.
Considered: keep inline scripts but run shellcheck over them by extracting bodies from the dump. Rejected: it fixes linting only; dependencies stay undeclared, nothing can test them, and the recipe still runs against whatever is on the caller's PATH.

**Q2. How many lines?**
Three. Every current recipe that is an entry point fits in three lines once `cd … &&` becomes `[working-directory]` and `@echo` banners go. A budget of 1 would force a package for `rm -f lock` + `nix run`, which is not logic.

**Q3. What judges it?**
A pure check that reads `just --dump --dump-format json` (verified in a scratch justfile: modules appear under `.modules.<name>.recipes`, a `[script]` recipe dumps `shebang: true` with a `script` attribute, `settings.working_directory` is per module). Nothing else reads the justfile, so nothing else can establish the property. Exceptions go in a list whose entries must still violate and pin their body, so the list shrinks as migrations land and an excepted recipe cannot grow unnoticed.

**Q4. Where does logic go?**
`pkgs/by-name/<name>/` as `writeShellApplication` (shellcheck at build, `runtimeInputs` declare every command) or `writers.writePython3Bin` where the logic parses JSON, does version arithmetic or exceeds a page; a check under `modules/checks/` where behaviour can go wrong. Precedent: `pkgs/by-name/comment-gate` and `pkgs/by-name/vanixiets-publish` (Python with tests).

**Q5. Which revision runs?**
The `publish` and `rebuild-join` recipes run `git+file://$PWD?rev=$(git rev-parse origin/main)#<app>`, so a dirty join cannot change the tool that publishes it. Same reasoning for anything that acts outside the working tree (a forge, a remote host, a secret, the shared jj state) or judges the change under review (`comment-gate`). Recipes whose subject is the working copy's own outputs (build, evaluate, diff, check, activate this host) run `.#<app>`, because they must see the working copy.

**Q6. One file or modules?**
Modules, after project-oak/oak (`2f98570d`): a root `justfile` of entry points and a module table, topic modules under `justfiles/` loaded with `mod`, a shared `import`. just 1.59.0 has everything needed: `mod` stable since 1.31.0, `set working-directory` 1.33.0, `[group]` on modules 1.33.0, `[doc]` on modules 1.32.0, `[default]` 1.43.0, aliases to module recipes 1.40.0 and listed since 1.56.0, `--dump` with `module_path` 1.50.0. Variables do not cross modules (1.56.0 stopped resolving submodule variables to the parent's), so `nix_cmd` and `nix_stock` move to one imported file. Modules also cut the conflict surface: today every recipe edit touches one 2,181-line file in a shared working copy.

**Q7. Aliases for renamed recipes?**
Few. A rename updates every live reference in the same commit. Aliases only where a reference is delivered later than the merge: skills and agent context reach a host at activation, so an agent on a host not yet activated reads the old name. Those aliases are removed once every host has activated.

**Q8. `import? "justfile.local"`?**
No. The working copy is shared by concurrent agents; a local file there changes every agent's command surface, and a recipe name it duplicates fails every `just` call (duplicates are an error without `allow-duplicate-recipes`). The check reads the tracked tree only, so local and CI would disagree. Personal recipes belong in `just --global-justfile` (`$XDG_CONFIG_HOME/just/justfile`, since 1.18.0), outside the repository.

**Q9. Order?**
Delete dead recipes, then land the check with today's violators as its exceptions, then split into modules (mechanical: no body changes, every rename and reference in one commit per module), then migrate the inline scripts family by family. Splitting before migrating means each family's migration edits one small module file and never renames again; the check landing before the split means the split itself is judged.

## Trade-offs

- `just` stays as the entry layer: tab completion, `--list`, discoverable names, parameters with defaults. Dropping it for `nix run .#…` everywhere was weighed and rejected for the families people and agents type daily; it is a fair choice for families with no use (containers).
- Namespacing renames about 125 recipes (those left after deletion, outside the root); references in docs, skills, agent context, CI, renovate, Nix apps and three living specs move with them.
- The check judges form, not intent: three plain lines can still be wrong. Review and the package's own check judge behaviour.
