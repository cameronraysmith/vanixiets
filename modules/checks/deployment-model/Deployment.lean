module

public import Veil

-- The runs need no definitions for proofs, and without them the file is read twice as fast.
set_option veil.deferVCGeneration true

/-! # One server: comin and its gate, the watcher, a push, a deploy by hand

Describes: `fleet-converge-gate`, `fleet-converge-health`, `fleet-deploy-watch`,
`fleet-deploy-request`, `clan-update-ask`, `comin-idle-wait` and `deploy-record-append`, and
comin at the revision the lock file names. The deploy by hand is clan's `machines update`.
Bounds: one server, two releases, one push, one deploy by hand, at most one restart of the
server and one stop of comin.
The runs stand in lists beside this file: `runs.lean`, `large-runs.lean` and `all-troubles.lean`.
Leaves out: a second push, a repair by hand, a switch that fails, the restart of comin
after its unit changed, `comin suspend`, a power cut that loses files, a clock.
Assumes: comin does not stand still for minutes between taking a release off its queue and
showing it as deploying, so an unused watcher is ended only when comin has nothing; a
switch changes the running system before the 7,200 s of its watcher are over; a person
releases the hold of a deploy by hand only when that deploy has ended; and a comin
that is down reads idle, so stopping and starting it is one step.
-/

veil module Deployment

/- s0: the confirmed system at the start; r1, r2: releases for comin;
   d1: the system of the push; h1: the system of the deploy by hand. -/
enum sys = {s0, r1, r2, d1, h1}
enum who = {nobody, byGate, byPush}
enum gpc = {gIdle, gJudged, gArmed, gWait, gFin, gFinP, gFinB}
enum cpc = {cIdle, cTaken, cQueued, cCleared, cStart, cLinked, cActive, cPassed, cConf, cProf, cBoot}
enum wpc = {wOff, wChange, wVerdict, wLine, wProf, wBack, wSwitch}
enum ver = {vNone, vConf, vRej, vEnd}
enum dpc = {dIdle, dAppended, dHeld, dNoWatch, dReady, dArmed, dAct, dLinked, dActd, dConfd, dHealthy, dProf, dEnd, dDead}
enum hpc = {hIdle, hHeld, hAppended, hNoWatch, hReady, hChecked, hProf, hBooting, hBooted, hAct, hLinked, hRel, hEnd}
/- A rule that is taken away, to see that its promise breaks. -/
enum removed = {noRule,
  startUpAtArm,      -- the watcher notes one system at the arm, not two
  ownWatcher,        -- a push activates only while its own watcher runs
  pushTurn,          -- a push gives way to an older hold
  handTurn,          -- a deploy by hand gives way to an older hold
  everyHold,         -- the gate looks at every active hold, not at the newest one
  timerLock,         -- the timer's run holds the record's lock from first reading to last write
  newestHold,        -- a push sets the start-up system only under the newest hold
  holdStillActive,   -- a deploy goes on only while its own hold is active
  gateRejected,      -- the gate refuses a rejected release
  cominLast,         -- comin skips the release it deployed last
  bothAgain,         -- the last two together
  returnLock,        -- a return waits for the switch lock
  namedRelease,      -- the gate's acceptance names the release it judged
  longHold,          -- the hold of a deploy by hand outlasts the deploy
  handSeesSwitch,    -- a deploy by hand waits until no switch runs
  untilReleased,     -- a push gives way to a deploy by hand until its hold is released
  refusalCounts,     -- a refused confirmation ends the health check
  noLineAfterRefusal} -- and leaves no converged line

immutable individual gone : removed
-- What the surroundings may do in this run
immutable individual withIdle : Bool        -- true for `#temporal_check`, false for `#model_check`
immutable individual withPush : Bool
immutable individual withHand : Bool
immutable individual withRestart : Bool
immutable individual withStop : Bool
immutable individual withDeath : Bool       -- the deployer may die at any step
immutable individual withPerson : Bool      -- a person releases holds, as far as the rules allow it
immutable individual withHang : Bool        -- a switch may outlast the time the return waits for it

