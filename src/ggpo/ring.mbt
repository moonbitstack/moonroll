///|
/// Fixed-capacity ring buffer of state snapshots indexed by `frame % cap`.
/// Never allocates new map nodes during steady-state rollback loops.
#derive(Debug)
pub(all) struct SnapshotRing {
  cap : Int32
  slots : Array[@spec.Snapshot?]
}

///|
/// Create a snapshot ring with capacity `cap` (clamped to at least 2).
pub fn SnapshotRing::new(cap~ : Int32 = 32) -> SnapshotRing {
  let c = if cap >= 2 { cap } else { 2 }
  { cap: c, slots: Array::make(c, None), }
}

///|
/// Return the fixed slot capacity.
pub fn SnapshotRing::capacity(self : SnapshotRing) -> Int32 {
  self.cap
}

///|
/// Map a non-negative frame number to its ring slot index in `[0, cap)`.
pub fn SnapshotRing::slot_of(self : SnapshotRing, frame : Int32) -> Int32 {
  let m = frame % self.cap
  if m < 0 {
    m + self.cap
  } else {
    m
  }
}

///|
/// Store `snap` into its ring slot. When `confirmed_frame >= 0`, refuses to
/// overwrite a different valid snapshot that is still at or after
/// `confirmed_frame` so rollback baselines are never silently clobbered.
pub fn SnapshotRing::put(
  self : SnapshotRing,
  snap : @spec.Snapshot,
  confirmed_frame~ : Int32 = -1,
) -> Bool {
  if snap.frame < 0 {
    return false
  }
  let idx = self.slot_of(snap.frame)
  match self.slots[idx] {
    Some(existing) =>
      if confirmed_frame >= 0 &&
        existing.frame != snap.frame &&
        existing.frame >= confirmed_frame {
        return false
      }
    None => ()
  }
  self.slots[idx] = Some(snap)
  true
}

///|
/// Retrieve the snapshot for `frame`, or `None` if absent or overwritten.
pub fn SnapshotRing::get(self : SnapshotRing, frame : Int32) -> @spec.Snapshot? {
  if frame < 0 {
    return None
  }
  match self.slots[self.slot_of(frame)] {
    Some(s) => if s.frame == frame { Some(s) } else { None }
    None => None
  }
}

///|
/// Return `true` when a valid snapshot for `frame` is currently stored.
pub fn SnapshotRing::has(self : SnapshotRing, frame : Int32) -> Bool {
  match self.get(frame) {
    Some(_) => true
    None => false
  }
}

///|
/// Clear all stored snapshots.
pub fn SnapshotRing::clear(self : SnapshotRing) -> Unit {
  for i = 0; i < self.cap; i = i + 1 {
    self.slots[i] = None
  }
}

///|
/// Fixed-capacity per-player circular input queue indexed by `frame % cap`.
#derive(Debug)
pub(all) struct InputQueue {
  num_players : Int32
  cap : Int32
  frame_tags : Array[Int32]
  values : Array[Bytes?]
  confirmed : Array[Bool]
  last_confirmed : Array[Bytes]
  mut confirmed_frame : Int32
}

///|
/// Create an input queue for `num_players` with fixed ring capacity `cap`.
pub fn InputQueue::new(
  num_players~ : Int32 = 2,
  cap~ : Int32 = 64,
  input_size~ : Int32 = 1,
) -> InputQueue {
  let n = if num_players > 0 { num_players } else { 1 }
  let c = if cap >= 2 { cap } else { 2 }
  let total = c * n
  let empty = Bytes::make(if input_size > 0 { input_size } else { 1 }, b'\x00')
  {
    num_players: n,
    cap: c,
    frame_tags: Array::make(total, -1),
    values: Array::make(total, None),
    confirmed: Array::make(total, false),
    last_confirmed: Array::make(n, empty),
    confirmed_frame: -1,
  }
}

///|
fn InputQueue::index(self : InputQueue, frame : Int32, player : Int32) -> Int32 {
  let m = frame % self.cap
  let slot = if m < 0 { m + self.cap } else { m }
  slot * self.num_players + player
}

///|
/// Record an input for `(frame, player)`.
pub fn InputQueue::set(
  self : InputQueue,
  frame : Int32,
  player : Int32,
  input : Bytes,
  confirmed~ : Bool = true,
) -> Unit {
  if frame < 0 || player < 0 || player >= self.num_players {
    return
  }
  let idx = self.index(frame, player)
  self.frame_tags[idx] = frame
  self.values[idx] = Some(input)
  self.confirmed[idx] = confirmed
  if confirmed {
    self.last_confirmed[player] = input
  }
}

