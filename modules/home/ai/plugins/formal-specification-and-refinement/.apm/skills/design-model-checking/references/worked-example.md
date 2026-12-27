# Worked example: write "pending", act, write "done"

A program handles one request, such as a payment.
It writes "pending" to its store, sends the request to a receiver, and writes "done".
It may crash between any two steps, it is started again after a crash, and it may be started twice at once.

Four requirements:

- **R1:** the request is never carried out twice.
- **R2:** a request recorded as done has been carried out.
- **R3:** at some time the request is recorded as done.
- **R4:** a request recorded as done is never recorded as pending again.

The first design says: at the start, read the record; unless it says "done", write "pending", send, and write "done".
A record that says "pending" is therefore tried again.

## The model

One file holds the first design, the three remedies, three planted faults and all runs; `design` picks one of the variants at each run, and the third planted fault is the formula `FinishesUnaided`.
Save it as `Pending.lean`.

```lean
module

public import Veil

/-! # One request: record it as pending, send it to a receiver, record it as done

Describes: the design "handling one request"; no code yet.
Bounds: one request, the processes of the type `proc`, at most `maxCrash` crashes.
Leaves out: a store that fails or answers unclearly, a request that is lost on the way or
arrives late, and a receiver that forgets a key it has seen.
Assumes: each action below is indivisible, and a crashed process starts again.
-/

veil module Pending

type proc
enum record = {absent, pending, done}
enum step = {read, write, send, finish, ended, down}
-- the first design, its three remedies, and two planted faults
enum variant = {retry, claim, key, guarded, doneFirst, noRestart}

immutable individual design : variant
immutable individual maxCrash : Nat
immutable individual withIdle : Bool   -- true for `#temporal_check`, false for `#model_check`

individual entry : record        -- the stored record; survives a crash
individual effects : Nat       -- how often the receiver has carried the request out
individual crashes : Nat       -- crashes so far
function pc : proc → step      -- the next step of each process; lost in a crash

#gen_state

after_init {
  entry := absent
  effects := 0
  crashes := 0
  pc P := read
}

-- Every design but `claim` reads first and writes in a later step, so a slow process may
-- write on the strength of an old reading.
action Read (p : proc) {
  require pc p = read ∧ design ≠ claim
  pc p := if entry = done then ended else write
}

-- `guarded`: writing "pending" and seeing that the record is not "done" are one step.
action Write (p : proc) {
  require pc p = write
  if design = guarded ∧ entry = done then
    pc p := ended
  else
    entry := pending
    pc p := if design = doneFirst then finish else send
}

-- `claim`: create the record in one step; whoever finds one stops.
action Claim (p : proc) {
  require pc p = read ∧ design = claim
  if entry = absent then
    entry := pending
    pc p := send
  else
    pc p := ended
}

-- `key` and `guarded`: the request carries its own key, and the receiver ignores a key it
-- has already carried out.
action Send (p : proc) {
  require pc p = send
  if ¬ ((design = key ∨ design = guarded) ∧ effects > 0) then
    effects := effects + 1
  pc p := if design = doneFirst then ended else finish
}

action Finish (p : proc) {
  require pc p = finish
  entry := done
  pc p := if design = doneFirst then send else ended
}

action Crash (p : proc) {
  require crashes < maxCrash ∧ pc p ≠ ended ∧ pc p ≠ down
  crashes := crashes + 1
  pc p := down
}

action Restart (p : proc) {
  require pc p = down ∧ design ≠ noRestart
  pc p := read
}

/- Nothing happens for a while. `#temporal_check` follows only runs that go on while any step is
   possible, so without this step a promise could rest on a step that nobody promised to take.
   `#model_check` runs without it, because with it no state would be a deadlock. -/
action Idles {
  require withIdle = true
}

-- Any other state without a next step is reported as a deadlock.
termination [allEnded] ∀ p, pc p = ended