-- The server
individual running : sys
individual profile : sys                   -- the start-up system as programs read it
individual startup : sys                   -- the start-up system a restart follows
individual mixed : Bool                    -- a switch began and none has completed since
relation healthy : sys → Bool
-- What the record says
relation passed : sys → Bool               -- the health check passed and the confirmation was accepted
relation rejected : sys → Bool
relation converged : sys → Bool
individual pushHold : Bool
individual pushDone : Bool                 -- an activation of its system follows the hold
individual handHold : Bool
individual handDone : Bool
individual pushNewest : Bool               -- which of the two holds was appended last
individual locked : Bool                   -- the record's lock, held over several steps
-- Programs
individual pend : sys                      -- the release that waits for a confirmation; s0 for none
individual g : gpc
individual gRel : sys
individual c : cpc
individual cRel : sys
individual cLast : sys
individual cDone : Bool                    -- comin says "done" of its last deployment
individual w : wpc
individual wBy : who
individual wId : sys
individual wOld : sys
individual wOldS : sys                     -- the start-up system at the arm
individual v : ver
individual d : dpc
individual h : hpc
-- Events a promise forbids
relation begun : sys → Bool
individual overlap : Bool
individual underHold : Bool
individual unwatched : Bool
individual unjudged : Bool
individual again : Bool
individual notReturned : Bool              -- reported by the watcher
individual restarted : Bool
individual cominStopped : Bool

#gen_state

after_init {
  running := s0
  profile := s0
  startup := s0
  mixed := false
  healthy S := *
  assume healthy s0 = true
  assume healthy h1 = true
  passed S := (S == s0)
  rejected S := false
  converged S := false
  pushHold := false
  pushDone := false
  handHold := false
  handDone := false
  pushNewest := false
  locked := false
  pend := r1
  g := gIdle
  gRel := s0
  c := cIdle
  cRel := s0
  cLast := s0
  cDone := false
  w := wOff
  wBy := nobody
  wId := s0
  wOld := s0
  wOldS := s0
  v := vNone
  d := dIdle
  h := hIdle
  begun S := false
  overlap := false
  underHold := false
  unwatched := false
  unjudged := false
  again := false
  notReturned := false
  restarted := false
  cominStopped := false
}

ghost relation cSwitches := c = cStart ∨ c = cLinked
ghost relation dSwitches := d = dAct ∨ d = dLinked
ghost relation hSwitches := h = hBooting ∨ h = hAct ∨ h = hLinked
ghost relation returning := w = wLine ∨ w = wProf ∨ w = wBack ∨ w = wSwitch
-- the switch lock is held
ghost relation switching := cSwitches ∨ dSwitches ∨ hSwitches ∨ w = wSwitch
ghost relation readsIdle := c = cIdle ∨ c = cTaken ∨ c = cCleared
ghost relation watcherOpen := (w = wChange ∨ w = wVerdict) ∧ v = vNone
ghost relation noHold :=
  if gone = everyHold then (if pushNewest = true then pushHold = false else handHold = false)
  else pushHold = false ∧ handHold = false
ghost relation isRel (S : sys) := S = r1 ∨ S = r2
ghost relation quiet :=
  g = gIdle ∧ c = cIdle ∧ w = wOff ∧ (d = dIdle ∨ d = dEnd ∨ d = dDead) ∧ (h = hIdle ∨ h = hEnd)

/- ## The gate -/

-- A newer release replaces the older one at any moment before comin takes one.
action NewerRelease {
  require pend = r1
  pend := r2
}

/- comin evaluates again after each poll and each start; it skips the release it deployed last,
   whatever became of it. -/
action ReleaseComesBack {
  require gone = cominLast ∨ gone = bothAgain
  require pend = s0 ∧ c = cIdle ∧ isRel cLast
  pend := cLast
}

action GateJudges {
  require g = gIdle ∧ locked = false
  require c = cIdle ∧ w = wOff ∧ ¬ switching
  require pend ≠ s0
  require (gone = gateRejected ∨ gone = bothAgain) ∨ rejected pend = false
  require converged pend = false
  require pend = r1 → cLast ≠ r2
  require noHold
  locked := true
  gRel := pend
  g := gJudged
}

-- It reads the waiting release again, notes the running and the start-up system, and arms.
action GateArms {
  require g = gJudged
  if pend = gRel then
    w := wChange
    wOld := running
    wOldS := if gone = startUpAtArm then running else profile
    wBy := byGate
    wId := gRel
    v := vNone
    g := gArmed
  else
    locked := false
    g := gIdle
}

