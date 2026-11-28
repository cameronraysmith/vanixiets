# Retrospective: fail-darwin-activation-on-uid-mismatch

> Written: 2026-11-28 (after verify passed with warnings and stibnite, argentum and rosegold were deployed, before archive)
> Commit range: planning `58d74bc15` (#4442); then on `main` `ccc1a8db1` (#4455); records `c35e46036` (#4464), `3d6b5448a` (#4471), `8918ef77a` (#4512) and `19e90b2fa` (#4529, argentum's deploy)
> Worktree: merged to main; this retrospective and the archive are one further commit

---

## What the change set out to do

nix-darwin does not fail when the uid recorded for an account differs from the uid the account has on the Mac: activation prints a warning, skips the account and succeeds, leaving it unmanaged (A346). The change renders, for each darwin host, one comparison of `id -u <account>` with the recorded uid of every attached account into `home-manager-integration.uidPreflight`, runs it in `preActivation` at order 600, before any step that changes the Mac, and fails the activation naming every mismatch; `checks.x86_64-linux.darwin-uid-preflight` runs the rendered comparison under a stub `id` (design D2-D5).

## 0. Evidence

- **Commit range**: `58d74bc15` (plan, #4442), `ccc1a8db1` (the comparison and its check, #4455); 2 commits of the change, then the records listed above
- **Diff size**: `ccc1a8db1` +337 / −22 across 9 files, artifacts included
- **Tasks done**: 11/13 at archive (`tasks.md`); the 2 open tasks are listed under "Open items" with their reasons
- **Active hours**: about 2 h from the plan (2026-11-27 10:54 −05:00) to the code (12:50 −05:00); deploys of stibnite on 2026-11-27 and 2026-11-28 and of argentum and rosegold on 2026-11-28
- **New external dependencies**: none
- **Bugs encountered post-merge**: none observed. Every deploy since passed the comparison with no `unexpected uid` line, and no account or group was created or deleted (tasks 4.2-4.4)
- **OpenSpec validate state at archive**: `darwin-account-uid-agreement` and `darwin-account-uid-agreement-interface` valid under `openspec validate <spec> --type spec --strict`; `openspec validate --specs --strict` fails on the same 18 specs as on `main` before the sync, `world-assumptions` among them, on warnings only
- **Test coverage signal**: `darwin-uid-preflight` with three cases per darwin host and three mutants killed (`logs/fdaum-3-mutants-20261127T175059Z.log`); `just drv-diff 3fea6f9b152e 2d5daa389571` with `drv-delta.txt`, PASS, every NixOS toplevel identical

Commit chain (chronological):

```
58d74bc15 docs(openspec): plan failing darwin activation on a uid mismatch
ccc1a8db1 feat(darwin): fail activation when an account's uid differs from its record
c35e46036 docs(openspec): record what the host-aspect pull requests proved and what stays open
3d6b5448a docs(openspec): state what `darwin-rebuild check` does and record stibnite's second activation
8918ef77a docs(openspec): record the verification, re-measurement and deploy of the repository-shape changes
19e90b2fa docs(openspec): record argentum's deploy in the host-aspect and uid-mismatch changes
(this commit) docs(openspec): archive compose-hosts-from-cohesive-aspects and fail-darwin-activation-on-uid-mismatch
```

---

## 1. Wins

- The comparison landed at activation order 600 and runs first in every Mac's `activate` (line 36 on argentum and rosegold, lines 36-41 on stibnite), before nix-darwin's own `preActivation` text and every step that changes the Mac.
- stibnite, argentum and rosegold passed it at their deploys with no `unexpected uid` line, and on each `id -u` equals `dscl`'s `UniqueID` for every declared account (tasks 4.2-4.4).
- The check kills a comparison that is empty, one that ignores a mismatch and one that fails an absent account, each on the case it must fail.

## 2. Misses

- [med] [painful | evidence: design.md, A373, task 4.2 correction] The plan had the operator run `sudo darwin-rebuild check` before each deploy as a step that changes nothing. On the locked nix-darwin `activate`'s `env -i` line drops `checkActivation`, so `check` runs the whole activation without setting the profile. It ran on stibnite only; task 4.2 is reworded to the comparison each deploy runs first, the original kept in a dated correction.
- [low] [nit | evidence: verify W3] The check mismatches one account at a time; two mismatches at once and a mixed absent and mismatched case are not exercised.
- [low] [nit | evidence: verify W1] The check runs the comparison's text, not its position; a later definition below order 600 that changes the Mac would pass it.

## 3. Plan deviations

| Plan task | What changed | Why |
|-----------|--------------|-----|
| 4.2 | Reworded from `sudo darwin-rebuild check` before each deploy to the comparison the deploy's activation runs first | `check` runs the whole activation on the locked nix-darwin (A373) |
| 4.3, 4.4 | Met on stibnite, argentum and rosegold; open for blackphos | blackphos is offline with no return expected and is kept as configuration |

## 4. Skill / workflow compliance

| Skill                                            | Used |
|--------------------------------------------------|------|
| superpowers:brainstorming                        | yes (`brainstorm.md`) |
| superpowers:writing-plans                        | yes (`plan.md`) |
| superpowers:using-git-worktrees                  | not evidenced in the change's files |
| superpowers:subagent-driven-development          | not evidenced in the change's files |
| (transitive) superpowers:test-driven-development | yes in the mutant form: three mutants of the comparison killed |
| (transitive) superpowers:requesting-code-review  | not evidenced in the change's files |
| superpowers:finishing-a-development-branch       | yes (#4455 merged) |

Review gates: no review-gate decision is recorded for this change beyond the reviews that ran before each commit landed; no review.md. `verify.md`'s Overall Decision is PASS WITH WARNINGS.

## 5. Surprises

- `darwin-rebuild check` on stibnite left `/run/current-system` at the new closure and wrote a deploy record, with no `ok` line (A373, `logs/stibnite-post-activation-supplement-20261127-171547.log`).

## 6. Promote candidates → long-term learning

- [ ] [low] **On this nix-darwin, `darwin-rebuild check` is an activation; do not plan it as a dry run.**
  → **Promote to** memory
  > **Why**: the plan's pre-deploy check would have activated each Mac.
  > **How to apply**: any darwin task that asks for a check before deploying.

---

## Open items that outlive the change

| Item | Where it goes |
|------|---------------|
| Tasks 4.3 and 4.4: blackphos is kept as configuration and not deployed; it is offline with no return expected. The comparison has never run on it and A374 is unobserved there; its evidence is evaluation only (tasks 1.1, 2.1, 3.1, 4.1, and nixbot building `checks.aarch64-darwin.darwin-blackphos` on every pull request) | not taken up |
| A disagreeing uid has not been observed on a real Mac; two mismatches at once are not tested (W3) | not taken up |
| The check does not hold the comparison's position (W1) | not taken up |
