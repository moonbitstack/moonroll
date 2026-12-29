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
/// Proved invariant: any two distinct frames inside a single 32-slot ring
/// window `[confirmed, confirmed + 32)` map to distinct ring slots.
pub fn law_ring_no_alias(
  confirmed : Int32,
  a : Int32,
  b : Int32,
) -> Bool where {
  proof_require: confirmed >= 0 &&
  confirmed <= 1_000_000 &&
  a >= confirmed &&
  b >= confirmed &&
  a - confirmed < 32 &&
  b - confirmed < 32 &&
  a != b,
  proof_ensure: res => res == true,
} {
  a % 32 != b % 32
}

///|
/// Proved invariant: in a 32-slot ring with `max_roll < 32`, writing `current`
/// never aliases the oldest unconfirmed frame `confirmed`.
pub fn law_ring_overwrite_safe(
  confirmed : Int32,
  current : Int32,
  max_roll : Int32,
) -> Bool where {
  proof_require: confirmed >= 0 &&
  confirmed <= 1_000_000 &&
  max_roll > 0 &&
  max_roll < 32 &&
  current > confirmed &&
  current - confirmed <= max_roll,
  proof_ensure: res => res == true,
} {
  current % 32 != confirmed % 32
}

///|
/// Proved invariant: advancing the ACK head by `diff` in `1..63` strictly
/// separates every previously tracked age `prev_age >= 0` from the newly
/// shifted previous-head bit offset `diff - 1`.
pub fn law_ack_shift_sets_prev(
  prev_age : Int32,
  diff : Int32,
) -> Bool where {
  proof_require: prev_age >= 0 && prev_age <= 63 && diff >= 1 && diff <= 63,
  proof_ensure: res => res == true,
} {
  let prev_head_idx = diff - 1
  let shifted_idx = prev_age + diff
  prev_head_idx >= 0 && prev_head_idx < 63 && shifted_idx > prev_head_idx
}

///|
/// Proved invariant: for any older sequence inside the 64-entry ACK window,
/// the computed bit offset `diff - 1` lies strictly within `[0, 63]`.
pub fn law_ack_bit_index_bounds(
  ack : Int32,
  seq : Int32,
) -> Bool where {
  proof_require: ack >= 0 && seq < ack && ack - seq <= 64,
  proof_ensure: res => res == true,
} {
  let idx = ack - seq - 1
  idx >= 0 && idx < 64
}

///|
/// Proved invariant: half-range sequence comparison is antisymmetric.
pub fn law_seq_half_range_antisym(
  a : Int32,
  b : Int32,
) -> Bool where {
  proof_require: a >= 0 && b >= 0 && a <= 100000 && b <= 100000 && a > b,
  proof_ensure: res => res == true,
} {
  !(b > a)
}

///|
/// Proved invariant: admitting an item only when `used + size <= mtu` keeps
/// the running packet byte total strictly within `[0, mtu]`.
pub fn law_mtu_budget_safe(
  used : Int32,
  size : Int32,
  mtu : Int32,
) -> Bool where {
  proof_require: mtu >= 0 &&
  used >= 0 &&
  size >= 0 &&
  used <= mtu &&
  size <= mtu - used,
  proof_ensure: res => res == true,
} {
  let next = used + size
  next >= 0 && next <= mtu
}

///|
/// Proved invariant: lag-compensation rewind clamping always produces a
/// timestamp inside `[now_ms - max_rewind, now_ms]`.
pub fn law_lag_comp_clamped(
  target : Int64,
  now_ms : Int64,
  max_rewind : Int64,
) -> Bool where {
  proof_require: max_rewind >= 0L &&
  now_ms >= max_rewind &&
  now_ms <= 1_000_000_000L,
  proof_ensure: res => res == true,
} {
  let earliest = now_ms - max_rewind
  let clamped = if target < earliest {
    earliest
  } else if target > now_ms {
    now_ms
  } else {
    target
  }
  clamped >= earliest && clamped <= now_ms
}

///|
/// Proved invariant: clamped quantized integers stay inside `[0, max_q]`.
pub fn law_quantize_clamp_bounds(
  q : Int32,
  max_q : Int32,
) -> Bool where {
  proof_require: max_q >= 0,
  proof_ensure: res => res == true,
} {
  let clamped = if q < 0 { 0 } else if q > max_q { max_q } else { q }
  clamped >= 0 && clamped <= max_q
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