-- Without the name comin takes the release that waits now, whichever that is.
action GateAccepts {
  require g = gArmed
  if gone ≠ namedRelease ∧ pend ≠ gRel then
    w := wOff
    locked := false
    g := gIdle
  else
    if pushHold = true ∨ handHold = true then
      underHold := true
    if pend ≠ gRel then
      unjudged := true
    c := cTaken
    cRel := pend
    pend := s0
    g := gWait
}

-- The acceptance or its answer is lost; the watcher stays.
action GateAcceptLost {
  require g = gArmed
  locked := false
  g := gIdle
}

action GateSeesComin {
  require g = gWait
  require ¬ readsIdle
  locked := false
  g := gIdle
}

-- after 30 s; the watcher stays
action GateGivesUp {
  require g = gWait
  locked := false
  g := gIdle
}

action GateEndsUnusedWatcher {
  require g = gIdle ∧ locked = false
  require w = wChange ∧ wBy = byGate ∧ v = vNone ∧ running = wOld
  require c = cIdle ∧ cLast ≠ wId
  w := wOff
}

/- The timer's run finishes a confirmation that was interrupted. -/
action TimerReads {
  require g = gIdle ∧ locked = false
  require v = vConf ∧ wBy = byGate ∧ running = wId
  require converged wId = false ∧ rejected wId = false
  require noHold ∧ w = wOff ∧ c = cIdle ∧ ¬ switching
  if gone ≠ timerLock then
    locked := true
  gRel := wId
  g := gFin
}

action TimerSetsProfile {
  require g = gFin
  profile := gRel
  g := gFinP
}

action TimerSetsStartup {
  require g = gFinP
  startup := gRel
  g := gFinB
}

action TimerWritesLine {
  require g = gFinB
  converged gRel := true
  if gone ≠ timerLock then
    locked := false
  g := gIdle
}

-- The verdict's file is gone: it relies on comin and on the start-up system.
action TimerAfterRestart {
  require g = gIdle ∧ locked = false ∧ v = vNone
  require isRel cLast ∧ cDone = true
  require running = cLast ∧ profile = cLast
  require converged cLast = false ∧ rejected cLast = false
  require noHold ∧ w = wOff ∧ c = cIdle ∧ ¬ switching
  converged cLast := true
}

/- ## comin and the health check it runs -/

action CominQueues {
  require c = cTaken
  c := cQueued
}

action CominClears {
  require c = cQueued
  c := cCleared
}

action CominBegins {
  require c = cCleared
  if dSwitches ∨ hSwitches ∨ returning then
    overlap := true
  if w = wOff ∨ wBy ≠ byGate ∨ wId ≠ cRel then
    unwatched := true
  if begun cRel = true then
    again := true
  begun cRel := true
  mixed := true
  cLast := cRel
  cDone := false
  c := cStart
}

-- The running system changes, and the switch goes on.
action CominLinks {
  require c = cStart
  running := cRel
  c := cLinked
}

action CominSwitched {
  require c = cLinked
  mixed := false
  c := cActive
}

action HealthPasses {
  require c = cActive ∧ running = cRel ∧ healthy cRel = true
  c := cPassed
}

action HealthFails {
  require c = cActive ∧ (running ≠ cRel ∨ healthy cRel = false)
  if watcherOpen ∧ wBy = byGate ∧ wId = cRel then
    v := vRej
  cDone := true
  c := cIdle
}

action HealthConfirms {
  require c = cPassed
  if watcherOpen ∧ wBy = byGate ∧ wId = cRel then
    v := vConf
    if running = cRel ∧ healthy cRel = true then
      passed cRel := true
    c := cConf
  else if gone = refusalCounts then
    c := cConf
  else if gone = noLineAfterRefusal then
    c := cBoot
  else
    cDone := true
    c := cIdle
}

action HealthSetsProfile {
  require c = cConf
  profile := cRel
  c := cProf
}

action HealthSetsStartup {
  require c = cProf
  startup := cRel
  c := cBoot
}

-- Its 180 s run out, or the write fails.
action HealthCannotSet {
  require c = cConf ∨ c = cProf
  cDone := true
  c := cIdle
}

action HealthWritesLine {
  require c = cBoot ∧ locked = false
  converged cRel := true
  cDone := true
  c := cIdle
}

/- ## The watcher -/

action WatcherSeesChange {
  require w = wChange ∧ running ≠ wOld
  w := wVerdict
}

