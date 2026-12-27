/-! ## All troubles together -/

/-- info: ✅ No violation (explored 2366092 states) -/
#guard_msgs in
#model_check interpreted { } {
    gone := noRule
    withPush := true, withHand := true, withRestart := true, withStop := true
    withDeath := true, withPerson := true, withHang := true, withIdle := false }
