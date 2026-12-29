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
test "ring slot stays in range and avoids aliasing inside window" {
  assert_true(@laws.law_ring_slot_nonneg(0, 16))
  assert_true(@laws.law_ring_slot_nonneg(100, 7))
  assert_true(@laws.law_ring_no_alias(10, 12, 25))
  assert_true(@laws.law_ring_overwrite_safe(10, 18, 8))
}

///|
test "ack bitset shift and index bounds hold" {
  assert_true(@laws.law_ack_shift_sets_prev(0, 1))
  assert_true(@laws.law_ack_shift_sets_prev(10, 63))
  assert_true(@laws.law_ack_bit_index_bounds(100, 99))
  assert_true(@laws.law_ack_bit_index_bounds(100, 36))
}

///|
test "seq, mtu, lag comp, quantize, and snapshot laws hold" {
  assert_true(@laws.law_seq_half_range_antisym(10, 5))
  assert_true(@laws.law_mtu_budget_safe(800, 400, 1200))
  assert_true(@laws.law_lag_comp_clamped(100L, 1000L, 400L))
  assert_true(@laws.law_lag_comp_clamped(2000L, 1000L, 400L))
  assert_true(@laws.law_quantize_clamp_bounds(-5, 32767))
  assert_true(@laws.law_quantize_clamp_bounds(99999, 32767))
  assert_true(@laws.law_snapshot_len_conserved(32, 32))
}
