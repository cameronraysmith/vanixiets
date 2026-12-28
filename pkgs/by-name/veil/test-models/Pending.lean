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
