///|
/// Bounding sphere snapshot for server-side lag compensation rewind checks.
#derive(Eq, Debug)
pub(all) struct HitBox {
  entity_id : Int32
  x : Double
  y : Double
  z : Double
  radius : Double
}

///|
/// One historical tick stored by `LagCompHistory`.
#derive(Debug)
pub(all) struct HistoryFrame {
  time_ms : Int64
  boxes : Array[HitBox]
}

///|
/// Server-side circular history buffer for lag compensation (Source-style
/// hitbox rewind). Clamps client rewind requests to `max_rewind_ms`.
#derive(Debug)
pub(all) struct LagCompHistory {
  max_frames : Int32
  max_rewind_ms : Int64
  frames : Array[HistoryFrame]
}

///|
/// Create a `LagCompHistory` retaining up to `max_frames` ticks and clamping
/// rewinds to `max_rewind_ms`.
pub fn LagCompHistory::new(
  max_frames~ : Int32 = 64,
  max_rewind_ms~ : Int64 = 400L,
) -> LagCompHistory {
  let mf = if max_frames >= 2 { max_frames } else { 2 }
  let mr = if max_rewind_ms >= 0L { max_rewind_ms } else { 0L }
  { max_frames: mf, max_rewind_ms: mr, frames: [], }
}

///|
/// Record all entity hitboxes at authoritative server time `time_ms`.
pub fn LagCompHistory::record(
  self : LagCompHistory,
  time_ms : Int64,
  boxes : Array[HitBox],
) -> Unit {
  self.frames.push({ time_ms, boxes: boxes.copy(), })
  if self.frames.length() > self.max_frames {
    ignore(self.frames.remove(0))
  }
}

///|
/// Clamp a requested rewind timestamp to `[now_ms - max_rewind_ms, now_ms]`
/// so tampered client timestamps cannot rewind beyond server limits.
pub fn LagCompHistory::clamp_time(
  self : LagCompHistory,
  target_ms : Int64,
  now_ms : Int64,
) -> Int64 {
  let earliest = now_ms - self.max_rewind_ms
  if target_ms < earliest {
    earliest
  } else if target_ms > now_ms {
    now_ms
  } else {
    target_ms
  }
}

///|
fn find_box(boxes : Array[HitBox], entity_id : Int32) -> HitBox? {
  for b in boxes {
    if b.entity_id == entity_id {
      return Some(b)
    }
  }
  None
}

///|
/// Sample an entity's interpolated hitbox at `target_ms` (clamped relative to
/// `now_ms`). Returns `None` if no history covers the entity.
pub fn LagCompHistory::sample_box(
  self : LagCompHistory,
  entity_id : Int32,
  target_ms : Int64,
  now_ms : Int64,
) -> HitBox? {
  let n = self.frames.length()
  if n == 0 {
    return None
  }
  let t = self.clamp_time(target_ms, now_ms)
  if t <= self.frames[0].time_ms {
    return find_box(self.frames[0].boxes, entity_id)
  }
  if t >= self.frames[n - 1].time_ms {
    return find_box(self.frames[n - 1].boxes, entity_id)
  }
  for i = 0; i < n - 1; i = i + 1 {
    let f0 = self.frames[i]
    let f1 = self.frames[i + 1]
    if t >= f0.time_ms && t <= f1.time_ms {
      match (find_box(f0.boxes, entity_id), find_box(f1.boxes, entity_id)) {
        (Some(b0), Some(b1)) => {
          let dt = (f1.time_ms - f0.time_ms).to_double()
          let alpha = if dt > 1.0e-9 {
            (t - f0.time_ms).to_double() / dt
          } else {
            0.0
          }
          return Some({
            entity_id,
            x: b0.x + alpha * (b1.x - b0.x),
            y: b0.y + alpha * (b1.y - b0.y),
            z: b0.z + alpha * (b1.z - b0.z),
            radius: b0.radius + alpha * (b1.radius - b0.radius),
          })
        }
        (Some(b0), None) => return Some(b0)
        (None, Some(b1)) => return Some(b1)
        (None, None) => return None
      }
    }
  }
  None
}

///|
/// Test whether point `(ox, oy, oz)` hits `entity_id` at rewound timestamp
/// `target_ms` (clamped to `max_rewind_ms` before `now_ms`).
pub fn LagCompHistory::check_hit(
  self : LagCompHistory,
  entity_id : Int32,
  target_ms : Int64,
  now_ms : Int64,
  ox : Double,
  oy : Double,
  oz : Double,
) -> Bool {
  match self.sample_box(entity_id, target_ms, now_ms) {
    None => false
    Some(b) => {
      let dx = ox - b.x
      let dy = oy - b.y
      let dz = oz - b.z
      dx * dx + dy * dy + dz * dz <= b.radius * b.radius
    }
  }
}

///|
/// Per-client baseline tracker that emits tailored variable-length delta
/// snapshots relative to each client's latest acknowledged sequence number.
#derive(Debug)
pub(all) struct ServerReplicator {
  max_history : Int32
  snapshots : Map[Int32, Bytes]
  order : Array[Int32]
  client_acks : Map[Int32, Int32]
}

///|
/// Create a `ServerReplicator` retaining `max_history` recent world snapshots.
pub fn ServerReplicator::new(max_history~ : Int32 = 32) -> ServerReplicator {
  let mh = if max_history > 0 { max_history } else { 1 }
  { max_history: mh, snapshots: Map([]), order: [], client_acks: Map([]), }
}

///|
/// Register a connected client with no acknowledged baseline yet (`-1`).
pub fn ServerReplicator::add_client(
  self : ServerReplicator,
  client_id : Int32,
) -> Unit {
  self.client_acks[client_id] = -1
}

///|
/// Unregister a disconnected client.
pub fn ServerReplicator::remove_client(
  self : ServerReplicator,
  client_id : Int32,
) -> Unit {
  self.client_acks.remove(client_id)
}

///|
/// Store authoritative world snapshot `data` under `seq`, pruning oldest entry
/// once `max_history` is exceeded.
pub fn ServerReplicator::record_snapshot(
  self : ServerReplicator,
  seq : Int32,
  data : Bytes,
) -> Unit {
  self.snapshots[seq] = data
  self.order.push(seq)
  while self.order.length() > self.max_history {
    let old = self.order.remove(0)
    self.snapshots.remove(old)
  }
}

///|
/// Advance a client's acknowledged baseline sequence monotonically.
pub fn ServerReplicator::ack_client(
  self : ServerReplicator,
  client_id : Int32,
  ack_seq : Int32,
) -> Unit {
  match self.client_acks.get(client_id) {
    Some(prev) => if ack_seq > prev { self.client_acks[client_id] = ack_seq }
    None => self.client_acks[client_id] = ack_seq
  }
}

///|
/// Build a delta packet for `client_id` targeting `target_seq`.
/// Returns `(base_seq, payload)` where `base_seq == -1` indicates a full
/// snapshot (when the client has no valid retained baseline).
pub fn ServerReplicator::build_delta(
  self : ServerReplicator,
  client_id : Int32,
  target_seq : Int32,
) -> (Int32, Bytes)? {
  match self.snapshots.get(target_seq) {
    None => None
    Some(curr) => {
      let ack = self.client_acks.get(client_id).unwrap_or(-1)
      if ack < 0 {
        return Some((-1, curr))
      }
      match self.snapshots.get(ack) {
        Some(base) => Some((ack, var_delta_encode(base, curr)))
        None => Some((-1, curr))
      }
    }
  }
}
