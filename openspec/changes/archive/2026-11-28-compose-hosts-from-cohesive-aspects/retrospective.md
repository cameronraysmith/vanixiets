# Retrospective: compose-hosts-from-cohesive-aspects

> Written: 2026-11-28 (after verify passed with warnings, its findings had dated corrections and argentum and rosegold were deployed, before archive)
> Commit range: planning `68c045788` (#4376) and `6c362f02b` (design); ten code pull requests on `main` from `a7028532a` (#4443) to `e6c915824` (#4470); records `c35e46036` (#4464), `d1df742d0` (#4469), `3d6b5448a` (#4471), `9ae946f39` (#4514, the verification) and `19e90b2fa` (#4529, argentum's deploy)
> Worktree: merged to main; this retrospective and the archive are one further commit

---

## What the change set out to do

Each host body under `modules/machines/` stated capabilities several hosts share, and some hosts copied them: magnetite's body wired four services, the cloud hosts repeated their provider's disk and network settings, the Macs repeated the laptop shape and the documentation options, eight flags duplicated what importing a module already decides, and every Mac listed the ten binary caches twice (proposal Why). The change moved the shared statements into aspects (`<svc>-server`, cinnabar's feature keys, `hetzner-cloud`, `gcp-cloud`, `darwin-workstation`), deleted the flags, keyed the dual-exported modules through `flake.lib.exportAs`, stated the darwin activation order in `flake.lib.activationOrder` with the deploy record last, generated magnetite's ZFS boot units from one table, and wrote each darwin cache once (design D1-D11).

## 0. Evidence

- **Commit range**: ten code pull requests, in landing order: `a7028532a` (#4443), `b36b9b2a8` (#4448), `7aaff0b5d` (#4449), `103a0427d` (#4452), `1bc9415a6` (#4453), `4c90592e9` (#4454), `33f23d7c1` (#4461), `3ee7345ed` (#4462), `b728eddae` (#4468), `e6c915824` (#4470); 23 other commits are interleaved with them between `7018377df648` and `e6c915824` (task 9.1)
- **Diff size**: the ten code commits +3,761 / −3,381 across 129 file changes, artifacts included; `b36b9b2a8` (the otel-collector split, +1,834 / −1,753) and `33f23d7c1` (the server aspects, +796 / −705) are most of it
- **Tasks done**: 49/56 at archive (`tasks.md`); the 7 open tasks are listed under "Open items" with their reasons
- **Active hours**: about 11.5 h from the design (2026-11-27 05:24 −05:00) to the last code pull request (16:51 −05:00); verification on 2026-11-28 at 02:41 −05:00 and the deploys of argentum and rosegold that afternoon
- **New external dependencies**: none
- **Bugs encountered post-merge**: none observed. stibnite, argentum and rosegold were deployed with no account or group created or deleted and no message on `fleet-alerts` from each deploy's start (tasks 7b.5, 8.6)
- **OpenSpec validate state at archive**: `host-composition`, `host-composition-interface`, `devloop-collection-interface` and `telemetry-store-interface` valid under `openspec validate <spec> --type spec --strict`; `openspec validate --specs --strict` fails on the same 18 specs as on `main` before the sync, `world-assumptions` among them, on warnings only
- **Test coverage signal**: one `just drv-diff` per pull request against its own `drv-delta-*.txt`, all ten `result: PASS` (verify §2); mutants: electrum importing `gcp-cloud`, a `postActivation` snippet after the record on argentum, the ZFS table's quota at `17G`, the server aspects on pyrite without `greptimedb-server`, the attachment disagreement; the key-set cost measured for #4449

Commit chain (chronological):

```
68c045788 docs(openspec): plan the den-ready fleet architecture changes
6c362f02b docs(openspec): design compose-hosts-from-cohesive-aspects
a7028532a refactor(cinnabar): give each feature module its own key
b36b9b2a8 refactor(otel-collector): split the service module by unit
7aaff0b5d refactor: key dual-exported modules and state the darwin activation order
103a0427d fix(darwin): list each binary cache once in nix.conf
1bc9415a6 refactor: compose cloud hosts and three Macs from provider and workstation aspects
4c90592e9 feat(darwin): write the deploy record last in postActivation
33f23d7c1 refactor(magnetite): move service wiring into server aspects and generate the ZFS boot units
3ee7345ed refactor: enable a service by importing its module, not by a second flag
c35e46036 docs(openspec): record what the host-aspect pull requests proved and what stays open
b728eddae refactor(stibnite): take the workstation shape from the darwin-workstation aspect
d1df742d0 docs(openspec): cite the upstream sources of five world assumptions and record stibnite in the workstation aspect
e6c915824 refactor(shared-reference-tree): share the tree by importing the adapter, without an enable flag
3d6b5448a docs(openspec): state what `darwin-rebuild check` does and record stibnite's second activation
9ae946f39 docs(openspec): verify compose-hosts-from-cohesive-aspects against main
19e90b2fa docs(openspec): record argentum's deploy in the host-aspect and uid-mismatch changes
(this commit) docs(openspec): archive compose-hosts-from-cohesive-aspects and fail-darwin-activation-on-uid-mismatch
```

---

## 1. Wins

- Each of the ten pull requests was accepted on its own derivation comparison against an exact allow-list, all PASS on the first judgement; only #4452, #4454 and #4468 name host toplevels, all darwin (verify §2, F2).
- A cloud host that imports the other provider's aspect fails evaluation naming the host and both providers (`logs/chca-verify-mutant-electrum-gcp-20261128T072720Z.log`).
- A darwin `postActivation` snippet placed after the deploy record fails the Mac's machine check naming it (`logs/chca-verify-mutant-record-last-20261128T072821Z.log`); on stibnite, argentum and rosegold the record is the line before the relink in the running `activate`.
- Each Mac's `nix.conf` went from 21 substituters and 21 keys to 11 and 11, and the three deployed Macs show it (task 8.6).

## 2. Misses

- [med] [painful | evidence: tasks 9.1, 9.5, verify F7, F11] The plan's one diff over the whole change could not run: the change landed as ten pull requests with 23 other commits interleaved, several of them changing hosts. The per-pull-request comparisons stand in its place, and four of them ran on a base or compared commit other than the one that landed.
- [med] [painful | evidence: tasks 7b.5, 8.6] Deploying rosegold over the tinc mesh lost clan's connection: the new system restarted `org.tincr.vanixiets`, and clan's ssh session ran over that mesh. The first run's output ends at `reloading service org.tincr.vanixiets` with `exit=1`; on the Mac the activation went on through `brew bundle` and stopped before the homes, the system secrets and the record. A second run of the same system, with tincd already the new binary, exited 0 (`logs/rosegold-20261128-113431.log`).
- [med] [painful | evidence: `logs/rg-copy-20261128T1615Z.log`, `logs/arg-copy-lan-20261128T1533Z.log`, `logs/arg-copy-lan2-20261128T1542Z.log`] Copying the closure to a Mac failed signature checking (`lacks a signature by a trusted key`) although the deploying user is trusted there (`Trusted: 1`, `logs/rg-copy2-20261128T1621Z.log`); argentum's copy succeeded with `--no-check-sigs`, and rosegold's second copy succeeded.
- [low] [nit | evidence: verify F3, design Follow-ups] galena and scheelite still write `networking.useNetworkd` and `useDHCP` in their own files; "A capability several hosts run is declared once" is partly discharged.
- [low] [nit | evidence: verify F8, design Follow-ups] Nothing checks that `flake.nix`'s `nixConfig` equals `lib/caches.nix`; they match as sets today.
- [low] [nit | evidence: tasks 1.2, 0.1] The single baseline file was not written; each projection was recorded at its own commit's parent instead.

## 3. Plan deviations

| Plan task | What changed | Why |
|-----------|--------------|-----|
| D12, seven commits | Ten pull requests; stibnite's workstation shape (#4468) and the shared-reference-tree flag (#4470) landed separately | stibnite joined the aspect after #4453 (task 4.4), and the flag waited on another session's files (task 6.1) |
| 7.3, 7.4 | Moved into group 7b, its own pull request (#4454) | design D8 and Open Question 9 |
| 7.5, D11 | Named parts of `base` and `ai` not done | import depth reordered list options (design Resolved Question 10); done later by name-the-parts-of-base-and-ai (#4509) |
| 9.1, 9.5 | Not run | the interleaved commits make one diff unable to isolate this change |
| 8.6 | `darwin-rebuild check` ran on stibnite only | on the locked nix-darwin it runs the whole activation (A373); the uid comparison ran as the first step of each deploy |

## 4. Skill / workflow compliance

| Skill                                            | Used |
|--------------------------------------------------|------|
| superpowers:brainstorming                        | yes (`brainstorm.md`) |
| superpowers:writing-plans                        | yes (`plan.md`) |
| superpowers:using-git-worktrees                  | not evidenced in the change's files |
| superpowers:subagent-driven-development          | not evidenced in the change's files |
| (transitive) superpowers:test-driven-development | yes in the mutant form: each judge shown failing against a mutant |
| (transitive) superpowers:requesting-code-review  | not evidenced in the change's files |
| superpowers:finishing-a-development-branch       | yes (all ten pull requests merged) |

Review gates: no review-gate decision is recorded for this change beyond the reviews that ran before each commit landed; no review.md. `verify.md`'s Overall Decision is PASS WITH WARNINGS.

## 5. Surprises

- Moving a definition one import level deeper changed list order on stibnite (`users.knownUsers`, colima's packages) though no value changed; `lib.mkOrder` cannot place a default-priority definition between two others, so the order was declared rather than pinned (design Open Question 11).
- With the `r2` root store, the omnigraph quota unit is an empty unit, not absent, before and after the change (task 5.2, F4).
- A deploy over the mesh can lose its own connection when the system it deploys restarts tincd, and the activation continues on the Mac after the connection drops (Misses).

## 6. Promote candidates → long-term learning

- [ ] [med] **A Mac deployed over the tinc mesh can lose the deploy's connection when the new system restarts tincd; rerun the same system once tincd is at the new binary, and confirm by the deploy record and the profile, not the clan exit status.**
  → **Promote to** memory
  > **Why**: rosegold's first run exited 1 at the tincd reload while the activation continued on the Mac and stopped before the record; the second run exited 0.
  > **How to apply**: any darwin deploy whose closure changes the tincd binary or its launchd job.

---

## Superseded since

| What this change decided | Superseded by |
|--------------------------|---------------|
| `base` and `ai` stay implicit unions (D11, Resolved Question 10) | name-the-parts-of-base-and-ai (#4509): `flake.lib.{nixosBaseParts,darwinBaseParts,homeAiParts}` |
| List order follows import depth (A352's measured consequence) | shape-the-repository-for-its-readers: package lists and the Brewfile are sorted (`system/package-order.nix`) |
| The initrd networking part's place in `nixos.base` | shape-the-repository-for-its-readers: `initrd-networking` imported by the two provider aspects |
| electrum writes `boot.loader.grub.enable = false` | shape-the-repository-for-its-readers: `hetzner-cloud`'s server-type mapping sets the boot loader |

## Open items that outlive the change

| Item | Where it goes |
|------|---------------|
| Tasks 7b.5 and 8.6: blackphos is kept as configuration and not deployed; it is offline with no return expected. Its evidence is nixbot building `checks.aarch64-darwin.darwin-blackphos` on every pull request and the ten comparisons, each including its toplevel | not taken up |
| galena's and scheelite's `networking.useNetworkd` and `useDHCP` belong in `gcp-cloud` (F3) | a later change accepted on its own comparison |
| No check that `flake.nix`'s `nixConfig` equals `lib/caches.nix` (F8) | not taken up |
| A darwin deploy over the mesh loses its connection when the deploy restarts tincd | not taken up; rerun the same system (§6) |
| Copying a closure to a Mac fails signature checking for the trusted deploying user; done with `--no-check-sigs` | not taken up |
| Tasks 9.1 and 9.5: no diff spans the change | not taken up; the ten comparisons stand in their place |
| Task 9.4: `prek run --files` over the new files was not run | not taken up |
| Task 1.2: no single baseline file | not taken up |
| Task 7.5: named parts | done by name-the-parts-of-base-and-ai |
