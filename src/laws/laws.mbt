///|
pub fn law_confirmed_le_current(
  confirmed : Int32,
  current : Int32,
) -> Bool where {
  proof_require: confirmed <= current && confirmed >= -1 && current >= 0,
  proof_ensure: res => res == true,
} {
  confirmed <= current
}

///|
pub fn law_rollback_window_bound(
  current : Int32,
  target : Int32,
  max_roll : Int32,
) -> Bool where {
  proof_require: target >= 0 &&
  current >= target &&
  max_roll > 0 &&
  current - target <= max_roll,
  proof_ensure: res => res == true,
} {
  current - target <= max_roll
}

///|
pub fn law_ring_slot_nonneg(
  frame : Int32,
  cap : Int32,
) -> Bool where {
  proof_require: frame >= 0 && cap > 0,
  proof_ensure: res => res == true,
} {
  let slot = frame % cap
  slot >= 0 && slot < cap
}

///|
pub fn law_input_delay_nonneg(
  delay : Int32,
) -> Bool where {
  proof_require: delay >= 0 && delay <= 8,
  proof_ensure: res => res == true,
} {
  delay >= 0 && delay <= 8
}

///|
pub fn law_snapshot_len_conserved(
  prev_len : Int32,
  curr_len : Int32,
) -> Bool where {
  proof_require: prev_len >= 0 && prev_len == curr_len,
  proof_ensure: res => res == true,
} {
  prev_len == curr_len
}
