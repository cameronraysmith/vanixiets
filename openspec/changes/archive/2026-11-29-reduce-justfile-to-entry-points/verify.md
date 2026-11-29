# Verification Report

**Change**: `reduce-justfile-to-entry-points` (CAM-148)
**Verified at**: `2026-11-29 00:33` (EST), against main at `40a7ae07f`
**Verifier**: agent `JustfileBuild1`, with the runs logged under `logs/justfile-verify-20261128-234558/` (gitignored; one file per task, commands and outputs, scanned for GitHub tokens before they were kept)

The change landed as its plan (PR 4567) and 33 planned commits across PRs 4570, 4584, 4586, 4587, 4588 and 4590–4594, with the `clan-update-ask` prototype before them in PR 4565.

---

## 1. Structural Validation (`openspec validate --all --json`)

- [ ] All items report `"valid": true`

**Result**:

```text
97 items: 95 passed, 2 failed (changes 40, 38 passed; specs 57, 57 passed)
reduce-justfile-to-entry-points: valid, 0 issues
repository-shape: valid, 0 issues
repository-shape-interface: valid, 0 issues
```

The two failures belong to other changes and predate this one:

| Item | Type | Issues |
|---|---|---|
| `stand-up-gitea-mq-on-magnetite` | change | warning: ADDED "The four landing settings are evaluated values guarded by an assertion" is over 500 characters |
| `stand-up-nixbot-on-magnetite` | change | warning: ADDED "A9 — A forge application's installation selection bounds what a build service can see, and its delivery secret authenticates what it is told" is over 500 characters |

---

## 2. Task Completion (`tasks.md`)

- [x] All `- [ ]` have been changed to `- [x]`

Every task is ticked with its evidence (PR number and log path). Seven verify steps were met by an equivalent rather than the literal step; each tick says so:

| Task | Literal step | What was run instead |
|---|---|---|
| 4.1 | `check-fast` and `check-ifd` print the same result lines before and after | the commands the old recipes and the new package run, recorded by argv stubs for `nix`, `nix-fast-build`, `ssh` and the evaluators: identical in all four cases (`4.1-check-recipes-commands.log`). The evaluation itself is the same program either way, so its output was not compared |
| 4.5 | the stub check fails on a mutant | the check's build log is silent for a caught mutant and fails the build naming any it misses; its output path exists, so every negative control was caught (`4.5-vanixiets-secrets-check.log`) |
| 4.6 | the dry path selects `.#darwin` | the program's `--dry` still updates Homebrew and builds the system, so its script ran with a stub `nix`: `auto --dry` on stibnite calls `nix run .#darwin -- stibnite . --dry` (`4.6-vanixiets-activate.log`) |
| 4.8 | `just comment-gate @-` | the same change named by commit (`40a7ae07f`), because `@-` in the working copy is the development join's merge |
| 4.9 | SVGs byte-identical to the committed ones | no SVG is committed (`packages/docs/public/diagrams/*.svg` is gitignored); the new package's five SVGs equal the old recipe's over the same files (`4.9-docs-diagrams.log`) |
| 7.2 | a fresh agent session | a fresh login shell from the repository root with no dev shell; `env -i` had to keep `USER` and `LOGNAME` for the per-user profile that holds `just` (`7.2-context-names.log`) |
| 4.2 | the same violations before and after | both versions stop with the same error, on a regex hold for `pfassina/lazyvim-nix` that is in main's `.github/renovate.json`, before reporting any range (`4.2-bun-check-holds.log`) |

**Incomplete tasks**: none.

---

## 3. Delta Spec Sync State

| Capability | Sync status | Notes |
|---|---|---|
| `repository-shape` | pending sync | MODIFIED `One placement rule per kind of addition`: adds the kind "a command" and the scenario `Two contributors add a command` |
| `repository-shape-interface` | pending sync | 13 ADDED requirements. Before the sync, `No package calls just` is restated as `No package runs a recipe`, naming the one exception the check keeps, `pkgs/by-name/justfile-reference`, which reads the justfile with `just --dump` and runs no recipe (design: the reference check paragraph and D10), with a scenario for a stale entry |

