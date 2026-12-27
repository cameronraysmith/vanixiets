# Verification Report

> This file is produced by the `openspec-verify-change` skill after apply completes, to confirm that the
> implementation is consistent with the specs / design / tasks. Any failed check must be returned to its
> corresponding artifact for correction before re-running verify.

**Change**: `<change-name>`
**Verified at**: `YYYY-MM-DD HH:mm`
**Verifier**: `<who / which agent>`

---

## 1. Structural Validation (`openspec validate --all --json`)

- [ ] All items report `"valid": true`

**Result**:

```text
<paste a summary of the openspec validate --all output>
```

If any items fail, list their id and issues:

| Item | Type | Issues |
|---|---|---|
| — | — | — |

---

## 2. Task Completion (`tasks.md`)

- [ ] All `- [ ]` have been changed to `- [x]`

**Incomplete tasks** (if any):

| Task | Reason incomplete | Blocks archive? |
|---|---|---|
| — | — | — |

---

## 3. Delta Spec Sync State

For each delta spec file reported by the CLI
(`openspec status --change "<change-name>" --json | jq -r '.artifactPaths.specs.existingOutputPaths[]'`),
compare against the corresponding main capability spec:

| Capability | Sync status | Notes |
|---|---|---|
| — | synced / pending sync / N/A | — |

---

## 4. Design / Specs Coherence Spot Check

Spot-check whether the decisions in `design.md` are reflected in the Requirements and
Scenarios of `specs/*.md`:

| Sampled item | design description | specs correspondence | Gap |
|---|---|---|---|
| — | — | — | — |

**Drift warnings** (non-blocking):

- <if any, list them; if none, write "none">

---

## 5. Implementation Signal

- [ ] No unstaged files in the worktree
- [ ] All code changes are committed

**Commit range** (if known): `<from-sha>..<to-sha>`

---

## 6. Front-Door Routing Leak Detector (warning, non-blocking)

Design output should not land in `docs/superpowers/specs/` (the brainstorm artifact's
output redirection routes it to the change's resolved brainstorm.md: the `brainstorm`
entry in `artifactPaths` from `openspec status --change "<change-name>" --json`).

Detect:

```bash
ls docs/superpowers/specs/*.md 2>/dev/null
```

- [ ] No files, or any existing files are legitimate residue from before schema installation

**Leak list** (if any):

| File | Content captured into change? | Recommended action |
|---|---|---|
| — | — | — |

> Does not block archive. Leaks produced by a new schema-installed cycle should be moved into
> the change's brainstorm.md (resolved via `artifactPaths.brainstorm`) or `design.md`, then the
> original file deleted.

---

## 7. Deferred Manual Dogfood vs Automated Test Equivalence

For each manual dogfood / smoke task in plan.md marked `[~]` deferred, list the
equivalent automated test coverage item by item. If there is no equivalent automated test, that item should be treated as a **real gap**
rather than a legitimate deferral, and recorded in the retrospective Misses.

| Deferred dogfood (plan §) | Equivalent automated test | Coverage assessment | Real gap? |
|---|---|---|---|
| e.g. §11.3 `compose up + curl /actuator/health` | `LinebcIntegrationApplicationTests` (Testcontainers, 24s) | Spring context boot + Flyway run complete + main beans injected | no (equivalently covered) |
| — | — | — | — |

> **Interpretation rules**:
> - "Equivalent" = the automated test's assertion set is a superset of the manual dogfood's expected assertions
> - "Coverage assessment" = list the layers actually exercised (context / DB schema / wiring / HTTP path / etc.)
> - For any row where Real gap = yes, the Overall Decision can still PASS, but a follow-up item must be left in the retrospective

> **When this whole section may be left blank**: when plan.md has no rows marked `[~]` at all, this section does not need to be filled in (blank means PASS).
> As soon as any `[~]` appears in plan.md, this section must be filled in item by item, otherwise the Overall Decision should be downgraded to FAIL.

---

## 8. Designation Lint and Discharge Coherence (warning, non-blocking)

These checks are executed by the agent. `openspec validate` checks markdown structure and delta
well-formedness only, so do not report this section as validation.

**8a. Designation lint**

For each delta spec tagged `behavioral` in the proposal's Capabilities section, resolve the content nouns of its
requirement statements against the designation table in `openspec/specs/world-assumptions/spec.md`.
If `world-assumptions` does not yet exist, record that as the finding; a clean report with no designation table is vacuous.

**Unresolved nouns** (if any):

| Noun | Delta spec / requirement | Where it belongs: the designation table, or the requirement in `machine-interface` |
|---|---|---|
| — | — | — |

**8b. Discharge coherence**

For every ADDED or MODIFIED requirement in this change, record which interface properties and which world assumptions discharge it:

| Requirement | Discharged by (S) | Under (W) | Status |
|---|---|---|---|
| — | — | — | — |

> **Interpretation rules**:
> - A requirement with no named discharging property is recorded `undischarged` with a follow-up; it is never omitted and never silently accepted
> - Undischarged rows feed retrospective §6 Promote, where `world-assumption` and `architecture-decision` are valid promotion destinations
> - The Status of each world assumption names what was observed, and over what window: `configured` (the setting exists), `not violated` (no counter-evidence in the window), or `observed` (the assumption's own claim was seen to hold)
> - Write `holding` only with an observation of the assumption's own claim

**8c. Alphabet check**

Behavioral requirements must not name interface phenomena, and interface requirements must not reference world state
the machine cannot observe. Record violations; do not rewrite the spec here.

**Violations** (if any):

| Requirement | Stratum | Violation |
|---|---|---|
| — | — | — |

> Does not block on its own. Blocks only when this section is empty and the proposal tagged any capability `world` or `interface`:
> that means the stratum analysis was skipped, not that it was clean.

---

## Overall Decision

- [ ] (pass) PASS: may proceed to retrospective, archive, then finishing-a-development-branch
- [ ] (warn) PASS WITH WARNINGS: may proceed to subsequent steps but note: `<explanation>`
- [ ] (fail) FAIL: return to the failed artifact, correct it, then re-run verify

**Next step**:

<describe the next action>
