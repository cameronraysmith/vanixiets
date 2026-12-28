/-! ## The runs

A run that finds something else than what is written above it is an error, so reading
this list after the steps is the check. -/

-- What each rule keeps: without it the promise named here breaks.

/-- error: ❌ Violation: safety_failure (violates: OnlyTheJudgedRelease) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { } {
    gone := namedRelease
    withPush := false, withHand := false, withRestart := false, withStop := false
    withDeath := false, withPerson := false, withHang := false, withIdle := false } (sequential := true)

/-- error: ❌ Violation: safety_failure (violates: ServerRestsOnConfirmed) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { } {
    gone := returnLock
    withPush := false, withHand := false, withRestart := false, withStop := false
    withDeath := false, withPerson := false, withHang := false, withIdle := false } (sequential := true)

/-- error: ❌ Violation: liveness_failure (violates: UnhealthyReleaseLeaves) -/
#guard_msgs (error, substring := true) in
#temporal_check [UnhealthyReleaseLeaves] interpreted { } {
    gone := returnLock
    withPush := false, withHand := false, withRestart := false, withStop := false
    withDeath := false, withPerson := false, withHang := false, withIdle := true }

/-- error: ❌ Violation: safety_failure (violates: StartUpReleaseConfirmed) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { } {
    gone := refusalCounts
    withPush := false, withHand := false, withRestart := false, withStop := false
    withDeath := false, withPerson := false, withHang := false, withIdle := false } (sequential := true)

/-- error: ❌ Violation: safety_failure (violates: LineOnlyForConfirmed) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { } {
    gone := noLineAfterRefusal
    withPush := false, withHand := false, withRestart := false, withStop := false
    withDeath := false, withPerson := false, withHang := false, withIdle := false } (sequential := true)

/-- error: ❌ Violation: safety_failure (violates: OneSwitchAtATime) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { } {
    gone := longHold
    withPush := false, withHand := true, withRestart := false, withStop := false
    withDeath := false, withPerson := false, withHang := false, withIdle := false } (sequential := true)

/-- error: ❌ Violation: safety_failure (violates: OneSwitchAtATime) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { } {
    gone := handSeesSwitch
    withPush := true, withHand := true, withRestart := false, withStop := false
    withDeath := false, withPerson := false, withHang := true, withIdle := false } (sequential := true)

/-- error: ❌ Violation: safety_failure (violates: OneSwitchAtATime) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { } {
    gone := untilReleased
    withPush := true, withHand := true, withRestart := true, withStop := false
    withDeath := false, withPerson := false, withHang := false, withIdle := false } (sequential := true)

/-- error: ❌ Violation: safety_failure (violates: StartUpPushHealthy) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { } {
    gone := startUpAtArm
    withPush := true, withHand := false, withRestart := false, withStop := false
    withDeath := false, withPerson := true, withHang := false, withIdle := false } (sequential := true)

/-- error: ❌ Violation: safety_failure (violates: EveryActivationWatched) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { } {
    gone := ownWatcher
    withPush := true, withHand := false, withRestart := true, withStop := false
    withDeath := false, withPerson := false, withHang := false, withIdle := false } (sequential := true)

/-- error: ❌ Violation: safety_failure (violates: OneSwitchAtATime) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { } {
    gone := pushTurn
    withPush := true, withHand := true, withRestart := false, withStop := false
    withDeath := false, withPerson := false, withHang := false, withIdle := false } (sequential := true)

/-- error: ❌ Violation: safety_failure (violates: OneSwitchAtATime) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { } {
    gone := handTurn
    withPush := true, withHand := true, withRestart := false, withStop := false
    withDeath := false, withPerson := false, withHang := false, withIdle := false } (sequential := true)

/-- error: ❌ Violation: safety_failure (violates: NothingTakenUnderHold) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { } {
    gone := everyHold
    withPush := true, withHand := true, withRestart := false, withStop := false
    withDeath := false, withPerson := false, withHang := false, withIdle := false } (sequential := true)

/-- error: ❌ Violation: safety_failure (violates: HandDeployIsStartUp) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { } {
    gone := timerLock
    withPush := false, withHand := true, withRestart := false, withStop := false
    withDeath := false, withPerson := false, withHang := false, withIdle := false } (sequential := true)

/-- error: ❌ Violation: safety_failure (violates: HandDeployIsStartUp) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { } {
    gone := newestHold
    withPush := true, withHand := true, withRestart := false, withStop := false
    withDeath := false, withPerson := false, withHang := false, withIdle := false } (sequential := true)

/-- error: ❌ Violation: safety_failure (violates: EveryActivationWatched) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { } {
    gone := holdStillActive
    withPush := true, withHand := false, withRestart := false, withStop := false
    withDeath := false, withPerson := true, withHang := false, withIdle := false } (sequential := true)

/-- error: ❌ Violation: safety_failure (violates: NoReleaseTwice) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { } {
    gone := cominLast
    withPush := false, withHand := false, withRestart := true, withStop := false
    withDeath := false, withPerson := false, withHang := false, withIdle := false } (sequential := true)

/-- error: ❌ Violation: safety_failure (violates: NoReleaseTwice) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { } {
    gone := bothAgain
    withPush := false, withHand := false, withRestart := false, withStop := false
    withDeath := false, withPerson := false, withHang := false, withIdle := false } (sequential := true)

-- The planted fault that only a run standing still finds.

/-- error: ❌ Violation: liveness_failure (violates: LeavesUnswitched) -/
#guard_msgs (error, substring := true) in
#temporal_check [LeavesUnswitched] interpreted { } {
    gone := noRule
    withPush := false, withHand := false, withRestart := false, withStop := false
    withDeath := false, withPerson := false, withHang := false, withIdle := true }

-- The gate refuses a rejected release too, but comin alone already keeps that promise.

/-- info: ✅ No violation (explored 2672 states) -/
#guard_msgs in
#model_check interpreted { } {
    gone := gateRejected
    withPush := false, withHand := false, withRestart := true, withStop := false
    withDeath := false, withPerson := false, withHang := false, withIdle := false }

-- With every rule in place all promises hold.

/-- info: ✅ No violation (explored 6680 states) -/
#guard_msgs in
#model_check interpreted { } {
    gone := noRule
    withPush := false, withHand := false, withRestart := true, withStop := true
    withDeath := false, withPerson := false, withHang := true, withIdle := false }

/-- info: ✅ No liveness violation (checked 1 properties, explored 7704 product states) -/
#guard_msgs in
#temporal_check [UnhealthyReleaseLeaves] interpreted { } {
    gone := noRule
    withPush := false, withHand := false, withRestart := true, withStop := true
    withDeath := false, withPerson := false, withHang := false, withIdle := true }

/-- info: ✅ No violation (explored 47924 states) -/
#guard_msgs in
#model_check interpreted { } {
    gone := noRule
    withPush := true, withHand := false, withRestart := true, withStop := false
    withDeath := true, withPerson := false, withHang := false, withIdle := false }

/-- info: ✅ No violation (explored 45048 states) -/
#guard_msgs in
#model_check interpreted { } {
    gone := noRule
    withPush := false, withHand := true, withRestart := true, withStop := true
    withDeath := false, withPerson := true, withHang := true, withIdle := false }

/-- info: ✅ No violation (explored 59664 states) -/
#guard_msgs in
#model_check interpreted { } {
    gone := noRule
    withPush := true, withHand := true, withRestart := false, withStop := false
    withDeath := false, withPerson := false, withHang := false, withIdle := false }
