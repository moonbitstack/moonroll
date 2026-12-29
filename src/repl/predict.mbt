///|
/// One unacknowledged client input entry stored for server reconciliation.
#derive(Eq, Debug)
pub(all) struct PendingCmd {
  seq : Int32
  input : Bytes
  predicted : Bytes
}

///|
/// Valve Source-style client-side predictor and server reconciliation engine.
/// Applies local inputs immediately, keeps unacknowledged commands in order,
/// and replays in-flight inputs when authoritative state diverges.
#derive(Debug)
pub(all) struct ClientPredictor {
  cap : Int32
  mut next_seq : Int32
  mut reconcile_count : Int32
  mut visual_err : Double
  pending : Array[PendingCmd]
}

///|
/// Create a client predictor with bounded in-flight command buffer `cap`.
pub fn ClientPredictor::new(cap~ : Int32 = 64) -> ClientPredictor {
  let c = if cap > 0 { cap } else { 1 }
  { cap: c, next_seq: 0, reconcile_count: 0, visual_err: 0.0, pending: [], }
}

///|
/// Apply `input` locally right away, record the predicted state image, and
/// return the sequence number assigned to this command.
pub fn ClientPredictor::predict(
  self : ClientPredictor,
  state : &@spec.SimState,
  input : Bytes,
) -> Int32 {
  let seq = self.next_seq
  self.next_seq += 1
  state.step([input])
  let predicted = state.save()
  self.pending.push({ seq, input, predicted, })
  if self.pending.length() > self.cap {
    ignore(self.pending.remove(0))
  }
  seq
}

///|
/// Reconcile against an authoritative server state at `acked_seq`. Drops all
/// commands `<= acked_seq`. If `auth_state` differs from the stored prediction
/// at `acked_seq`, restores `auth_state`, replays every remaining unacked
/// command, increments `reconcile_count`, and returns `true`.
pub fn ClientPredictor::reconcile(
  self : ClientPredictor,
  state : &@spec.SimState,
  acked_seq : Int32,
  auth_state : Bytes,
) -> Bool {
  let mut matched_idx = -1
  for i = 0; i < self.pending.length(); i = i + 1 {
    if self.pending[i].seq == acked_seq {
      matched_idx = i
      break
    }
  }
  let mut mismatch = false
  if matched_idx >= 0 {
    mismatch = self.pending[matched_idx].predicted != auth_state
  } else {
    mismatch = true
  }
  let remaining : Array[PendingCmd] = []
  for cmd in self.pending {
    if cmd.seq > acked_seq {
      remaining.push(cmd)
    }
  }
  self.pending.clear()
  if !mismatch {
    for cmd in remaining {
      self.pending.push(cmd)
    }
    return false
  }
  let before = state.save()
  state.load(auth_state)
  for cmd in remaining {
    state.step([cmd.input])
    self.pending.push({
      seq: cmd.seq,
      input: cmd.input,
      predicted: state.save(),
    })
  }
  let after = state.save()
  if before != after {
    self.visual_err = 1.0
  }
  self.reconcile_count += 1
  true
}

///|
/// Number of unacknowledged commands currently in flight.
pub fn ClientPredictor::pending_count(self : ClientPredictor) -> Int32 {
  self.pending.length()
}

///|
/// Current normalized visual correction error after a reconciliation snap.
pub fn ClientPredictor::visual_error(self : ClientPredictor) -> Double {
  self.visual_err
}

///|
/// Exponentially decay `visual_err` over `dt` seconds.
pub fn ClientPredictor::smooth_error(
  self : ClientPredictor,
  dt : Double,
  rate~ : Double = 12.0,
) -> Double {
  let step = if dt > 0.0 { dt } else { 0.0 }
  let factor = 1.0 / (1.0 + rate * step)
  self.visual_err = self.visual_err * factor
  if self.visual_err < 1.0e-4 {
    self.visual_err = 0.0
  }
  self.visual_err
}
