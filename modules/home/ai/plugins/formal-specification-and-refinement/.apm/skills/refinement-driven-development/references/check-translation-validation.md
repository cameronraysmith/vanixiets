# How far to check, and what a proof shows

Read this when choosing between tests and a proof, when proving that lifted Rust agrees with its specification, or before calling anything proved.

## Choosing a tier

| Tier | What it gives | When |
|---|---|---|
| 1. Proof in Lean about the lifted Rust | The promise holds for every input that satisfies the theorem's hypotheses | The promise passes the rule in `preferences-validation-assurance`, "How far to verify a promise", and the code is small, stable and inside the subset that lifts |
| 2. Running the specification and the Rust on the same cases | Agreement on the cases that ran | Always; most obligations stay here |
| 3. A model reads both sides and names likely differences | A hint where to look | Before the other two, or where neither is possible yet; it is never evidence |

A proof comes on top of tier 2 and does not replace it, because it leaves out the loader, the callers and everything else that was not lifted.
Staying at tier 2 is a normal end, reported as tested and not as proved.
An obligation nobody has shown is open: write it as a statement (`lean-spec-patterns.md`, "The decidability layer").

Where a lift exists, Plausible can also test the lifted model against the specification inside Lean, which shows cheaply whether a proof is worth trying.
The `plausible` tactic closes the goal the way `sorry` does when it finds no counterexample, so nothing it closes is proved.

## Equal, equivalent, or a refinement

Say which of these a theorem states:

- **The code computes the same function as the specification.** This is the usual aim.
- **The code refines the specification:** it always succeeds under the stated conditions, and its result is among those the specification permits.
  This is right where the specification leaves a choice open.

Equality by computation alone (`rfl`) is rare across a lift; expect to prove it by cases or by induction.

## A proof that code and specification agree

The specification is `Spec.lean` of `run-both-sides.md`, placed at `proofs/MyCrate/Spec.lean`, and the Rust is that page's `Account`, `Refusal` and `withdraw`, unchanged, in a crate `my_crate` without the loader.
Three small functions say how values of the model are read as values of the specification, and the theorem uses them:

```lean
import MyCrate.Code.Funs
import MyCrate.Spec
open Aeneas Aeneas.Std

def account (a : my_crate.Account) : Account :=
  ⟨if a.frozen then .frozen else .active, a.balance.val, a.limit.val⟩

def refusal : my_crate.Refusal → Refusal
  | .Frozen => .frozen | .OverLimit => .overLimit | .Insufficient => .insufficient

def outcome : core.result.Result U64 my_crate.Refusal → Except Refusal Nat
  | .Ok balance => .ok balance.val
  | .Err r => .error (refusal r)

theorem withdraw_agrees (a : my_crate.Account) (amount : U64) :
    my_crate.Account.withdraw a amount
      ⦃ r => outcome r = withdraw (account a) amount.val ⦄ := by
  unfold my_crate.Account.withdraw withdraw
  split
  · simp_all [account, outcome, refusal]
  · split
    · simp_all [account, outcome, refusal]
    · step as ⟨o, ho⟩
      split at ho
      all_goals simp_all [account, outcome, refusal, core.option.Option.ok_or]
      grind

/-- info: 'withdraw_agrees' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in #print axioms withdraw_agrees
```

With `>=` in place of `>` at the limit in the lifted code, the proof fails and shows the case.
The functions that read the values are part of the claim: one that maps two refusals to the same value would hide a difference between them.

## What such a proof shows

For every account and amount that fit the Rust types, the lifted `withdraw` returns without a panic or an overflow, and with the specification's result.

It does not show:

- **That the specification is the right one,** or that the theorem says what was meant.
  Restate the theorem in prose from the formal statement alone and compare it with the promise; `satisfaction-argument-audit` has the procedure.
- **Anything outside the hypotheses.**
  Hypotheses that contradict each other prove everything, without an axiom and without a warning.
  Give one concrete input that satisfies them, and check that callers establish them.
- **Anything about code that was not lifted:** the loader and its limit of 500, the callers, concurrency, unsafe and foreign code, and functions without a theorem.
- **That the model is the program.**
  The translation by Charon and Aeneas, the library's models of Rust's standard library and your own models of external items are trusted, not proved.
  Aeneas has published proofs about its method, not about this implementation; Charon does not cover all of Rust, and its documentation lists a known unsoundness.
  The lift also covers one set of features and one target, not every build.
- **Running time, memory use, or that secrets do not leak through timing.**

## The trust surface

A build that succeeds is not a proof: it passes with an `axiom`, and with only a warning with `sorry`.
Before calling a theorem proved, go through every line of this table.

| What weakens the claim | How it shows |
|---|---|
| `sorry`, also from `plausible` | `sorryAx` in `#print axioms` |
| `axiom`, written by hand or by Aeneas for an item without a model | Its name in `#print axioms`, and the search below |
| `native_decide` | An axiom whose name contains `native_decide`; it trusts the whole Lean compiler |
| Hand-written models in `*External.lean` | Nowhere; list each with the reason it matches the Rust |
| Items skipped with `--opaque`, `--exclude` or `--start-from`, with an `opaque` or `exclude` attribute in the Rust (such as `#[charon::opaque]` or `#[verify::opaque]`), or dropped after an error | An opaque item is an `axiom`; an excluded one is simply absent. Compare the list of lifted functions with the list of functions the promise is about, and search the Rust for these attributes |
| Lean's `opaque`, which hides a body | Nowhere in `#print axioms`; the search below |
| `implemented_by` and `extern`, which run other code than the definition the proof is about | Nowhere in `#print axioms`; the search below. A comparison that ran such a function tested the other code |
| `debug.skipKernelTC`, which skips the kernel's check | Nowhere in `#print axioms`: it even let a false theorem through. The search below, and `leanchecker` |
| Lifted functions without a theorem | Nowhere; list them as not proved |
| Statements not yet proved, `def … : Prop` | The project's list of open statements |
| `unsafe` and `static mut` in the lifted Rust | `rg` over the Rust; see `lift-charon-aeneas.md` |

Search all Lean files of the project, those that version control ignores included, because the generated files are usually among them:

```sh
rg -n -w --no-ignore -g '*.lean' -g '!*_Template.lean' \
  -e axiom -e sorry -e opaque -e implemented_by -e extern -e skipKernelTC proofs
```

Lift first, and see with `rg --files --no-ignore proofs` that the generated files are there: a search that read nothing also finds nothing.
The templates are left out because they consist of axioms; their copies are searched.
Justify every hit, or remove it.
The search does not read the Aeneas library, whose own hidden bodies and axioms belong to what is trusted.

Accept only `propext`, `Classical.choice` and `Quot.sound` in `#print axioms`, and pin the answer with `#guard_msgs` as above, so that the build fails when it changes.
Who or what wrote a proof does not matter, because Lean's kernel checks it; who wrote the statement, the hypotheses and the models does.
So let a model write proofs freely, and read every change it makes to the other three.
Lean code can also tamper with what the kernel is given, so for proofs from a source you do not trust, run `lake env leanchecker <module>`, which checks the compiled file again.

## When a proof fails

An open goal names a case in which code and specification may differ.
Try to build the input from it and run both sides on it.
If they differ, decide which side is wrong as the skill's opening says; if they agree, a lemma or a hypothesis is missing.
Do not weaken the theorem to close the goal without going back to the promise.
