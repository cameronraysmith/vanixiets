# Retrospective: key-modules-and-derive-memberships

> Written: 2026-11-28 (after verify passed with warnings W1 and W2)
> Commit range: `01c2ec893..8acbb7231`, then the archive commit
> Worktree: merged to main

---

## 0. Evidence

- **Commit range**: `01c2ec893..8acbb7231`, the plan and six step commits, each landed as its own pull request (4574–4580), then this archive.
- **Diff size**: +683 / -849 lines over the six step commits, 58 files. The openclaw deletion (`d67b59342`) accounts for 703 of the deleted lines.
- **Tasks done**: 44/44. Task 7.4 was ticked at archive, once the token-delivery archive (`abb8277fb`, PR 4581) put `### Requirement: An instance's clients are hosts of its person` into `openspec/specs/graph-store-interface/spec.md` on main.
- **Active hours**: about 1 h 45 min, from the Linear issue (23:15Z) to the last step's merge (00:30Z, PR 4580) and this archive.
- **Subagent dispatches**: a builder for the six steps, an Opus reviewer, and a verifier (exact count not recorded).
- **New external dependencies**: none.
- **Bugs encountered post-merge**: none.
- **OpenSpec validate state at archive**: `openspec validate key-modules-and-derive-memberships --strict` passes (task 7.3, after one warning was fixed).
- **Test coverage signal**: one new check, `checks.x86_64-linux.inventory-members-agree` (fleet inventory plus a mutated fixture that must fail), and per-step drvPath spot checks of the ten toplevels. One stack comparison: 6 NixOS, 4 darwin, 20 homes and 24 VM tests identical.

Commit chain (chronological):

```
60df5c808 docs(openspec): plan keyed named modules and registry-derived memberships
68f30cf1c refactor(modules): key every named module by its declaration
342883c43 feat(checks): hold the membership resolver to clan's resolution
d67b59342 refactor(clan): derive three memberships and delete the openclaw service
d02bb910b refactor(clan): generate omnigent worker accounts from the worker relation
25f0a3808 refactor(omnigraph): mark graph store clients on their host-user attachments
8acbb7231 refactor(modules): delete the dnscrypt-proxy enable flag
<archive> docs(openspec): archive key-modules-and-derive-memberships
```

---

## 1. Wins

- The plan held. The six steps landed in the planned order, each with a spot check of the ten toplevels against the same base and every toplevel unchanged (tasks groups 1–6).
- Keying fixed a real double application with no other change. magnetite's ntfy-alerter `runtimeInputs` went from `["ntfy-sh-2.37.2","ntfy-sh-2.37.2"]` to one entry (`logs/kmdm-1-verify-20261128T232348Z.txt`), and every host and home derivation stayed identical across the stack.
- The membership restatement is now held to clan's own resolution, and a mutated fixture fails it (`342883c43`, design D3), without editing `modules/lib/inventory-members.nix`.
- The stack comparison was the only check of the six combined steps, and it showed no host, home or VM test change (`logs/drv-diff-bcfa7fc6948c-4d5b7e6a5ae3-20261128T233554Z/report`).

## 2. Misses

