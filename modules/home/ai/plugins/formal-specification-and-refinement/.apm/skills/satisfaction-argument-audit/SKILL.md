---
name: satisfaction-argument-audit
description: >
  Milestone audit of the satisfaction argument that a program meets a specification meets stated intent, generalized across proof institutions (Lean, Rust via Charon/Aeneas, Dafny, Verus). Use before a release or a milestone; before writing an external claim about what is verified, in a README, a design document's promise section, or a customer conversation; when inventorying a trust surface of sorry, axiom, unsafe, or assume declarations, or any opt-in verification mode that silently skips unmarked units; or when checking a formal specification against its stated intent by blind informalization. Runs in fresh context, after the proof gate is green, and produces a report that never gates on an exit code and never changes code. Points up to preferences-requirements-engineering for the WRSPM ontology this audit's gates discharge.
---

# Satisfaction argument audit

The satisfaction argument is the chain by which a program is claimed to meet a specification, and that specification to meet a stated intent.
This skill audits the chain: it re-checks both links, lists what the verification bypasses, tests each public claim for vacuity, and drafts wording that is safe to give to an outside reader.
It produces a report and changes no code.

## When to use, when not

Use it before a release or another stopping point, before writing a claim about what is verified for readers outside the work, and whenever someone asks what a proof rests on or whether a specification says what was meant.
Do not run the whole audit on every edit: it reads everything again from a clean context, which is worth its cost only when the state is stable.
Gates one and two run more often, as each says below.

An *institution* here is a proof system with its own kind of statements and its own notion of what satisfies them, such as Lean, Dafny or Verus; a claim is meaningful only within the one it is stated in.

## The three gates

**Gate one, program satisfies specification (`P ⊨ S`), discharged per institution.**
Gate one asks for the evidence the project chose for each obligation, and every obligation leaves it as proved, as tested, or as a finding.

- **Proved**, as `preferences-validation-assurance` defines it; in practice a theorem about the program itself.
  For Dafny that is `dafny verify`, and for Verus `verus`.
  For a program written in Lean it is `lake build` with `#print axioms` on each claimed theorem, because the build alone passes with `sorry`.
  For Rust it is the Charon-and-Aeneas lift with a theorem over the lifted model, whose axioms are read in the same way.
  In any language, a search that covered every input of the code counts as proved as well.
- A theorem about a hand-written Lean model of a program in another language is a result about the design, and it leaves the obligation open.
- **Tested** is the default for a Rust implementation: differential and property tests that compare it with the executable Lean specification.
  An obligation counts as tested only if the comparison was shown able to fail, by a planted fault that it caught, and if the inputs it generated are stated, because the evidence reaches no further.
  If either is missing, the obligation is judged, which is a finding.
- Tested is never reported as proved, and a missing lift is a finding only where the project claims a proof or where the rule in `preferences-validation-assurance`, "How far to verify a promise", asks for one.
- A Lean specification that only type-checks is no evidence about the code and discharges nothing; it is kept for the design, as `spec-anchored-architecture` describes, and its absence is a finding of its own.
- Never verify a stale generated artifact: run every generation step before the verifier, every time, because otherwise the proofs are about code that no longer exists.

Gate one runs on every edit that touches a verified artifact, so by a milestone it has long been green, and gate three only confirms it.

**Gate two, specification satisfies intent (`S ⊨ intent`), by blind informalization.**
No checker can discharge this link: the specification type-checks and the theorem proves whether or not it says what was meant.
The link holds only together with what is assumed about the world, the `W` in `preferences-requirements-engineering`, "The two obligations".
The procedure is below.
It runs whenever the text of an obligation or of its intent changes, and only once gate one is green for that obligation.
Before then, a confirmed verdict speaks about the specification and must not be reported as evidence about the code.

**Gate three, the milestone audit.**
In a fresh context without the conversation that produced the work, re-run gate one, inventory the trust surface, fill in the claims status table, and draft the external wording.
It runs before a release, before an external claim, when a stage of the work is newly called verified, and whenever a promise in a design document has moved since the last audit.
It does not run in the edit-and-prove loop.

## Blind informalization, the reproducible procedure

