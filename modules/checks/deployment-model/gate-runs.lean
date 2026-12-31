/-! ## The runs

A run that finds something else than what is written above it is an error. With `returnAsks` the
way back waits for a step, so those runs judge everything but the accepted cut. -/

/-- info: ✅ No violation (explored 2598 states) -/
#guard_msgs in
#model_check interpreted {} { design := returnAsks, needs := true, maxRel := 2, maxCuts := 1, withIdle := false } (sequential := true)

/-- info: ✅ No violation (explored 6078 states) -/
#guard_msgs in
#model_check interpreted {} { design := returnAsks, needs := true, maxRel := 3, maxCuts := 2, withIdle := false } (sequential := true)

/-- info: ✅ No violation (explored 1302 states) -/
#guard_msgs in
#model_check interpreted {} { design := returnAsks, needs := false, maxRel := 2, maxCuts := 1, withIdle := false } (sequential := true)

/-- info: ✅ No violation (explored 1302 states) -/
#guard_msgs in
#model_check interpreted {} { design := rule, needs := false, maxRel := 2, maxCuts := 1, withIdle := false } (sequential := true)

/-- error: ❌ Violation: safety_failure (violates: ReturnIsSafe) -/
#guard_msgs (error, substring := true) in
#model_check interpreted {} { design := rule, needs := true, maxRel := 1, maxCuts := 0, withIdle := false } (sequential := true)

/-- error: ❌ Violation: safety_failure (violates: KnownStepIsSafe) -/
#guard_msgs (error, substring := true) in
#model_check interpreted {} { design := ignoresSteps, needs := true, maxRel := 1, maxCuts := 0, withIdle := false } (sequential := true)

/-- info: ✅ No liveness violation (checked 1 properties, explored 5768 product states) -/
#guard_msgs in
#temporal_check [Accepted] interpreted {} { design := rule, needs := true, maxRel := 2, maxCuts := 1, withIdle := true }

/-- info: ✅ No liveness violation (checked 1 properties, explored 1974 product states) -/
#guard_msgs in
#temporal_check [Accepted] interpreted {} { design := rule, needs := false, maxRel := 2, maxCuts := 1, withIdle := true }

/-- info: ✅ No liveness violation (checked 1 properties, explored 3448 product states) -/
#guard_msgs in
#temporal_check [Accepted] interpreted {} { design := returnAsks, needs := true, maxRel := 2, maxCuts := 1, withIdle := true }

/-- error: ❌ Violation: liveness_failure (violates: Accepted) -/
#guard_msgs (error, substring := true) in
#temporal_check [Accepted] interpreted {} { design := noLimit, needs := true, maxRel := 2, maxCuts := 1, withIdle := true }

/-- error: ❌ Violation: liveness_failure (violates: Accepted) -/
#guard_msgs (error, substring := true) in
#temporal_check [Accepted] interpreted {} { design := clockAnew, needs := true, maxRel := 2, maxCuts := 1, withIdle := true }

/-- error: ❌ Violation: liveness_failure (violates: AcceptedWithoutLuck) -/
#guard_msgs (error, substring := true) in
#temporal_check [AcceptedWithoutLuck] interpreted {} { design := rule, needs := true, maxRel := 1, maxCuts := 0, withIdle := true }

/-- info: ✅ No liveness violation (checked 1 properties, explored 7560 product states) -/
#guard_msgs in
#temporal_check [Verdict] interpreted {} { design := rule, needs := true, maxRel := 2, maxCuts := 1, withIdle := true }

/-- info: ✅ No liveness violation (checked 1 properties, explored 18942 product states) -/
#guard_msgs in
#temporal_check [Verdict] interpreted {} { design := rule, needs := true, maxRel := 3, maxCuts := 2, withIdle := true }

/-- error: ❌ Violation: liveness_failure (violates: Verdict) -/
#guard_msgs (error, substring := true) in
#temporal_check [Verdict] interpreted {} { design := noRecovery, needs := true, maxRel := 1, maxCuts := 0, withIdle := true }

/-- error: ❌ Violation: safety_failure (violates: OwedStepIsKept) -/
#guard_msgs (error, substring := true) in
#model_check interpreted {} { design := claimsFirst, needs := true, maxRel := 1, maxCuts := 0, withIdle := false } (sequential := true)

/-- error: ❌ Violation: safety_failure (violates: OwedStepIsKept) -/
#guard_msgs (error, substring := true) in
#model_check interpreted {} { design := owedSeen, needs := true, maxRel := 1, maxCuts := 0, withIdle := false } (sequential := true)

/-- info: ✅ No liveness violation (checked 1 properties, explored 7210 product states) -/
#guard_msgs in
#temporal_check [OwedBecomesStep] interpreted {} { design := rule, needs := true, maxRel := 2, maxCuts := 1, withIdle := true }
