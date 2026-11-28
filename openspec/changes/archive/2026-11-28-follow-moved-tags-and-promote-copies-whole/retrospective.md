# Retrospective: follow-moved-tags-and-promote-copies-whole

> Written: 2026-11-28 (after the second verification passed with one warning, closed in `0e87fc62e`, and magnetite, pyrite and stibnite were deployed, before archive)
> Commit range: on `main` `c1e42ed1c` (#4533) to `0e87fc62e` (#4542), then `2e01b3f80` (the in-review record)
> Worktree: merged to main; this retrospective and the archive are one further commit

---

## What the change set out to do

A tag upstream moved failed every tag fetch of a reference copy, and every update of a full copy, with git's `would clobber existing tag`, leaving the tag on its old commit; and `ghq-sync --full` left a copy without the objects of a commit only a tag reached, with no way left to fetch them.
The change makes a moved tag move, named with both commits, and makes a promote leave a copy whole or say `failed:` and leave it partial.

## 0. Evidence

- **Commit range**: `c1e42ed1c` to `0e87fc62e`, ten pull requests (#4533 to #4542), then `2e01b3f80`
- **Diff size**: +801 / −101 across 17 files, artifacts included; the code (`07436d0b3`, `5f8825123`, `7c76344f3`, `cf259f2b4`, `0e87fc62e`) +340 / −79 across 10 files
- **Tasks done**: 11/11 at archive (`tasks.md`)
- **Active hours**: about 2 h, from the proposal (2026-11-28 10:57 −05:00) to the last fix (11:46 −05:00), after about an hour of reproduction and measurement; deploys of the three hosts later the same day
- **New external dependencies**: `gawk` and `gnused` in `ghq-sync`'s `runtimeInputs`, which the promote already called without declaring them
- **Bugs encountered post-merge**: none observed; on stibnite `schpet/linear-cli` promoted whole and `can1357/oh-my-pi` updated with tags (task 5.1)
- **OpenSpec validate state at archive**: the change valid under `openspec validate --strict`; the synced specs leave the same set of specs failing `openspec validate --specs --strict` as `main` did, every finding a long-requirement or placeholder warning that predates this change
- **Test coverage signal**: `test_handler.py`'s moved-tag case inverted in place; `test_handler_history.py`'s full-clone case with a moved and a re-made tag and an unforced refspec; the boundary script's promote through the writer; the wrapper's promotes with `PATH` set to git and coreutils and `bin/ghq` with `PATH` empty and with a failing `dirname`; each red against the commit before it (`logs/cam-moved-tag-*`, `logs/cam-promote-whole-*`, `logs/cam144-r1-*`, `logs/ghq-bin-*`)

Commit chain (chronological):

```
c1e42ed1c docs(openspec): propose that tags follow upstream and promoted copies are whole
07436d0b3 fix(ghq-shared): move a tag upstream moved instead of failing the request
5f8825123 fix(ghq-sync): promote a copy whole, every ref's objects included
15e1b641a chore(openspec): bind the tags and promote change to its Linear story
02be70197 docs(openspec): verify that tags follow upstream and promoted copies are whole
7c76344f3 fix(ghq-sync): promote through the writer, and force no ref but tags
2316d8814 docs(openspec): record the promote's PATH, tag refspec and partial-clone settings
cf259f2b4 fix(ghq-shared): build bin/ghq with writeShellApplication
b10c81fa1 docs(openspec): verify the promote through the writer and bin/ghq built as a shell application
0e87fc62e fix(ghq-shared): stop bin/ghq's walk up to a repository when dirname gets no further
2e01b3f80 chore(openspec): record CAM-144 in review
```

## 1. Wins

- The closing check was measured before it was chosen: walking every object of every ref took 181.5 s on the blobless `nixpkgs` copy, the walk of what the refetch did not name 1.2 s (`logs/cam-promote-check-timing-20261128-105353.log`), and `fsck` was shown blind to missing objects below a promisor pack.
- The reproduction of the moved tag located the rejecting fetches in the handler, not in ghq, before any change (`logs/cam-moved-tag-repro-20261128-105608.log`).
- Both stibnite copies that motivated the change were repaired by the deployed code with the commands the tasks named.

## 2. Misses

- [high] The first promote called `sed` and `awk`, which `ghq-sync` did not declare, so every promote through the writer failed (F7); the tests ran in the Nix sandbox, where `stdenv` provides both, and could not see it.
- [med] The full copy's tag fetch first used `--tags --force`, which forces every refspec of the fetch (W22).
- [med] `bin/ghq` called `dirname` from its caller's `PATH`, and its walk up to a repository looped forever when `dirname` failed, since `errexit` does not apply inside a command substitution.
- [low] An annotated tag re-made at the same commit moved silently at first (W23).

## 3. Plan deviations

- The spec's sentence "It SHALL NOT force a local tag that moved upstream" was reversed mid-change by decision, after the moved-tag defect was found on `can1357/oh-my-pi`; the requirement holding it was split so each part passes the length limit (design D5).
- The promote's failure rule narrowed from setting the promisor settings back to leaving them as found, and widened to removing every remote's promisor settings and `extensions.partialclone` once the copy is whole (D4).
- `bin/ghq` became a `writeShellApplication` instead of gaining another substituted path.

## 4. Skill / workflow compliance

| Skill                                            | Used |
|--------------------------------------------------|------|
| superpowers:brainstorming                        | no |
| superpowers:writing-plans                        | no |
| superpowers:using-git-worktrees                  | no: commits in the shared jj working copy, built from scratch clones |
| superpowers:subagent-driven-development          | yes: building and verifying ran in separate agents |
| (transitive) superpowers:test-driven-development | yes: every case red against the commit before it |
| (transitive) superpowers:requesting-code-review  | yes in the form of two verification rounds |
| superpowers:finishing-a-development-branch       | yes (#4533 to #4542 merged) |

### Deliberately Skipped Skills

- **What was skipped**: `brainstorming` and `writing-plans`.
- **Why this cycle**: the change began as a fix with both defects reproduced on stibnite (`logs/linear-cli-missing-blobs-20261128-104838.log`, the writer's log at 2026-11-28T15:35:55Z) and their remedies decided in the request; the design records the two decisions that were open.
- **How to prevent recurrence**: scope-judgment rule: a change whose defect is reproduced and whose remedy is decided before the proposal may go straight to proposal and design, the design carrying the alternatives a brainstorm would.
- **What was skipped**: `using-git-worktrees`.
- **Why this cycle**: the repository's working rules forbid creating a jj workspace or git worktree; several sessions share one working copy.
- **How to prevent recurrence**: one-off — schema boundary case: commits evaluated in scratch clones give the same isolation.

Review gates: `verify.md` records two verifications; the second's verdict is PASS WITH WARNINGS, its one warning closed in `0e87fc62e`.

## 5. Surprises

- `git fetch --tags --force` forces every refspec of the fetch, not only tags.
- `git fsck --connectivity-only` accepts objects missing below a promisor pack while any promisor remote is configured, and reported `kanidm` clean with 53,751 objects missing.
- `writeShellApplication` prepends its `runtimeInputs`, so a script built with it finds what it declares whatever `PATH` it is given; a test that runs it in the Nix sandbox hides an undeclared program the sandbox happens to provide.

## 6. Promote candidates → long-term learning

- [ ] [high] **Run a script that a service calls with the service's own PATH in its test.**
  → **Promote to** memory
  > **Why**: the promote passed in the sandbox and failed on every host for want of `sed` and `awk`.
  > **How to apply**: any script the writer or another service runs with a fixed PATH.
- [ ] [med] **Force tags with `+refs/tags/*:refs/tags/*`, never `--force`.**
  → **Promote to** memory
  > **Why**: `--force` forces every refspec of the fetch.
  > **How to apply**: any fetch meant to move tags only.

---

## Open items that outlive the change

| Item | Where it goes |
|------|---------------|
| A copy with another remote's refs, as `kanidm`'s `upstream`, is promoted whole only if `origin` serves those objects; otherwise the promote fails and keeps it partial | not taken up |
| The ten-second-limited reproduction of the looping walk is a hang, not a fast failure, inside the wrapper check if the bound regressed | not taken up |
