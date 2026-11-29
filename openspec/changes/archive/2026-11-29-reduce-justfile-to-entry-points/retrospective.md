# Retrospective: reduce-justfile-to-entry-points

> Written: 2026-11-29 (after verify passed with warnings)
> Commit range: `f34c045d2^..40a7ae07f` (the change's commits among others on main)
> Worktree: merged to main; built in the shared jj working copy as chains of the development join

---

## 0. Evidence

- **Commit range**: `f34c045d2^..40a7ae07f`; 35 of its commits are this change's: the plan, 33 planned commits, and the follow-up change's proposal (plan commit 33); the PRs are 4567, 4570, 4584, 4586, 4587, 4588 and 4590–4594, with the `clan-update-ask` prototype before them (PR 4565)
- **Diff size**: +8,211 / −4,785 lines over 366 file changes summed per commit; net over the range, restricted to `justfile`, `justfiles/`, `pkgs/by-name/`, `modules/checks/` and `modules/apps/`: 126 files, +5,302 / −2,246
- **Justfile size**: 2,144 lines in one file before (`2eea45680^`), 263 lines of root `justfile` just before the families moved (`21abf128f`), 812 lines across the root and eleven modules at the end (`40a7ae07f`); 130 recipes, none with a shebang or more than three body lines, six excepted with dated reasons (`logs/justfile-verify-20261128-234558/7.1-justfile-whole.log`)
- **Tasks done**: 30/30 in `tasks.md`, seven of them by a recorded equivalent of the literal verify step (verify.md §2)
- **Active hours**: about 6 for the commits (plan at 16:12, aliases removed at 22:08 on 2026-11-28, commit times), then about 2 for the archive-time verification (23:45 to 01:45 on 2026-11-29)
- **Subagent dispatches**: n/a for this record; the change was orchestrated by the session's main agent across several task agents (this one built plan commits 1 to 18, 31 and 32, and the archive); the family commits (19–30), the Renovate commits (21–23) and the deploys were other agents'
- **New external dependencies**: none (every package uses nixpkgs or existing flake inputs)
- **Bugs encountered post-merge**: none found; two findings at archive time were not regressions: `bun check-holds` fails before and after on a regex hold, and SVGs are not committed (§5)
- **OpenSpec validate state at archive**: `openspec validate --all` 95 of 97 pass, the two failures being other changes' long-requirement warnings; this change and both touched capabilities are valid (verify.md §1)
- **Test coverage signal**: 13 checks built at main on magnetite: `justfile-entry-points`, `justfile-references`, `justfile-reference-fresh` and one per migrated family (`vanixiets-check`, `bun-deps`, `renovate-preview-summary`, `vanixiets-secrets`, `vanixiets-activate`, `update-package`, `home-package-names`, `apm-skills-index`, `docs-diagrams`), plus `comment-gate`'s self-test

Commit chain (chronological):

```
f34c045d2 docs(openspec): plan the justfile as entry points over packages and modules
2eea45680 refactor(just): delete recipes for workflows, files and caches that are gone
056ca92c8 refactor(just): delete duplicate, stale and unused recipes
c706960ee refactor(just): remove the container recipes
1ad699fb9 feat(checks): judge justfile recipes as entry points
f25498d51 feat(checks): judge that named recipes exist
ab20b66a5 refactor(just): share variables and format the justfile
d11fd12b0 .. 778d77c84  eleven module commits (obs, terraform, nixidy, k3d, ci, secrets, bun, docs, agents, host, nix)
c2b64a9f6 docs: generate the justfile recipe reference
603fa18b9 docs(openspec): propose showing deploy effects before activation
28ae785de .. 04ad7391d  nine family commits (renovate-preview, vanixiets-check, update-package, docs-diagrams, skills index and comment-gate, k3d-full, vanixiets-secrets, bun-deps, vanixiets-activate)
34c358d31 refactor(just): land the migrated families' shared check entries and recipes
4639b4b8c feat(renovate): allow the bun-deps repin as a post-upgrade task
87c82a3dc refactor(renovate): repin playwright through bun-deps
2d4fd0f60 refactor(renovate): stop running just in post-upgrade tasks
32177a08a chore(checks): settle the justfile exception lists
40a7ae07f refactor(just): remove the transitional aliases
<archive> docs(openspec): archive reduce-justfile-to-entry-points
```

---

## 1. Wins

- The two checks landed before the split (`1ad699fb9`, `f25498d51`) with every violator excepted by body hash, so each later commit had to remove the exceptions it cleared and update every reference to the names it moved: a stale exception or a dangling `just <name>` failed the build. The split's references were found by the check, not by memory. Examples: the satisfaction evidence rows and the generated topology headers.
- Each module commit carried its own renames, references and transitional aliases (`e6cf986f6` … `778d77c84`), so six of them published as one PR (4586) without a broken intermediate state.
- Generating the recipe reference and checking it for freshness (`c2b64a9f6`, `justfile-reference-fresh`) instead of building it at docs build followed the repository's existing pattern. It kept the page for local `astro dev` and the linkcheck. Folding the old page's notes into recipe docs also fixed about 45 recipes whose `just --list` line had been a fragment of a wrapped comment.
- The old-against-new comparisons that were finally run all agreed byte for byte: the renovate tables (121 dependencies, 25 updates), `home-package-names`, the diagram SVGs, the `comment-gate` verdict and the check recipes' commands (`logs/justfile-verify-20261128-234558/`).
- The k3d apps lost `just` from their closures, verified by counting (`4.10-closures.log`), and `test-cluster.yaml` dispatched on main passed (run 46226459759).

## 2. Misses

- [med] [painful | evidence: tasks.md §4 before 2026-11-29] The section 4 verify step ("one run of old and new recipe on the same tree ... logged under `logs/`") was not run when the families landed in PR 4590. The family PR body describes each package and its check but records no comparison. The gap surfaced only when the archive could not tick ten tasks honestly, and it cost an extra verification round at archive time.
- [med] [painful | evidence: the commit 16 squash] Squashing a module commit's edits from the shared working copy conflicted with another chain's adjacent lines in agent-context fragment 16. The fragment was restored to trunk in commit 16 and its rename moved to commit 17. The same adjacency later made task 5.1's tick conflict with commit 32's ticks, because both commits branched from `trunk()`.
- [low] [nit | evidence: PR 4586 checks] `just --fmt` orders attributes, which the hand-written `[doc]` attributes in commit 18 did not follow (`ci.just` `release-package`). treefmt caught it on magnetite after the commit was built.
- [low] [nit | evidence: commit 18] The plan's literal "generated at docs build" for the recipe reference was the wrong mechanism for this repository. It was replaced by the generate-and-check pattern after a question to the orchestrator.

## 3. Plan deviations

| Plan task | What changed | Why |
|-----------|--------------|-----|
| 3.6 / commit 18 | The page is generated by `pkgs/by-name/justfile-reference`, committed, and checked by `justfile-reference-fresh`, not generated at docs build | the repository's convention for generated files; local builds keep the page; a justfile edit rebuilds only the check (design D10) |
| 3.2 / commit 17 | `check-integration` lost its exception | after its echo banners were dropped it was two builds and no longer violated |
| 3.4 | strict spec validation compared per spec against trunk | `openspec validate --specs --strict` fails repo-wide on pre-existing warnings |
| 4.0–4.10 | verify steps run at archive time; seven met by recorded equivalents (verify.md §2) | not run when the families landed; some literal steps were impossible (no committed SVGs) or unsafe (`--dry` activation updates Homebrew) |
| 5.2 / commit 32 | six exceptions kept with dated reasons rather than emptied | each needs a change to an app (`deploy-docs`, `drv-diff`) or a package no family built (`install`, `test-package`) |
| D7 reference check | `pkgs/by-name/justfile-reference` excepted from the runtime-input rule, and `No package calls just` restated as `No package runs a recipe` to name it | the generator reads the justfile with `just --dump` and runs no recipe |

## 4. Skill / workflow compliance

| Skill                                            | Used |
|--------------------------------------------------|------|
| superpowers:brainstorming                        | yes (`brainstorm.md`) |
| superpowers:writing-plans                        | yes (`plan.md`, 33 rows) |
| superpowers:using-git-worktrees                  | no |
| superpowers:subagent-driven-development          | yes (task agents per commit batch, gated by the orchestrator) |
| (transitive) superpowers:test-driven-development | yes for the checks (red, green and mutant runs before `1ad699fb9` and `f25498d51`), no for the families' old-against-new comparisons until archive |
| (transitive) superpowers:requesting-code-review  | yes, as the orchestrator's review of each batch before publishing |
| superpowers:finishing-a-development-branch       | yes, through `just publish` and the gitea-mq queue |

### Deliberately Skipped Skills

- **`superpowers:using-git-worktrees`**
  - **What was skipped**: the whole skill. Every commit was built as a jj change in the shared development join (`xsywxmsu`), with path-scoped squashes from the shared working copy.
  - **Why this cycle**: the repository's concurrent-session rule keeps one jj working copy and one development join, which other agents' chains share (`ssntxpxu`, `xpqxpumx`, `woyovzym`, `myxosxqx` during commits 12 to 18). A git worktree would sit outside that join.
  - **How to prevent recurrence**: one-off, a schema boundary case. The jj join convention replaces worktrees in this repository. The adjacency conflicts in §2 are its cost; check `jj resolve --list` after every squash, as done from commit 16 on.

## 5. Surprises

- The aliases could not be removed with the module split. Agent context and skills reach each host only at its next activation, so the twelve transitional aliases had to stay until all six hosts activated a configuration from after commit 17: magnetite 304, pyrite 135, cinnabar 345, argentum 42, rosegold 30 and stibnite. Commit 31 (PR 4594) waited on those activations, after commit 32 had landed.
- The missing old-against-new evidence went unnoticed until archive. Nothing between PR 4590 and the archive asked for the logs that section 4 promised. The tasks stayed unticked rather than wrongly ticked, which is what exposed the gap.
- The diagram task's "committed SVGs" do not exist: `packages/docs/public/diagrams/*.svg` is gitignored, so task 4.9's literal verify step could not be run. The comparison was made against the old recipe's output over the same files.
- `bun check-holds` fails on main before and after the migration. `.github/renovate.json` carries a regex `allowedVersions` for `pfassina/lazyvim-nix`, which the hold scan refuses to read in both versions. So the "same violations" comparison compares an error, not a list.
- `env -i` for a "fresh login shell" also cleared `USER`. The nix-darwin login profile then put `/etc/profiles/per-user//bin` on PATH, and `just` was not found until `USER` and `LOGNAME` were passed.

## 6. Promote candidates → long-term learning

- [ ] [med] A verify step that compares old and new behaviour must be run and logged in the commit that removes the old behaviour, because nothing later recreates the old tree conveniently.
  → **Promote to** schema (superpowers-bridge-wrspm tasks instruction)
  > **Why**: section 4's comparisons were deferred past PR 4590 and had to be rebuilt from `git archive` copies at archive time.
  > **How to apply**: when a task's verify names "before and after" or "old and new", the commit's PR description cites the log path, or the task stays unticked.
- [ ] [med] Sibling jj changes from `trunk()` that tick adjacent lines of one `tasks.md` conflict; tick in the later-landing commit or keep one blank line between task groups.
  → **Promote to** memory
  > **Why**: task 5.1's tick in commit 31 conflicted with commit 32's ticks on lines 41–42, both branched from `trunk()`.
  > **How to apply**: before ticking a task in a change that is a sibling of another open change, check whether the other edits the neighbouring lines.
- [ ] [low] The `command` designation covers commands that act on a host, a secret file or the key store, narrower than the commands the documentation names; the step, name and arguments of a command have no designation (verify.md §8a).
  → **Promote to** world-assumption
  > **Why**: the modified placement-rule requirement uses these nouns without rows.
  > **How to apply**: the next change that touches `repository-shape` or the command designations adds the rows.
- [ ] [low] The placement rule's command scenario (two contributors add a command) has not been measured with contributors (verify.md §8b).
  → **Promote to** one-off
  > **Why**: the reader measure was not rerun for the command kind.
  > **How to apply**: include a command placement task in the next reader-measure run.
- [ ] [low] The generated recipe reference and its freshness check have no requirement (verify.md §4).
  → **Promote to** one-off
  > **Why**: design D10 decides it, but no spec states it, so its loss would not be judged against a requirement.
  > **How to apply**: add an interface requirement the next time `repository-shape-interface` changes.