-- Requirement R1: the request is never carried out twice.
safety [AtMostOnce] effects ≤ 1
-- Requirement R2: a request recorded as done has been carried out.
safety [DoneMeansSent] entry = done → effects ≥ 1

-- Requirement R3: at some time the request is recorded as done. A process that can take a
-- step takes one eventually; a crash need not happen.
temporal [Finishes]
  (∀ p, 𝒲ℱ (Read p)) ∧ (∀ p, 𝒲ℱ (Write p)) ∧ (∀ p, 𝒲ℱ (Claim p)) ∧ (∀ p, 𝒲ℱ (Send p)) ∧
  (∀ p, 𝒲ℱ (Finish p)) ∧ (∀ p, 𝒲ℱ (Restart p)) →
    ◇ ⌜ entry = done ⌝
-- Requirement R4: a request recorded as done is never recorded as pending again.
temporal [DoneIsFinal] □ (⌜ entry = done ⌝ → ◯ ⌜ entry = done ⌝)
-- No promise: the first formula for R3 and R4, kept because it misses R4.
temporal [SettlesDone]
  (∀ p, 𝒲ℱ (Read p)) ∧ (∀ p, 𝒲ℱ (Write p)) ∧ (∀ p, 𝒲ℱ (Claim p)) ∧ (∀ p, 𝒲ℱ (Send p)) ∧
  (∀ p, 𝒲ℱ (Finish p)) ∧ (∀ p, 𝒲ℱ (Restart p)) →
    ◇ □ ⌜ entry = done ⌝
-- No promise: `Finishes` without the condition that a crashed process starts again. Only a run that
-- may stand still shows that the condition is missing.
temporal [FinishesUnaided]
  (∀ p, 𝒲ℱ (Read p)) ∧ (∀ p, 𝒲ℱ (Write p)) ∧ (∀ p, 𝒲ℱ (Claim p)) ∧ (∀ p, 𝒲ℱ (Send p)) ∧
  (∀ p, 𝒲ℱ (Finish p)) →
    ◇ ⌜ entry = done ⌝

#gen_spec

/-! ## The runs

A run that finds something else than what is written above it is an error, so building this
file is the check. -/

-- The first design: a crash alone breaks it, and two processes alone.

/-- error: ❌ Violation: safety_failure (violates: AtMostOnce) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { proc := Fin 1 } { design := retry, maxCrash := 2, withIdle := false }

/-- error: ❌ Violation: safety_failure (violates: AtMostOnce) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { proc := Fin 2 } { design := retry, maxCrash := 0, withIdle := false }

-- The violation needs six steps, so a search that stops after five misses it.

/-- info: ✅ No violation (explored 25 states) -/ -- to depth 5
#guard_msgs in
#model_check interpreted { proc := Fin 2 } { design := retry, maxCrash := 0, withIdle := false } (maxDepth := 5)

-- The first remedy keeps R1 and R2 and breaks R3.

/-- info: ✅ No violation (explored 87 states) -/
#guard_msgs in
#model_check interpreted { proc := Fin 2 } { design := claim, maxCrash := 2, withIdle := false }

/-- error: ❌ Violation: liveness_failure (violates: Finishes) -/
#guard_msgs (error, substring := true) in
#temporal_check [Finishes] interpreted { proc := Fin 2 } { design := claim, maxCrash := 2, withIdle := true }

-- The second remedy breaks R4, which the formula written first does not see.

/-- info: ✅ No violation (explored 168 states) -/
#guard_msgs in
#model_check interpreted { proc := Fin 2 } { design := key, maxCrash := 2, withIdle := false }

/-- info: ✅ No liveness violation (checked 1 properties, explored 168 product states) -/
#guard_msgs in
#temporal_check [SettlesDone] interpreted { proc := Fin 2 } { design := key, maxCrash := 2, withIdle := true }

