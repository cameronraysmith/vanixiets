# Retrospective: heal-updates-blocked-by-shallow-boundaries

> Written: 2026-11-28 (after the narrowed change's verification passed with warnings and magnetite, pyrite and stibnite were deployed, before archive)
> Commit range: first design `494502977` (plan); the narrowed change on `main` `7115e8b5d` (#4515) to `9e15b2572` (#4523); then `17054946d`, `bbd94f8e8` and `65e6a5a9a` (records and relock)
> Worktree: merged to main; this retrospective and the archive are one further commit

---

## What the change set out to do

A reference copy stops updating when upstream's branch moves past a commit the copy holds without its history: every refresh fails with git's fast-forward refusal, and nothing says why (A381).
The change first had the writer heal such an update itself; it now has the writer report it, keep git's outcome, and name a repair that hides no history the copy holds.

## 0. Evidence

- **Commit range**: the plan of the automatic heal (`494502977`) and its fourteen commits, kept out of `main` as a record; the narrowed change `7115e8b5d` to `9e15b2572`, nine pull requests (#4515 to #4523), then the text, relock and Linear records `17054946d`, `bbd94f8e8`, `65e6a5a9a`
- **Diff size**: the narrowed change and its records +820 / −577 across 17 files; its code (`c9d0d3f95`, `7f4e96031`, `9e15b2572`) +420 / −76 across 11 files, the handler +58 / −1 against `main` where the heal's chain added +493 / −42
- **Tasks done**: 12/12 at archive (`tasks.md`)
- **Active hours**: about 9 h, from the plan (2026-11-27 19:09 −05:00) to the in-review record (2026-11-28 04:00 −05:00); the heal took the first 7 h
- **New external dependencies**: none
- **Bugs encountered post-merge**: none observed; no update on magnetite, pyrite or stibnite logged ` boundary=blocked` after the deploys (task 5.1)
- **OpenSpec validate state at archive**: the change valid under `openspec validate --strict`; the synced specs valid under `openspec validate --specs --strict`
- **Test coverage signal**: `test_handler_boundary.py` and its check `package-ghq-shared-test-handler-boundary` (6 to 8 s on magnetite): five shapes, including the root at a fetch's depth and a branch upstream rewrote, and a finding that cannot start or times out; red against `main`'s handler in `logs/cam140-report-red-boundary-20261128-023419.log` and `logs/cam140-say-less-red-boundary-20261128-025706.log`; the deployed handler passed it on stibnite (`logs/cam140-close-deployed-boundary-20261128-174231.log`)

Commit chain (chronological, the narrowed change):

```
7115e8b5d docs(openspec): narrow the shallow-boundary change to reporting a blocked update
c9d0d3f95 feat(ghq-shared): say when a shallow boundary blocks an update, and how to repair it
ae1a3fbed docs(ghq-sync): say that a sized deepen can hide held history, and name the safe form
b83c464f4 docs(openspec): verify reporting an update a shallow boundary blocks
7f4e96031 fix(ghq-shared): report only what the clone shows of a shallow boundary on a failed update
a7a8f5038 docs(openspec): say only what the clone shows of a shallow boundary, and what the repair costs
45edb75c2 docs(openspec): verify that the report of a shallow boundary says only what the clone shows
9e15b2572 fix(ghq-shared): say when a boundary line after the deepen means a deeper history
17054946d docs(ghq-sync): qualify how a reader recognises a rewritten upstream branch
bbd94f8e8 chore(apm): relock apm.lock.yaml from main for the shallow-boundary skill text
65e6a5a9a chore(openspec): record CAM-140 in review
```

## 1. Wins

- Narrowing to a report ended a loop no remedy closed: the report writes nothing, so it can hide nothing and block nothing, and it passed its second verification (`verify.md` §11).
- Each verification of the heal reproduced its finding in a script kept under `logs/` (`cam140-reverify*`), and each remedy's case failed against the previous handler before it passed; the record of four failures is what justified narrowing.
- The repair the reply names was proven, not reasoned: the deepen of 1,000,000 hid nothing in every shape the heal had failed on, including the root at a fetch's depth.

## 2. Misses

- [high] The automatic heal was built and verified four times before it was set aside (`verify.md` §§3, 7, 8 and 9): each crash-safety remedy exposed another state in which held history stayed hidden or the copy stayed blocked. The report could have been the first step.
- [med] The first report claimed a cause (`upstream's branch has moved past it`) the clone cannot show; a rewritten branch through such a commit got a repair that could not work (F6, §10).
- [low] The usage text first said a stopped deepen leaves the history as it was without saying a killed git can leave `shallow.lock`, fixed before landing.

## 3. Plan deviations

- The plan's automatic heal, repair of `.git/shallow`, repair record, `healLimit` and pending state were all dropped; the design records why (§ "The automatic heal this change set aside").
- `brainstorm.md` and `plan.md` were dropped with the heal; tasks were rewritten for the report, with groups 4 and 5 added by the verification rounds.
- A382 changed from a claim about `.git/shallow`'s form to the depth assumption behind the named repair.

## 4. Skill / workflow compliance

| Skill                                            | Used |
|--------------------------------------------------|------|
| superpowers:brainstorming                        | yes for the heal (`brainstorm.md` on `wvoqwttx`); dropped with it |
| superpowers:writing-plans                        | yes for the heal (`plan.md`); dropped with it |
| superpowers:using-git-worktrees                  | no: commits were made in the shared jj working copy and evaluated from scratch clones under `/tmp` |
| superpowers:subagent-driven-development          | yes: building and verifying ran in separate agents |
| (transitive) superpowers:test-driven-development | yes: every case red against the previous handler first |
| (transitive) superpowers:requesting-code-review  | yes in the form of six verification rounds, four of the heal and two of the report |
| superpowers:finishing-a-development-branch       | yes (#4515 to #4523 merged) |

### Deliberately Skipped Skills

- **What was skipped**: `using-git-worktrees`.
- **Why this cycle**: the repository's working rules forbid creating a jj workspace or git worktree; several sessions share one jj working copy, and builds run from scratch clones of commits.
- **How to prevent recurrence**: one-off — schema boundary case: this repository's concurrency model replaces worktrees with commits evaluated in scratch clones, which serves the same isolation.

Review gates: `verify.md` records six verifications (§§1–6 and 7–9 of the heal, 10 and 11 of the report); the last verdict is PASS WITH WARNINGS.

## 5. Surprises

- git marks a root commit as a boundary when a depth fetch's depth equals its distance from the tip (`verify.md` §9, F5).
- A branch upstream rewrote onto history through a commit held without its history looks, from the clone, exactly like one that moved past it (F6).
- `git fetch --tags --force` forces every refspec of the fetch, not only tags (found in the next change's verification, W22).

## 6. Promote candidates → long-term learning

- [ ] [high] **When a remedy's crash-safety needs a second remedy, try the version that writes nothing first.**
  → **Promote to** memory
  > **Why**: four verification rounds of the heal each found a new hidden-history state; the report needed two.
  > **How to apply**: any automatic repair of repository state whose verification fails on a stop or crash case.
- [ ] [med] **A diagnostic line states only what the observer can know.**
  → **Promote to** memory
  > **Why**: the first report named a cause the clone could not tell apart from another.
  > **How to apply**: writing any reply or log line that explains a failure.

---

## Open items that outlive the change

| Item | Where it goes |
|------|---------------|
| A382 rests on four measured repositories, not a survey of the tree (W17) | not taken up; a line still appearing after the named deepen shows a deeper history, and `ghq-sync --full` repairs it |
| The record of the automatic heal stays in `verify.md` §§1–9 and the chain `xkmoyvll`…`wvoqwttx`, outside `main` | kept as a record |