action WatcherConfirmed {
  require (w = wChange ∨ w = wVerdict) ∧ v = vConf
  w := wOff
}

action WatcherRejectedUnchanged {
  require w = wChange ∧ running = wOld ∧ v = vRej
  require wBy = byGate → locked = false
  if wBy = byGate then
    rejected wId := true
  w := wOff
}

-- 7,200 s; what was accepted or begun changes the running system long before that.
action WatcherLongWaitEnds {
  require g ≠ gArmed ∧ c ≠ cTaken ∧ c ≠ cQueued ∧ c ≠ cCleared ∧ c ≠ cStart ∧ d ≠ dAct
  require w = wChange ∧ running = wOld ∧ v = vNone
  v := vEnd
  w := wOff
}

-- The watcher's time is over: 300 s after the switch ended, or after 1,200 s of a switch that
-- goes on. The model lets it be over at any moment, during the switch too, so what holds here
-- holds for every length of the two. From here no verdict is accepted.
action WatcherTimeOver {
  require w = wVerdict ∧ v = vNone
  v := vEnd
}

action WatcherWritesRejected {
  require w = wVerdict ∧ (v = vEnd ∨ v = vRej)
  require wBy = byGate → locked = false
  if wBy = byGate then
    rejected wId := true
  w := wLine
}

action WatcherResetsProfile {
  require w = wLine
  if profile = wOldS then
    w := wBack
  else
    profile := wOldS
    w := wProf
}

action WatcherResetsStartup {
  require w = wProf
  require gone = returnLock ∨ ¬ switching
  if ¬ switching then
    startup := wOldS
  w := wBack
}

-- Without the wait the return is given up, unseen, when another switch holds the lock.
action WatcherSwitches {
  require w = wBack
  require gone = returnLock ∨ ¬ switching
  if switching then
    w := wOff
  else
    mixed := true
    w := wSwitch
}

-- The wait has an end: the boot entry is left, the switch is still tried once, and the watcher
-- reports that it did not return the server.
action WatcherGivesUp {
  require withHang = true
  require (w = wProf ∨ w = wBack) ∧ switching
  notReturned := true
  w := if w = wProf then wBack else wOff
}

action WatcherReturned {
  require w = wSwitch
  running := wOld
  mixed := false
  w := wOff
}

/- ## The push -/

action PushHolds {
  require withPush = true
  require d = dIdle ∧ locked = false
  pushHold := true
  pushDone := false
  pushNewest := true
  d := dAppended
}

action PushReadsRecord {
  require d = dAppended
  if gone ≠ pushTurn ∧ handHold = true ∧ pushNewest = true ∧
      (gone = untilReleased → handDone = false) then
    pushHold := false
    d := dEnd
  else
    d := dHeld
}

action PushSeesNoWatcher {
  require d = dHeld ∧ w = wOff
  d := dNoWatch
}

action PushSeesIdle {
  require d = dNoWatch ∧ readsIdle
  d := dReady
}

action PushGivesUp {
  require d = dHeld ∨ d = dNoWatch ∨ d = dReady
  pushHold := false
  d := dEnd
}

action PushArms {
  require d = dReady ∧ locked = false ∧ ¬ switching
  require gone = holdStillActive ∨ pushHold = true
  w := wChange
  wOld := running
  wOldS := if gone = startUpAtArm then running else profile
  wBy := byPush
  wId := d1
  v := vNone
  d := dArmed
}

action PushBegins {
  require d = dArmed ∧ locked = false ∧ ¬ switching
  require gone = ownWatcher ∨ (w ≠ wOff ∧ wBy = byPush)
  require gone = holdStillActive ∨ pushHold = true
  if returning then
    overlap := true
  if w = wOff ∨ wBy ≠ byPush then
    unwatched := true
  mixed := true
  d := dAct
}

action PushStops {
  require d = dReady ∨ d = dArmed
  require pushHold = false ∨ (d = dArmed ∧ (w = wOff ∨ wBy ≠ byPush))
  pushHold := false
  d := dEnd
}

action PushLinks {
  require d = dAct
  running := d1
  pushDone := true
  d := dLinked
}

action PushSwitched {
  require d = dLinked
  mixed := false
  d := dActd
}

action PushConfirms {
  require d = dActd
  if watcherOpen ∧ wBy = byPush then
    v := vConf
    d := dConfd
  else
    d := dEnd
}