- [med] [painful | evidence: verify.md W1, the 7.2 report's `UNDECLARED` lines] The allow-list was both over- and under-declared. It declared `justfile-references` on a condition (in case the base allow-list did not name it) and listed the docs consumers from a search, not from each check's inputs. It missed the three checks that read the committed vars tree (`commit-signing-key`, `secrets-encryption-integrity`, `sops-correspondence`) and `ntfy-provisioning`. The comparison therefore ended FAIL. The four were traced and declared afterwards, but no `drv-diff` run has exited 0 on the completed list.
- [med] [painful | evidence: verify.md §Review] An Opus review found seven issues, all fixed in a review-fix round before verify: the `eval-fleet-topology` allow-list entry, the enable-flag rule (made consistent by keeping mergify's flag), the omnigent-domain wording, stale wrapper comments, ids and revisions in comments, the emptied `modules/flake-parts.nix` (now deleted), and the shared spot-check base noted on 7.2.
- [med] [painful | evidence: the orchestrator's report] About 30 minutes of GitHub outages stalled publishing and merging of the stacked pull requests.
- [low] [nit | evidence: verify.md W2] Two fleet-host-registry scenarios ("A host with the deciding facts joins without an edit to the instance", "An unenrolled host is not a member") were checked by reading the predicates, not with the throwaway tree they describe.
- [low] [nit | evidence: tasks.md 7.3] The first strict validate failed on one requirement over 500 characters, in graph-store-interface.

## 3. Plan deviations

| Plan task | What changed | Why |
|-----------|--------------|-----|
| 7.1 | No separate `logs/kmdm-7-allow-<UTC>.txt`; the comparison's `report` records each check's status | the report's `base allow-list` and per-entry lines already carry it |
| 7.2 | A first comparison (base `81f0aced41c9`, started 23:26:49Z) was interrupted after its before-dumps. A second run, against main `bcfa7fc6948c` after the restack, is the record. It ended FAIL on four undeclared changes, which were then declared without a rerun | the base moved under the stack; verify.md W1 |
| 7.4 | Ticked at archive instead of at verify | the token-delivery archive landed on main later (PR 4581) |
| — | `modules/flake-parts.nix` deleted rather than left empty; mergify's `enable` flag kept | review-fix round |

## 4. Skill / workflow compliance

| Skill                                            | Used |
|--------------------------------------------------|------|
| superpowers:brainstorming                        | no (brainstorm.md records the den/gen/clan review as its input) |
| superpowers:writing-plans                        | yes  |
| superpowers:using-git-worktrees                  | no   |
| superpowers:subagent-driven-development          | yes  |
| (transitive) superpowers:test-driven-development | yes (the equivalence check's mutated fixture) |
| (transitive) superpowers:requesting-code-review  | yes (Opus review, then verify) |
| superpowers:finishing-a-development-branch       | yes (the merge queue) |

### Deliberately Skipped Skills

- **`superpowers:brainstorming`**
  - **What was skipped**: the interactive session. The artifact exists.
  - **Why this cycle**: scope came from the reviewed determination in `logs/den-clan-review-20261128/DETERMINATION.md`, which brainstorm.md cites.
  - **How to prevent recurrence**: `scope-judgment rule`. When a design arrives reviewed, record the review as the brainstorm's input, as brainstorm.md does.
- **`superpowers:using-git-worktrees`**
  - **What was skipped**: a worktree.
  - **Why this cycle**: the repository's jj join workflow isolates each change off `trunk()`.
  - **How to prevent recurrence**: `one-off — schema boundary case`. This repository uses the join in place of worktrees by design, so the row cannot apply.

## 5. Surprises

- The ntfy-alerter generator's script changed, which made `ntfy-provisioning` change. The duplicate `ntfy-sh` was in the generator's `runtimeInputs`, not just in the host configuration. A keyed module can therefore change a vars generator's derivation while every toplevel stays the same.
- Deleting a service's vars changes every check whose source is the committed vars tree, not only the checks that name the service.

## 6. Promote candidates → long-term learning

- [ ] [med] Build a drvPath allow-list from each check's inputs: trace which checks read the files a step edits or deletes (`vars/`, `packages/docs`, `modules/`). Never declare an entry on a condition.
  → **Promote to** skill (preferences-nix-checks-architecture)
  > **Why**: this cycle's list was over-declared (a conditional `justfile-references` entry) and under-declared (four vars-tree and generator readers), so the one comparison failed and was not rerun (verify.md W1).
  > **How to apply**: when writing a change's `drv-delta.txt` before a `drv-diff` run. The candidates are the checks whose `src` covers a changed path, found with `nix derivation show`.
- [ ] [low] After any late edit to an allow-list, rerun the comparison so a run exits 0 on the list that lands.
  → **Promote to** schema (verify instruction for drv-diff evidence)
  > **Why**: W1 remains open at archive because the four declarations came after the only completed run.
  > **How to apply**: whenever `drv-delta.txt` changes after its comparison ran.