/-- error: ❌ Violation: liveness_failure (violates: DoneIsFinal) -/
#guard_msgs (error, substring := true) in
#temporal_check [DoneIsFinal] interpreted { proc := Fin 2 } { design := key, maxCrash := 0, withIdle := true }

-- The third remedy keeps all four.

/-- info: ✅ No violation (explored 144 states) -/
#guard_msgs in
#model_check interpreted { proc := Fin 2 } { design := guarded, maxCrash := 2, withIdle := false }

/-- info: ✅ No liveness violation (checked 1 properties, explored 141 product states) -/
#guard_msgs in
#temporal_check [Finishes] interpreted { proc := Fin 2 } { design := guarded, maxCrash := 2, withIdle := true }

/-- info: ✅ No liveness violation (checked 1 properties, explored 175 product states) -/
#guard_msgs in
#temporal_check [DoneIsFinal] interpreted { proc := Fin 2 } { design := guarded, maxCrash := 2, withIdle := true }

/-- info: ✅ No violation (explored 703 states) -/
#guard_msgs in
#model_check interpreted { proc := Fin 3 } { design := guarded, maxCrash := 2, withIdle := false }

/-- info: ✅ No liveness violation (checked 1 properties, explored 658 product states) -/
#guard_msgs in
#temporal_check [Finishes] interpreted { proc := Fin 3 } { design := guarded, maxCrash := 2, withIdle := true }

/-- info: ✅ No liveness violation (checked 1 properties, explored 943 product states) -/
#guard_msgs in
#temporal_check [DoneIsFinal] interpreted { proc := Fin 3 } { design := guarded, maxCrash := 2, withIdle := true }

/-- info: ✅ No violation (explored 205 states) -/
#guard_msgs in
#model_check interpreted { proc := Fin 2 } { design := guarded, maxCrash := 3, withIdle := false }

/-- info: ✅ No liveness violation (checked 1 properties, explored 201 product states) -/
#guard_msgs in
#temporal_check [Finishes] interpreted { proc := Fin 2 } { design := guarded, maxCrash := 3, withIdle := true }

/-- info: ✅ No liveness violation (checked 1 properties, explored 247 product states) -/
#guard_msgs in
#temporal_check [DoneIsFinal] interpreted { proc := Fin 2 } { design := guarded, maxCrash := 3, withIdle := true }

-- The planted fault for R2.

/-- error: ❌ Violation: safety_failure (violates: DoneMeansSent) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { proc := Fin 2 } { design := doneFirst, maxCrash := 2, withIdle := false }

-- The planted fault that only a run standing still finds.

/-- error: ❌ Violation: liveness_failure (violates: FinishesUnaided) -/
#guard_msgs (error, substring := true) in
#temporal_check [FinishesUnaided] interpreted { proc := Fin 1 } { design := guarded, maxCrash := 1, withIdle := true }

-- The planted fault for the end of a run: a crashed process never starts again.

/-- error: ❌ Violation: deadlock -/
#guard_msgs (error, substring := true) in
#model_check interpreted { proc := Fin 1 } { design := noRestart, maxCrash := 1, withIdle := false }

end Pending
```

Two small files stand beside it.
`lean-toolchain` has the one line `leanprover/lean4:v4.36.0`, and this is `lakefile.toml`:

```toml
name = "pending"
defaultTargets = ["Pending"]

[[require]]
name = "veil"
git = "https://github.com/verse-lab/veil"
rev = "v4.36.0"

[[lean_lib]]
name = "Pending"
```

Then `lake build` in that directory is the whole check; `SKILL.md`, "What a project needs", says what must be there before the first build.
The same file is the test model of the package `veil` in the repository that holds this skill (`pkgs/by-name/veil/test-models/Pending.lean`), where `veil.checkModel` runs it as a check.

The design that is to hold is checked for every promise: one `#model_check` for the two `safety` promises, and one `#temporal_check` for each `temporal` promise.
A run that must pass stands under `#guard_msgs in`, and one that is meant to fail under `#guard_msgs (error, substring := true) in`, with the promise it must break in the message above it.
The run to depth 5 says so at the end of its comment: it stops one step before the fault of the first design and finds nothing, which shows why a bounded search is reported as bounded.
For other bounds, change `Fin 2`, for instance to `Fin 1`, or `maxCrash`, and what the run must find.