1. Extract the formal obligation's text: the `requires`/`ensures` pair, the theorem statement or the contract clause.
2. Have a model translate it back to English without showing it the intent.
3. Only then compare the translation with the stated intent, and give exactly one of four verdicts.

| Verdict | Meaning |
|---|---|
| Confirmed | the back-translation matches the stated intent; record it as a vetted discharge |
| Disputed | the obligation says less, or something else, than the intent; say in which way |
| Gap | an intent statement exists with no formal obligation backing it |
| Unchecked | a backed obligation whose round trip never returned a verdict: a failure of the tool or the model, not a judgment |

- **The intent is the ground truth.** Resolve a disputed verdict by strengthening the formal specification toward the intent, never by softening the intent to match, because then both sides agree about the wrong thing.
- **A verdict stays valid** until the text of the obligation or of the intent changes; proof work alone does not invalidate it.
- **No pipeline gates on the exit code of this check.** A disputed or gap verdict is a finding for a person to look at, and it stands in the report, never in a return value.

## The trust-surface inventory

List every construct that weakens or bypasses the verification, each with its justification or a flag that it has none.
Search generated files too, although version control often ignores them and `rg` then skips them without `--no-ignore`, and check that the search read the files it is about.

| Institution | Look for |
|---|---|
| Lean | `sorry`, `axiom` and `native_decide`, which adds the compiler to what is trusted; `#print axioms` shows all three for a theorem. It does not show `opaque`, `implemented_by`, `extern` and `debug.skipKernelTC`, so search for them, nor promises stated as `def … : Prop`; see below |
| Rust | `unsafe` blocks, and every invariant the surrounding proof assumes instead of deriving. For a lift, also the table in `refinement-driven-development`, `references/check-translation-validation.md`, "The trust surface" |
| Dafny | `assume`, `{:axiom}`, `{:verify false}`, `{:extern}` with a contract, and declarations, loops and `forall` statements without a body. `dafny audit` lists these; it ends with status 0 even when it finds some |
| Verus | `assume`, `admit`, axioms, `external_body`, `external`, `external_fn_specification`, `assume_specification`, and the attributes whose names begin with `assume_`. `--no-cheating` rejects assumptions outside code marked `#[verus::trusted]`, but does not reject `external` |

One gap leaves no mark in any institution.
Where checking is opt-in, one annotated unit brings its file into the report, and every unmarked unit in it is skipped in silence.
The unmarked units belong to the trust surface: list them, and say what fraction of each file the report covers.

An empty inventory is a result to corroborate, not a clean bill: say what was searched, and how.

### Open statements in Lean

A promise that is not proved yet stands as a definition, `def ReplayLaw : Prop := …`, as `refinement-driven-development` asks in `references/lean-spec-patterns.md`.
Such a definition uses no axiom and raises no warning, so an inventory without it looks clean while promises are open.

1. Read the project's list of open statements, and report each entry as open. Tests may support it, and it is then tested, not proved. A Lean specification without such a list is a finding if step 2 turns up an open statement.
2. Find the statements that are not on the list. Save this as `OpenStatements.lean` beside the compiled specification, put the name of its root module in place of `Spec` in both places, and run it with `lake env lean OpenStatements.lean`:

```lean
import Lean
import Spec
open Lean Meta

run_meta do
  let env ← getEnv
  let mut statements := #[]
  let mut theorems := #[]
  for (name, info) in env.constants.map₁.toList do
    let some module := env.getModuleIdxFor? name | continue
    unless env.header.moduleNames[module]!.getRoot == `Spec do continue
    if info matches .thmInfo _ then theorems := theorems.push (name, info.type)
    if info matches .defnInfo _ then
      if ← forallTelescope info.type fun _ target => return target.isProp then
        statements := statements.push name
  for statement in statements do
    let mut proofs := #[]
    let mut conditional := #[]
    for (name, type) in theorems do
      let (concludes, assumes) ← forallTelescope type fun hypotheses conclusion => do
        let assumed ← hypotheses.anyM fun h => return (← inferType h).getUsedConstants.contains statement
        return (conclusion.getAppFn.isConstOf statement, assumed)
      if assumes then conditional := conditional.push name
      else if concludes then proofs := proofs.push name
    let state := if proofs.isEmpty then "NO THEOREM" else s!"stated by {proofs}"
    let note := if conditional.isEmpty then "" else s!"; assumed by {conditional}"
    logInfo m!"{statement}: {state}{note}"
