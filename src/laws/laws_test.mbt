///|
test "confirmed frame stays within current frame range" {
  assert_true(@laws.law_confirmed_le_current(0, 0))
  assert_true(@laws.law_confirmed_le_current(4, 4))
  assert_true(@laws.law_confirmed_le_current(-1, 3))
}

///|
test "rollback window bound holds for positive windows" {
  assert_true(@laws.law_rollback_window_bound(10, 10, 1))
  assert_true(@laws.law_rollback_window_bound(10, 2, 8))
  assert_true(@laws.law_rollback_window_bound(5, 0, 5))
}

///|
test "ring slot stays in range for non-negative frames" {
  assert_true(@laws.law_ring_slot_nonneg(0, 16))
  assert_true(@laws.law_ring_slot_nonneg(15, 16))
  assert_true(@laws.law_ring_slot_nonneg(100, 7))
}

///|
test "input delay and snapshot length invariants" {
  assert_true(@laws.law_input_delay_nonneg(0))
  assert_true(@laws.law_input_delay_nonneg(8))
  assert_true(@laws.law_snapshot_len_conserved(32, 32))
  assert_true(@laws.law_snapshot_len_conserved(0, 0))
}