---

## 4. Design / Specs Coherence Spot Check

| Sampled item | design description | specs correspondence | Gap |
|---|---|---|---|
| D1 entry-point rule | a recipe is at most 3 lines, one command each, no shell control, `{{ if }}` or unpinned command substitution | `Recipe bodies are entry points`; `The entry-point check proves its judge` | none |
| D4 exception list | entries pin a body hash and fail when stale | `The entry-point exception list only shrinks by itself` | none; six entries remain, each with a dated reason (PR 4593) |
| D3 revision rule | recipes that act beyond the working tree run main's tool | `Recipes that act beyond the working tree run main's tool` | none |
| D6 module layout | eleven modules with `set working-directory := '..'` | `The justfile is a root of entry points and namespaced modules`; `The justfile layout is checked` | none |
| D7 reference check | recipes named in live text exist; packages never run `just` | `Every named recipe exists`; `Reference allowances cover examples only`; `No package runs a recipe` | the check excepts `justfile-reference` (PR 4587, commit 18); the requirement is restated before the sync |
| D10 recipe reference | generated from `just --dump` and checked by `justfile-reference-fresh` | no requirement | the generated page and its freshness check are not stated in a spec (warning) |
| D12/D13 clan-update-ask | prototype rules and a follow-up change | `Packages that drive clan act on a throwaway clone`; `Commands run on another host declare a fallback`; follow-up `show-deploy-effects-before-activation` (PR 4588) | none |

**Drift warnings** (non-blocking):

- `No package calls just` named no exception while the check kept one; restated as `No package runs a recipe` before the sync.
- The generated recipe reference (D10) and `justfile-reference-fresh` carry no requirement of their own.

---

## 5. Implementation Signal

- [x] No unstaged files in the worktree that belong to this change (the shared working copy holds other changes' files)
- [x] All related commits have been pushed: every planned commit is on main

**Commit range**: `f34c045d2` (the plan, PR 4567) .. `40a7ae07f` (the aliases removed, PR 4594); the prototype `1f8245515` (PR 4565) precedes it.

---

## 6. Front-Door Routing Leak Detector (warning, non-blocking)

```bash
ls docs/superpowers/specs/*.md 2>/dev/null
```

- [x] No files

---

## 7. Deferred Manual Dogfood vs Automated Test Equivalence

plan.md has no `[~]` rows; not applicable.

---

## 8. Designation Lint and Discharge Coherence

These are agent-executed checks; `openspec validate` does not check vocabulary or entailment.

### 8a. Designation lint

`repository-shape` is the one behavioral capability. Its modified requirement's content nouns, against `openspec/specs/world-assumptions/spec.md`:

| Noun | Resolves to | Finding |
|---|---|---|
| entry-point document, placement rule, host, fleet-wide setting, Mac application, hand-entered secret | `Designations for the shape of the fleet description` and earlier tables | resolved |
| command | the `command` row: "an instruction a person or a maintenance tool runs, named in the documentation or the repository, to act on a host, a secret file or the key store" | partly: this requirement's commands also build, check and query, beyond acting on a host, a secret file or the key store; the row needs a sense for commands the documentation names in general, or a second row (follow-up below) |
| step, decision between steps, name, arguments | none | unresolved; they name parts of a command (its logic and its interface) and belong in the designation table beside `command` (follow-up below) |
| contributor, addition, kind | earlier repository-shape rows and the reader-measure rows | resolved |

### 8b. Discharge coherence

| Requirement | Discharged by (S) | Under (W) | Status |
|---|---|---|---|
| One placement rule per kind of addition (MODIFIED: command) | `modules/README.md` placement table, row "Command people or agents run" | — | partly discharged: the rule is stated once, in the entry-point document; the scenario `Two contributors add a command` was not measured with contributors (follow-up below) |
| Recipe bodies are entry points | `justfile-entry-points`: built on magnetite at main (`magnetite-builds.log`); the judge without exceptions rejects only the six dated exceptions, and no recipe has a shebang or over 3 lines (`7.1-justfile-whole.log`) | — | discharged |
| The entry-point exception list only shrinks by itself | the judge's stale and drifted entry failures; red, green and mutant runs (`logs/justfile-entry-points-{red,green,mutant}-20261128-*.log`) | — | discharged |
| The entry-point check proves its judge | the fixture with one recipe per violation kind and allowed form; the mutant run (`logs/justfile-entry-points-mutant-20261128-170206.log`) | — | discharged |
| Recipe logic is a package that declares its commands | the family packages built on magnetite with shellcheck or flake8 (`families-packages-and-checks.log`); each starts outside the dev shell (`7.3-packages-outside-devshell.log`) | — | discharged |
| Recipes that act beyond the working tree run main's tool | the recipes `publish`, `rebuild-join`, `comment-gate`, `host update-ask`, `ci renovate`, the `secrets` recipes and `docs reference` name `git+file://$PWD?rev=$(git rev-parse origin/main)#<app>` (`just --show`); the first class is judged in review | — | discharged by inspection |
| Packages that drive clan act on a throwaway clone | `clan-update-ask.sh` lines 9 and 11 (task 4.0) | — | discharged by inspection; no update with a vars generator was observed in this verification |
| Commands run on another host declare a fallback | `clan-update-ask.sh` line 38 (`command -v dix`, else `nix store diff-closures`) | — | discharged by inspection |
| Error-prone recipe packages have a check | the checks `vanixiets-check`, `bun-deps`, `renovate-preview-summary`, `vanixiets-secrets`, `vanixiets-activate`, `update-package`, `home-package-names`, `apm-skills-index`, `docs-diagrams`, each with negative controls, built on magnetite | — | discharged |
| The justfile is a root of entry points and namespaced modules | 11 root recipes and 11 modules at main (`7.1-justfile-whole.log` dump) | — | discharged |
| The justfile layout is checked | `justfile-entry-points` module and optional-statement rules, in its fixture | — | discharged |
| Every named recipe exists | `justfile-references` built on magnetite at main; its fixture and mutant runs (`logs/justfile-references-{green,mutant}-20261128-*.log`) | — | discharged |
| Reference allowances cover examples only | the allowance list, each entry with a dated reason (PR 4593), and the stale-entry failure in the fixture | — | discharged |
| No package runs a recipe | `justfile-references` runtime-input rule with its one entry, and the stale-entry failure (`exception <file>: no longer lists just`); app closures without `just` (`4.10-closures.log`) | — | discharged |

### 8c. Alphabet check

- The modified behavioral requirement names no interface phenomenon: it speaks of a command's steps, name and arguments, not of recipes, packages or flake apps.
- The interface requirements name only what the checks read: tracked justfile text, dumped recipe bodies, declared runtime inputs and package sources. None refers to world state the machine cannot observe.

---

## Overall Decision

- [ ] (pass) PASS — may proceed to finishing-a-development-branch and archive
- [x] (warn) PASS WITH WARNINGS — may proceed to subsequent steps but note: two other changes fail `validate --all` on long requirement text; seven verify steps were met by recorded equivalents (§2); `No package calls just` is restated as `No package runs a recipe` before the sync; the recipe reference has no requirement; the `command` designation is narrower than this change's use, and the step, name and arguments of a command have no designation; the command scenario of the placement rule was not measured with contributors
- [ ] (fail) FAIL — return to the failed artifact, correct it, then re-run verify

**Next step**:

Write the retrospective, recording the warnings above as follow-ups, then sync both delta specs (with the restated requirement), project them into `satisfaction.md`, archive the change and move CAM-148 to Done.
