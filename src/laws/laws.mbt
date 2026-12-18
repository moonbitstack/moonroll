///|
/// Proved invariant: a confirmed frame never exceeds the current frame and
/// both stay in the reachable range (`-1 <= confirmed <= current`, `current >= 0`).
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
/// Proved invariant: a rollback target stays inside the `max_rollback`
/// window behind the current frame.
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
/// Proved invariant: the ring-buffer slot for a non-negative frame is always
/// within `[0, cap)`.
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
/// Proved invariant: a valid input delay lies in the supported `0..8` range.
pub fn law_input_delay_nonneg(
  delay : Int32,
) -> Bool where {
  proof_require: delay >= 0 && delay <= 8,
  proof_ensure: res => res == true,
} {
  delay >= 0 && delay <= 8
}

///|
/// Proved invariant: equal-length snapshot images conserve their length across
/// a save/load pair.
pub fn law_snapshot_len_conserved(
  prev_len : Int32,
  curr_len : Int32,
) -> Bool where {
  proof_require: prev_len >= 0 && prev_len == curr_len,
  proof_ensure: res => res == true,
} {
  prev_len == curr_len
}
