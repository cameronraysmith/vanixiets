# Retrospective: deliver-per-person-omnigraph-tokens

> Written: 2026-11-28 (after verify passed with warnings, and after the deploys)
> Commit range: `e80e39299..c020fcb03`, then the archive commit
> Worktree: merged to main

---

## 0. Evidence

- **Commit range**: `e80e39299..c020fcb03`, the change's 7 commits (the stack published as one pull request, the verification, then a review's follow-up published as another), then this archive.
- **Diff size**: +1054 / -153 lines over the 7 commits, 42 file changes. The generated vars are 7 of those files.
- **Tasks done**: 11/11.
- **Active hours**: about 7 h, from the proposal (14:42 local) to the deploys and the admin rotation (16:29 local) and this archive.
- **Subagent dispatches**: one builder (this change's code, text and vars, plus three in-place fixes), one verifier, deploy agents for magnetite (twice) and pyrite; argentum and rosegold were deployed with clan.
- **New external dependencies**: none (`pkgs.yq-go` from nixpkgs in the policy check).
- **Bugs encountered post-merge**: none in the delivered behaviour. The follow-up pull request failed `secrets-seam-confinement` in CI once, before merge, on a fixture path (see §2).
- **OpenSpec validate state at archive**: `openspec validate deliver-per-person-omnigraph-tokens --strict` passes; `graph-store-interface` validates strictly after the sync.
- **Test coverage signal**: the judge check `omnigraph-access-obligations` (4 accepted fixtures, 4 mutants, each shown red with the judge made to accept it); `omnigraph-cluster-actor-policy` gains 13 person cases and a group-equality mutant; the obligation in every machine check.

Commit chain (chronological):

```
8041a4d04 docs(openspec): propose a per-person omnigraph identity delivered to the person's homes
28346f887 feat(omnigraph): give cameron a per-person omnigraph actor and deliver its token to his homes
7972d92f3 chore(vars): generate crs58-omnigraph-token for its five hosts
c32b743fe docs(openspec): bind the per-person omnigraph change to its Linear story
f65dc2266 docs(openspec): verify the per-person omnigraph identity
80433c168 test(checks): judge the omnigraphAccess obligation over literal fixtures
c020fcb03 fix(omnigraph): correct the access instance's comments, host set and policy check
<archive> docs(openspec): archive deliver-per-person-omnigraph-tokens
```

---

## 1. Wins

- Admin's token was left alone. The actor joined through `extraBearerTokenFiles`, so `omnigraph-bearer-tokens` was unchanged at deploy: same `sopsFileHash` in magnetite's generation 301 (`logs/agent-reports-20261128/DeployMagnetiteCam146.md`). Admin's token was later rotated on its own (`e4646aa54`, generation 302), and that did not touch cameron's access.
- The host set is stated once. The service's client role is the only list; the obligation and the inventory assertion hold every host to it; and a verifier mutant that added `pixel7` to the role failed evaluation (verify.md).
- One file source serves every host class. The CLI on headless magnetite and the Macs, and Studio and its Claude Agent on pyrite, all read the same delivered file, with no secure-store step (`DeployPyriteCam146.md`, `logs/cam146-archive-stibnite-20261128T233646Z.log`).
- The policy grants were confirmed through the server's own decision: on `main`, `omnigraph access` returned no `schema_apply` and no `branch_delete`, without attempting a write.

## 2. Misses

- [med] [painful | evidence: verify.md W25, 446b9532 → 28346f887] The code commit edited a main-spec requirement directly while the change carried a delta for the same capability. The fix moved the edit into a MODIFIED block and restored the main spec, rewriting unpublished commits.
- [med] [painful | evidence: nixbot build 3421] The new judge check's fixture path spelled `/run/secrets/vars/shared/…`, which `secrets-seam-confinement` matches textually. It failed in CI and was fixed in place with `--ignore-immutable`. The confinement check was not among the checks built before publishing.
- [low] [nit | evidence: tasks.md 6.3] The verify step expected `credentials export | wc -c` to print 64; it prints 65, because the CLI ends with a newline.
- [low] [nit | evidence: DeployMagnetiteAdminRotation.md] `omnigraph credentials remove --target magnetite`, run under a temporary configuration, removed nothing, because it ran under a fresh owner identity. The keychain item had to be deleted directly.
- [low] [nit | evidence: review follow-up c020fcb03] The registry requirement had been restated with a count ("sixteen judges"), which drifts. The obligation also first shipped without the per-obligation judge check that `modules/checks/README.md` requires.

## 3. Plan deviations

| Plan task | What changed | Why |
|-----------|--------------|-----|
| 1.2 | `flake.lib.inventorySettingValues` moved from fleet-topology into inventory-members; the topology files were regenerated | Declared role settings are deferred modules, so `settings.person` cannot be read directly; `fleet-topology-fresh` failed on the new instance |
| 2.1 | The actor requirement went into the change's delta (MODIFIED) rather than into the main spec directly | verify.md W25 |
| — | The delta for `fleet-obligation-registry-interface` was dropped; that requirement was corrected on main directly (`c020fcb03`) to name the literal list | review follow-up: a count drifts, and the main spec already needed the correction |
| — | Judge check `omnigraph-access-obligations`, group equality in the policy check, `hostsOfPerson` over `hostsOfAccount` (`80433c168`, `c020fcb03`) | review follow-up |
| 6.3 | The keychain item was deleted directly instead of by `credentials remove` | the remove missed it (§2) |

## 4. Skill / workflow compliance

| Skill                                            | Used |
|--------------------------------------------------|------|
| superpowers:brainstorming                        | no   |
| superpowers:writing-plans                        | no   |
| superpowers:using-git-worktrees                  | no   |
| superpowers:subagent-driven-development          | yes  |
| (transitive) superpowers:test-driven-development | yes (the judge check, red first) |
| (transitive) superpowers:requesting-code-review  | yes (verify, then a review) |
| superpowers:finishing-a-development-branch       | yes (the queue) |

### Deliberately Skipped Skills

- **`superpowers:brainstorming`**
  - **What was skipped**: the brainstorm artifact.
  - **Why this cycle**: the investigation report `logs/omnigraph-clients-20261128-143055.md` laid out options A to C, and the brief handed over a reviewed design (option C) with six decisions fixed. Only naming was left open, and it was settled by a question to the orchestrator.
  - **How to prevent recurrence**: `scope-judgment rule`. A change whose design arrives reviewed, with a cited investigation, records that investigation as its brainstorm input in design.md's Context rather than leaving the artifact absent; the schema could accept a pointer file for this case.
- **`superpowers:writing-plans`**
  - **What was skipped**: plan.md.
  - **Why this cycle**: tasks.md carried the file-level steps and the verify commands for one builder; there was no multi-agent split to plan.
  - **How to prevent recurrence**: `schema graph fix`. Let `verify` depend on `tasks` when a change declares a single builder, so plan.md is not a dangling artifact.
- **`superpowers:using-git-worktrees`**
  - **What was skipped**: a worktree.
  - **Why this cycle**: the repository's jj join workflow (changes off `trunk()` added to the shared join) gives isolation per change.
  - **How to prevent recurrence**: `one-off — schema boundary case`. The join replaces worktrees in this repository by design (fleet-wide agent context), so the row cannot apply here.

## 5. Surprises

- Clan's inventory hands role settings to readers as deferred modules (`{ imports = [ … ]; }`), not plain attribute sets. `roles.client.settings.person` evaluated to null until it was read through the layers.
- The confinement check matches text: a fixture path that only looks like the vars layout counts as naming the backend.
- An omnigraph keychain item is bound to the per-configuration owner identity in `~/.omnigraph/auth-state`, so `credentials remove` under another configuration finds nothing and reports success anyway.

## 6. Promote candidates → long-term learning

- [ ] [med] Build `secrets-seam-confinement` whenever a change adds a file under `modules/` that mentions secret paths, fixtures included.
  → **Promote to** skill (preferences-nix-checks-architecture)
  > **Why**: the textual rule failed CI on a fixture path in this cycle (nixbot build 3421).
  > **How to apply**: before publishing, when a new `.nix` file contains `vars/` or `clan.core.vars`, or a secret path in a fixture.
- [ ] [med] A change that carries a delta for a capability edits that capability only through the delta.
  → **Promote to** schema (openspec config `rules.specs`)
  > **Why**: W25; a direct main-spec edit beside a delta splits one capability's change across two places.
  > **How to apply**: whenever a change has `specs/<capability>/spec.md` and the code commit also touches `openspec/specs/<capability>/`.
- [ ] [low] Every new fleet obligation ships with its `mkJudgeCheck` fixture check in the same change.
  → **Promote to** CLAUDE.md
  > **Why**: `modules/checks/README.md` requires one per obligation, and the review had to ask for it.
  > **How to apply**: when adding a `fleetObligations.<key>`.
