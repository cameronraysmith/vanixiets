module

public import Veil

set_option veil.deferVCGeneration true

/-! # What a release may cut off on the build host

Describes: `fleet-converge-gate` on the host of nixbot, as design D5 of the OpenSpec change
converge-fleet-to-main-by-pull has it under "What a release may cut off on the build host".
"Step" is a nixbot effect, such as a publication, and "late" says that the ten minutes since the
release's first refusal are over.
Bounds: `maxRel` releases one after the other, at most `maxCuts` restarts of the host, one build
that is followed to its verdict, and any number of other builds and of steps.
The runs stand in `gate-runs.lean`.
Leaves out: comin, the locks, holds and deploys by hand, which `Deployment.lean` has; a gate that
gets no answer; a build that never ends.
Assumes: a reading and its decision are one step, because what begins after a page of nixbot was
written begins in the gap either way; nixbot takes up a cut-off build at its start, and a
finished build whose steps are not recorded, because it records them and marks them as begun in one
transaction; but never a cut-off step. To refuse more takes orders away from `Deployment.lean` and
adds none, so what it says can never happen stays true.
-/

veil module Gate

enum gate = {none_, waits, accepted, watched, returns}
enum mark = {before, running, cut, verdict}
enum variant = {rule,
  noLimit,        -- a build holds a release for as long as one runs
  clockAnew,      -- a refusal because of a step begins the ten minutes anew
  ignoresSteps,   -- after ten minutes a step is no reason to wait either
  noRecovery,     -- nixbot does not take up what was cut off
  returnAsks,     -- the watcher waits for a step before it switches back (so does ignoresSteps)
  claimsFirst,    -- nixbot marks a build's steps as begun before it has found them, as upstream does
  owedSeen}       -- the same, but the gate waits for steps that are not recorded yet

immutable individual design : variant
immutable individual needs : Bool       -- the release restarts something that a build needs
immutable individual maxRel : Nat
immutable individual maxCuts : Nat
immutable individual withIdle : Bool

individual g : gate
individual releases : Nat
individual clock : Bool                 -- the ten minutes of this release run
individual late : Bool                  -- and are over
individual owed : Bool                  -- a finished build has steps to run, and none is recorded yet
individual step : Bool                  -- a step of nixbot runs or waits
individual old : Bool                   -- it was there when the gate accepted
individual m : mark
individual others : Bool                -- another build runs
individual cuts : Nat
individual lostOld : Bool
individual lostInGap : Bool
individual lostByReturn : Bool
individual lostUnsaid : Bool            -- owed steps were cut off: they never run and none is marked failed

#gen_state

after_init {
  g := none_
  releases := 0
  clock := false
  late := false
  owed := false
  step := false
  old := false
  m := before
  others := false
  cuts := 0
  lostOld := false
  lostInGap := false
  lostByReturn := false
  lostUnsaid := false
}

action ReleaseComes {
  require (g = none_ ∨ g = waits) ∧ releases < maxRel
  releases := releases + 1
  g := waits
  clock := false
  late := false
}

/- ## nixbot -/
-- Between the end of a build and the record of its steps nixbot evaluates which steps there are.
action BuildOwesSteps {
  require step = false ∧ owed = false
  owed := true
}
action StepBegins {
  require owed = true
  owed := false
  step := true
  old := false
}
action StepEnds { require step = true
                  step := false }
action OthersBegin { require others = false
                     others := true }
action OthersEnd { require others = true
                   others := false }
action MarkBegins { require m = before
                    m := running }
action MarkEnds { require m = running
                  m := verdict }
action Recovers { require m = cut ∧ design ≠ noRecovery
                  m := running }

/- ## The gate -/
action TenMinutes { require clock = true ∧ late = false
                    late := true }

action ReadsStep {
  require g = waits ∧ (step = true ∨ (design = owedSeen ∧ owed = true))
  if design = ignoresSteps ∧ late = true then
    g := accepted
    old := true
  else
    if design = clockAnew then
      clock := false
      late := false
    else
      clock := true
}

action ReadsNoStep {
  require g = waits ∧ step = false ∧ (design = owedSeen → owed = false)
  if needs = false ∨ (m ≠ running ∧ others = false) ∨ (late = true ∧ design ≠ noLimit) then
    g := accepted
  else
    clock := true
}

/- ## The switch and the way back -/
action Switches {
  require g = accepted
  g := watched
  if needs = true then
    if step = true then
      if old = true then
        lostOld := true
      else
        lostInGap := true
    if owed = true ∧ (design = claimsFirst ∨ design = owedSeen) then
      lostUnsaid := true
      owed := false
    step := false
    others := false
    m := if m = running then cut else m
}

action Healthy { require g = watched
                 g := none_ }
action Unhealthy { require g = watched
                   g := returns }

action SwitchesBack {
  require g = returns ∧ (design = returnAsks ∨ design = ignoresSteps → step = false)
  g := none_
  if needs = true then
    if step = true then
      lostByReturn := true
    if owed = true ∧ (design = claimsFirst ∨ design = owedSeen) then
      lostUnsaid := true
      owed := false
    step := false
    others := false
    m := if m = running then cut else m
}

-- The host itself: every program begins again, and the gate's file keeps the clock.
action HostRestarts {
  require cuts < maxCuts
  cuts := cuts + 1
  if owed = true ∧ (design = claimsFirst ∨ design = owedSeen) then
    lostUnsaid := true
    owed := false
  step := false
  others := false
  m := if m = running then cut else m
  g := if g = accepted then waits else if g = watched ∨ g = returns then none_ else g
}

action Idles {
  require withIdle = true
}

termination [nothingLeft] g = none_

-- A release cuts off only a step that began after it was accepted.
safety [KnownStepIsSafe] lostOld = false
-- No step vanishes unsaid: a build that was cut off before its steps were recorded is taken up again.
safety [OwedStepIsKept] lostUnsaid = false
-- The way back cuts off no step. This breaks and is accepted, because a server that may be
-- broken does not wait to go back.
safety [ReturnIsSafe] lostByReturn = false
-- A release is accepted in the end, whatever is built.
temporal [Accepted]
  𝒮ℱ ReadsNoStep ∧ 𝒲ℱ ReadsStep ∧ 𝒲ℱ StepEnds ∧ 𝒲ℱ TenMinutes ∧ 𝒲ℱ Switches ∧ 𝒲ℱ Healthy ∧ 𝒲ℱ SwitchesBack →
    □ (⌜ g = waits ⌝ → ◇ ⌜ g ≠ waits ⌝)
-- This breaks, and shows what `Accepted` rests on: some reading of the gate finds no step.
temporal [AcceptedWithoutLuck]
  𝒲ℱ ReadsNoStep ∧ 𝒲ℱ ReadsStep ∧ 𝒲ℱ StepEnds ∧ 𝒲ℱ TenMinutes ∧ 𝒲ℱ Switches ∧ 𝒲ℱ Healthy ∧ 𝒲ℱ SwitchesBack →
    □ (⌜ g = waits ⌝ → ◇ ⌜ g ≠ waits ⌝)
-- The steps that a finished build owes are recorded in the end, and so they run or are marked failed.
temporal [OwedBecomesStep]
  𝒲ℱ StepBegins →
    □ (⌜ owed = true ⌝ → ◇ ⌜ step = true ⌝)
-- A build that has begun gets its verdict, however many releases follow.
temporal [Verdict]
  𝒲ℱ MarkEnds ∧ 𝒲ℱ Recovers →
    □ (⌜ m = running ⌝ → ◇ ⌜ m = verdict ⌝)

#gen_spec