///|
/// Return the exact stored input for `(frame, player)`, if present.
pub fn InputQueue::get_exact(
  self : InputQueue,
  frame : Int32,
  player : Int32,
) -> Bytes? {
  if frame < 0 || player < 0 || player >= self.num_players {
    return None
  }
  let idx = self.index(frame, player)
  if self.frame_tags[idx] == frame {
    self.values[idx]
  } else {
    None
  }
}

///|
/// Return the stored input for `(frame, player)`, or predict from the last
/// confirmed input for that player.
pub fn InputQueue::get_or_predict(
  self : InputQueue,
  frame : Int32,
  player : Int32,
) -> Bytes {
  match self.get_exact(frame, player) {
    Some(b) => b
    None =>
      if player >= 0 && player < self.num_players {
        self.last_confirmed[player]
      } else {
        b""
      }
  }
}

///|
/// Collect one input slice per player for `frame`, predicting missing entries.
pub fn InputQueue::frame_inputs(
  self : InputQueue,
  frame : Int32,
) -> Array[Bytes] {
  let out : Array[Bytes] = []
  for p = 0; p < self.num_players; p = p + 1 {
    out.push(self.get_or_predict(frame, p))
  }
  out
}

///|
/// Check whether `(frame, player)` holds a confirmed input.
pub fn InputQueue::is_confirmed(
  self : InputQueue,
  frame : Int32,
  player : Int32,
) -> Bool {
  if frame < 0 || player < 0 || player >= self.num_players {
    return false
  }
  let idx = self.index(frame, player)
  self.frame_tags[idx] == frame && self.confirmed[idx]
}

///|
/// Check whether every player has a confirmed input for `frame`.
pub fn InputQueue::all_confirmed(self : InputQueue, frame : Int32) -> Bool {
  for p = 0; p < self.num_players; p = p + 1 {
    if !self.is_confirmed(frame, p) {
      return false
    }
  }
  true
}

///|
/// Advance the global `confirmed_frame` watermark as far as possible up to
/// `max_frame`. Returns the updated watermark.
pub fn InputQueue::advance_confirmed(
  self : InputQueue,
  max_frame : Int32,
) -> Int32 {
  while self.confirmed_frame + 1 <= max_frame &&
        self.all_confirmed(self.confirmed_frame + 1) {
    self.confirmed_frame += 1
  }
  self.confirmed_frame
}

///|
/// Return the highest contiguous frame confirmed by all players.
pub fn InputQueue::last_confirmed_frame(self : InputQueue) -> Int32 {
  self.confirmed_frame
}

///|
/// Clear all stored inputs while preserving player count and capacity.
pub fn InputQueue::clear(self : InputQueue) -> Unit {
  for i = 0; i < self.frame_tags.length(); i = i + 1 {
    self.frame_tags[i] = -1
    self.values[i] = None
    self.confirmed[i] = false
  }
  self.confirmed_frame = -1
}

///|
/// 64-bit sliding ACK bitset tracking the latest acknowledged sequence number
/// and the 64 preceding sequences.
#derive(Eq, Debug)
pub(all) struct AckWindow {
  mut initialized : Bool
  mut ack : Int32
  mut bits : UInt64
}

///|
/// Create an empty sliding ACK window.
pub fn AckWindow::new() -> AckWindow {
  { initialized: false, ack: -1, bits: 0UL, }
}

///|
/// Record receipt of sequence number `seq`. Returns `true` if `seq` was not
/// previously marked acknowledged.
pub fn AckWindow::record(self : AckWindow, seq : Int32) -> Bool {
  if !self.initialized {
    self.initialized = true
    self.ack = seq
    self.bits = 0UL
    return true
  }
  if seq == self.ack {
    return false
  }
  if seq > self.ack {
    let diff = seq - self.ack
    if diff >= 64 {
      self.bits = 0UL
    } else {
      self.bits = (self.bits << diff) | (1UL << (diff - 1))
    }
    self.ack = seq
    true
  } else {
    let diff = self.ack - seq
    if diff > 64 {
      return false
    }
    let mask = 1UL << (diff - 1)
    if (self.bits & mask) != 0UL {
      return false
    }
    self.bits = self.bits | mask
    true
  }
}

///|
/// Query whether `seq` is currently marked acknowledged within the window.
pub fn AckWindow::is_acked(self : AckWindow, seq : Int32) -> Bool {
  if !self.initialized {
    return false
  }
  if seq == self.ack {
    return true
  }
  if seq > self.ack {
    return false
  }
  let diff = self.ack - seq
  if diff > 64 {
    return false
  }
  (self.bits & (1UL << (diff - 1))) != 0UL
}

///|
/// Return the highest acknowledged sequence number (`-1` before first record).
pub fn AckWindow::ack_seq(self : AckWindow) -> Int32 {
  self.ack
}

///|
/// Return the 64-bit mask representing sequences `[ack - 64, ack - 1]`.
pub fn AckWindow::ack_bits(self : AckWindow) -> UInt64 {
  self.bits
}