action PushReadsHealth {
  require d = dConfd
  if running = d1 ∧ healthy d1 = true then
    passed d1 := true
    d := dHealthy
  else
    d := dEnd
}

-- One command under the lock sets both, in two steps.
action PushSetsProfile {
  require d = dHealthy ∧ locked = false
  if (gone = newestHold ∨ pushNewest = true) ∧ (gone = newestHold ∨ running = d1) then
    locked := true
    profile := d1
    d := dProf
  else
    d := dEnd
}

action PushSetsStartup {
  require d = dProf
  startup := d1
  locked := false
  d := dEnd
}

-- by a release or after its 24 h
action PushHoldEnds {
  require (d = dEnd ∨ d = dDead) ∧ pushHold = true ∧ locked = false
  pushHold := false
}

/- ## The deploy by hand: no watcher, the start-up system first -/

action HandHolds {
  require withHand = true
  require h = hIdle ∧ locked = false
  handHold := true
  handDone := false
  pushNewest := false
  h := hAppended
}

action HandReadsRecord {
  require h = hAppended
  if gone ≠ handTurn ∧ pushHold = true ∧ pushDone = false ∧ pushNewest = false then
    handHold := false
    h := hEnd
  else
    h := hHeld
}

action HandSeesNoWatcher {
  require h = hHeld ∧ w = wOff
  h := hNoWatch
}

action HandSeesIdle {
  require h = hNoWatch ∧ readsIdle
  require gone = handSeesSwitch ∨ ¬ switching
  h := hReady
}

action HandChecksHold {
  require h = hReady
  if handHold = true ∨ gone = holdStillActive then
    h := hChecked
  else
    h := hEnd
}

action HandSetsProfile {
  require h = hChecked
  profile := h1
  h := hProf
}

-- A program of its own takes the switch lock and writes the boot entry.
action HandBoots {
  require h = hProf
  if cSwitches ∨ dSwitches ∨ returning then
    overlap := true
  startup := h1
  h := hBooting
}

action HandBooted {
  require h = hBooting
  h := hBooted
}

-- A second program takes the lock again and switches.
action HandBegins {
  require h = hBooted
  if cSwitches ∨ dSwitches ∨ returning then
    overlap := true
  mixed := true
  h := hAct
}

action HandLinks {
  require h = hAct
  running := h1
  handDone := true
  h := hLinked
}

action HandSwitched {
  require h = hLinked
  mixed := false
  h := hRel
}

action HandReleases {
  require h = hRel ∧ locked = false
  handHold := false
  h := hEnd
}

/- ## Trouble -/

action PersonReleasesPush {
  require withPerson = true ∧ pushHold = true ∧ locked = false
  pushHold := false
}

-- refused until an activation of its system follows the hold; a person asks for it only when
-- the deploy has ended
action PersonReleasesHand {
  require withPerson = true ∧ handHold = true ∧ handDone = true ∧ locked = false
  require h = hRel
  handHold := false
}

action HandHoldExpires {
  require gone = longHold ∧ handHold = true
  handHold := false
}

-- A deploy by hand sends each step as a command of its own: it ends, or goes on with the next.
action ServerRestarts (handEnds : Bool) {
  require withRestart = true ∧ restarted = false
  restarted := true
  running := startup
  if startup = d1 then
    pushDone := true
  if startup = h1 then
    handDone := true
  mixed := false
  locked := false
  g := gIdle
  if c = cTaken ∨ c = cQueued ∨ c = cCleared then
    if pend = s0 then
      pend := cRel
  c := cIdle
  w := wOff
  v := vNone
  if d = dAct ∨ d = dLinked ∨ d = dProf then
    d := dEnd
  if h = hProf ∨ h = hBooting ∨ h = hBooted ∨ h = hAct ∨ h = hLinked then
    if handEnds = true then
      h := hRel
    else if h = hBooting then
      h := hProf
    else if h = hAct ∨ h = hLinked then
      h := hBooted
}

/- The deployer dies and never comes back; a switch it began goes on. -/
action DeployerDies {
  require withDeath = true
  require d = dAppended ∨ d = dHeld ∨ d = dNoWatch ∨ d = dReady ∨ d = dArmed ∨
    d = dActd ∨ d = dConfd ∨ d = dHealthy
  d := dDead
}

