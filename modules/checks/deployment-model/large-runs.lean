/-! ## The large runs

Two groups of troubles that the short list leaves apart. -/

/-- info: ✅ No violation (explored 150164 states) -/
#guard_msgs in
#model_check interpreted { } {
    gone := noRule
    withPush := true, withHand := false, withRestart := true, withStop := true
    withDeath := true, withPerson := false, withHang := true, withIdle := false }

/-- info: ✅ No violation (explored 561948 states) -/
#guard_msgs in
#model_check interpreted { } {
    gone := noRule
    withPush := true, withHand := true, withRestart := true, withStop := false
    withDeath := false, withPerson := true, withHang := false, withIdle := false }