```

3. Read every line that says `NO THEOREM`. Some are ordinary predicates, such as "n is even", and promise nothing; some are proved under another form, which you then name. Whatever remains is an open statement and belongs on the list.
4. Read every line that says `assumed by`. Such a theorem takes the statement as a hypothesis, so it holds only on that condition, and `#print axioms` does not show it. Report the condition with the theorem.
5. For a line that says `stated by`, `#print axioms` on that theorem still decides whether it is proved, because a theorem closed with `sorry` is listed as well.

The program sees only the modules that the root module imports, and only definitions: read the fields of structures by hand, because a law can stand there as a requirement on whoever builds the structure.

## The claims status table

Write one row for each claim stated outside the proof, in a design document's promise section, a README or a list of properties, and say whether the proof chain supports it.
Before marking a claim supported, ask:

- **Is the precondition satisfiable?** If no input can satisfy it, the claim is vacuously true and proves nothing. Show one input that does.
- **Is the postcondition non-vacuous?** Name a plausible wrong implementation that it rules out.
- **Is the pair co-vacuous?** If the claim and the formal specification come from the same guess, neither checks the other, and both can be wrong. Record their agreement as uncorroborated, not as confirmation, and have someone judge the pair who wrote neither.

A vacuous guarantee is reported as vacuous and never counted as evidence.
`bdd-gherkin-formulation` has the same rule for scenarios: the expected value comes from outside the code under test.

## Safe external wording, and the prohibition

Gate three delivers two statements together: a claim that can be quoted and is exactly true today, with its scope and assumptions, and an explicit list of what may not yet be claimed.
Draft the claim from what the claims status table supports, not from what the design document promised.
Word it by its evidence: "proved" only for a kernel- or verifier-checked result about the code, and "tested against the specification on generated cases" only for what gate one left as tested.
Everything else goes on the list of what may not be claimed.

**Never claim a guarantee end to end**, for any institution.
One bypass in the trust surface, one unverified backend or one gate-two gap breaks such a claim, however solid the rest is.
Name the part over which the guarantee was established instead.
State the boundary both in the design document's promise section and in a section that says what is not guaranteed, so that a reader who sees only one of them still sees the limit.

## Calibration

Every gate-two verdict is a model's judgment and not a proof, and the report says so.
A confirmed verdict narrows the gap between intent and specification without closing it, and a disputed one is a prompt to look, not evidence of a bug.
How much confidence the evidence buys, and when it has gone stale, is in `preferences-validation-assurance`; do not invent a scale here.

## Where the audit runs in the workflow

A workflow that plans each change against written specifications, as OpenSpec does, can run a light check at the verify step of every change.
That check asks whether every term in the change's behavioral requirements stands in the designation table, whether each requirement names what discharges it, and whether the specification speaks only of what the program and its surroundings share.
`preferences-requirements-engineering` has the rules for the first and the last of these.
The check records findings without blocking the change, and it does not replace gate three: a specification can pass it and still be unverified, or verified against the wrong intent.
Gate three covers everything accumulated so far, and does not replace the check on each change either.

Where a project keeps a table of what discharges each requirement, rebuild the whole table from the main specifications whenever a change is merged into them, and never patch single rows, because a patched table keeps stale ones.
The same holds for gate three's report: write it anew each time, never as an amendment to the last one.

## See also

- `preferences-requirements-engineering`: the WRSPM model, the two discharge obligations, the side conditions on shared vocabulary, and the designation table that this audit checks against.
- `refinement-driven-development`, for Lean and Rust: the three check tiers and how to choose between them, what a proof does not show, and the trust surface of a lift.
- `preferences-theoretical-foundations`: what an institution is, in `references/institution-theory.md`.
- `preferences-essential-complexity`: how to treat unfinished proofs and other marked debt.
- `preferences-validation-assurance`: how much evidence a promise needs, and the words for reporting it.