/- comin stops: a switch under way ends half way. -/
action CominStops {
  require withStop = true ∧ cominStopped = false
  require c ≠ cIdle
  cominStopped := true
  if c = cTaken ∨ c = cQueued ∨ c = cCleared then
    if pend = s0 then
      pend := cRel
  c := cIdle
}

/- ## Promises -/

/- Nothing happens for a while. `#temporal_check` follows only runs that go on while any step is
   possible, so without this step a promise could rest on a step that nobody promised to take.
   `#model_check` runs without it, because with it no state would be a deadlock. -/
action Idles {
  require withIdle = true
}

-- Any other state from which nothing can go on is reported.
termination [atRest] quiet ∧ locked = false

-- 1, 2 and 14: no switch begins while another runs or while a watcher returns the server.
safety [OneSwitchAtATime] overlap = false
-- 3: after a hold is written, comin takes no release.
safety [NothingTakenUnderHold] underHold = false
-- 4: comin takes only the release the gate judged.
safety [OnlyTheJudgedRelease] unjudged = false
-- 5: a release that fails or gets no verdict does not stay, or the watcher says that it does.
safety [ServerRestsOnConfirmed]
  quiet ∧ (running = r1 ∨ running = r2) → passed running = true ∨ notReturned = true
-- 6, 7 and 11: a restart starts only a release that was confirmed, and only a healthy push.
safety [StartUpReleaseConfirmed]
  (startup = r1 ∨ startup = r2) → passed startup = true ∧ rejected startup = false
safety [StartUpPushHealthy] startup = d1 → passed d1 = true
-- 8: a release comin has begun is not begun again.
safety [NoReleaseTwice] again = false
-- 10: a converged line stands only for a confirmed release.
safety [LineOnlyForConfirmed] converged S = true → passed S = true ∧ rejected S = false
-- 12: every activation by comin or a push has its own watcher.
safety [EveryActivationWatched] unwatched = false
-- 13: what was deployed by hand last is what a restart starts.
safety [HandDeployIsStartUp]
  quiet ∧ running = h1 ∧ restarted = false ∧ cominStopped = false → startup = h1

/- 5, in the end: an unhealthy release does not stay. Every step named here is taken by a program,
   none by a person. It holds as long as
   - no switch hangs (`withHang` is false): the watcher waits at most 1,200 s for another switch and
     then reports that it did not return the server, and its own switch has no bound;
   - whoever holds the record's lock lets it go: the watcher writes its line before it returns the
     server, and waits for the lock without a bound;
   - comin changes the running system within the 7,200 s of the watcher.
   Tried for comin alone, with a restart and a stop, without a push or a deploy by hand. -/
temporal [UnhealthyReleaseLeaves]
  (𝒲ℱ CominLinks ∧ 𝒲ℱ CominSwitched ∧ 𝒲ℱ GateSeesComin ∧ 𝒲ℱ GateGivesUp ∧
   𝒲ℱ WatcherSeesChange ∧ 𝒲ℱ WatcherTimeOver ∧ 𝒲ℱ WatcherWritesRejected ∧
   𝒲ℱ WatcherResetsProfile ∧ 𝒲ℱ WatcherResetsStartup ∧ 𝒲ℱ WatcherSwitches ∧ 𝒲ℱ WatcherReturned) →
  (⌜ (running = r1 ∨ running = r2) ∧ healthy running = false ⌝ ↝
   ⌜ ¬ ((running = r1 ∨ running = r2) ∧ healthy running = false) ⌝)

-- No promise: the one above without the condition that the watcher makes its switch. Only a run
-- that may stand still shows that the condition is missing.
temporal [LeavesUnswitched]
  (𝒲ℱ CominLinks ∧ 𝒲ℱ CominSwitched ∧ 𝒲ℱ GateSeesComin ∧ 𝒲ℱ GateGivesUp ∧
   𝒲ℱ WatcherSeesChange ∧ 𝒲ℱ WatcherTimeOver ∧ 𝒲ℱ WatcherWritesRejected ∧
   𝒲ℱ WatcherResetsProfile ∧ 𝒲ℱ WatcherResetsStartup ∧ 𝒲ℱ WatcherReturned) →
  (⌜ (running = r1 ∨ running = r2) ∧ healthy running = false ⌝ ↝
   ⌜ ¬ ((running = r1 ∨ running = r2) ∧ healthy running = false) ⌝)

#gen_spec