The step `Idles` changes nothing and is possible in every state when the constant `withIdle` is true.
`#temporal_check` follows only runs that go on while any step is possible, so without `Idles` a promise about the end can rest on a step for which no fairness condition was written.
Every `#temporal_check` in the file therefore has `withIdle := true`.
Every `#model_check` has `withIdle := false`, because with the step no state is without a next step and no deadlock would be reported.
`FinishesUnaided` is the planted fault that only the step finds: it is `Finishes` without the condition that a crashed process starts again, so it is no promise.
With one process and one crash, by the model, the crashed process has one possible step, `Restart`, so with `Idles` off every run that `#temporal_check` follows takes it.
With `Idles` the process may stay down for ever, and the run of `FinishesUnaided` at these bounds reports "❌ Violation: liveness_failure (violates: FinishesUnaided)".

## The results

Run with Veil at its tag `v4.36.0` on Lean 4.36.0.
The number of distinct states comes from `#model_check`, and the table gives it where that search went to its end.
Two rows, `retry` with two processes and two crashes and `key` with `DoneIsFinal` at the same bounds, were run besides those in the file, which has the smaller bounds that already show the fault.

| Design | Processes, crashes | Verdict | Distinct states |
|---|---|---|---|
| `retry`, the first design | 2, 2 | `AtMostOnce` is broken | stopped at the fault |
| `retry` | 1, 2 | `AtMostOnce` is broken | stopped at the fault |
| `retry` | 2, 0 | `AtMostOnce` is broken | stopped at the fault |
| `retry`, searched to depth 5 only | 2, 0 | no violation within five steps; the fault needs six | 25, to depth 5 |
| `claim`, the first remedy | 2, 2 | `Finishes` is broken | 87 |
| `key`, the second remedy, with `AtMostOnce`, `DoneMeansSent` and `SettlesDone` | 2, 2 | all three hold | 168 |
| `key` | 2, 2 | `DoneIsFinal` is broken | not printed |
| `key` | 2, 0 | `DoneIsFinal` is broken | not printed |
| `guarded`, the third remedy | 2, 2 | all promises hold | 144 |
| `guarded` | 3, 2 | all promises hold | 703 |
| `guarded` | 2, 3 | all promises hold | 205 |
| `doneFirst`, a planted fault | 2, 2 | `DoneMeansSent` is broken | stopped at the fault |
| `guarded`, with `FinishesUnaided`, a planted fault | 1, 1 | `FinishesUnaided` is broken | no `#model_check` at these bounds |
| `noRestart`, a planted fault | 1, 1 | deadlock | stopped at the fault |

Four deliberate errors show that the check itself can fail.
With 145 in place of 144 as the expected number of states, or 0 in place of 141 as the expected number of product states, `lake build` ends with status 1 and "Docstring on `#guard_msgs` does not match generated message".
With the rule of `guarded` damaged, so that a process stops when there is no record and no longer when the record is "done", it ends with status 1 and names `Finishes` as broken at all three bounds.
With the `termination` clause taken away, the run of `noRestart` reports "✅ No violation (explored 8 states)" in place of the deadlock, and the build ends with status 1.
With `withIdle := false` in the run of `FinishesUnaided`, that run reports "✅ No liveness violation (checked 1 properties, explored 18 product states)" in place of the violation, and the build ends with status 1.

**The first design fails.**
With two processes and two crashes, Veil prints seven states; these are the last four:

```text
❌ Violation: safety_failure (violates: AtMostOnce)
  State 3 (via Send(p=0)):
    entry = pending
    effects = 1
    crashes = 0
    pc = {0 ↦ finish, 1 ↦ read}
  State 4 (via Read(p=1)):
    entry = pending
    effects = 1
    crashes = 0
    pc = {0 ↦ finish, 1 ↦ write}
  State 5 (via Write(p=1)):
    entry = pending
    effects = 1
    crashes = 0
    pc = {0 ↦ finish, 1 ↦ send}
  State 6 (via Send(p=1)):
    entry = pending
    effects = 2
    crashes = 0
    pc = {0 ↦ finish, 1 ↦ finish}
```

In the design's words: the second process finds the "pending" of the first, which is still at work, takes it for a crashed attempt and sends as well.
No crash is needed.
The run with one process fails too: the program sends the request and crashes before it writes "done"; it starts again, finds "pending", and sends once more.
"Pending" cannot tell "not yet sent" from "sent, but not yet recorded".
The run with one process shows that a lock between processes would not be enough.

**The first remedy fails as well.**
In `claim`, a process creates the record in one step, and whoever finds a record stops.
Now `AtMostOnce` holds, but `Finishes` is broken: a process may create the record and crash before it sends, and every later start finds "pending" and stops.
The request is never carried out.
Checked for the two `safety` promises alone, this remedy passes, so the fault shows only because one promise says that something happens in the end.

**The second remedy seemed to hold.**
In `key`, every attempt carries the same key, which belongs to the request and not to the attempt, and the receiver carries out each key once.
Trying again then carries nothing out twice, so the design may keep doing it.

At first R3 and R4 were one sentence, "the request ends recorded as done, and stays so", with the formula `◇ □ ⌜ entry = done ⌝`, which is `SettlesDone` in the model.
`key` passed it.
But the formula says only that from some moment on the record is always "done", and it allows the record to go from "done" back to "pending" before that moment.
The sentence was meant to forbid this.
Split into two promises, each with a formula that says the same as its sentence, the design fails `DoneIsFinal`.
Veil prints a beginning of nine states and a loop, and does not name the steps; these are two states of the beginning:

```text
❌ Violation: liveness_failure (violates: DoneIsFinal)
  Stem:
    State 5:
      crashes = 0
      effects = 1
      entry = done
      pc = {0 ↦ ended, 1 ↦ write}
    State 6:
      crashes = 0
      effects = 1
      entry = pending
      pc = {0 ↦ ended, 1 ↦ send}
```

The next step of process 1 goes from `write` to `send`, so the step between them is its `Write`.

In the design's words: the second process read the record before the first one finished, was slow, and now writes "pending" over "done".
No crash is needed.

**The third remedy holds.**
`guarded` keeps the key and writes "pending" only if the record is not "done", checking and writing in one indivisible step, such as one conditional update in the database.
A slow process then finds "done" and stops.

## What the pass says

"R1 to R4 are checked in the design only, for one request, with three processes and two crashes and with two processes and three crashes, if a crashed process starts again and the receiver ignores a key it has already carried out."

Two bounds stay as they are, to keep the example short.
There is one request, because requests here share nothing; where they share a record or a limit, raise that bound too.
Sending and arriving are one step; a model that is to decide something about this design makes them two, so that a request can arrive after its sender has crashed.

Every promise has a variant that breaks it: `retry` for `AtMostOnce`, `doneFirst` for `DoneMeansSent`, `claim` for `Finishes`, `key` for `DoneIsFinal`.

If the receiver does not honour the key, a crash after the send leads to a second one, as in `retry`.
So the assumption goes into the design, with the time for which the receiver remembers a key: a slow process may send after that time.

In the code, three tests follow:

- Kill the program after the send and before "done", start it again, and count what the receiver carried out.
- Hold one process after its reading until the other has finished, then let it go on, and see that the record stays "done".
- Send the same key twice to the real receiver.
