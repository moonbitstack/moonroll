///|
/// Locate the index of the first differing byte between two snapshot images.
/// Returns `-1` when both views are byte-for-byte identical.
pub fn first_diff_offset(a : BytesView, b : BytesView) -> Int32 {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  for i = 0; i < n; i = i + 1 {
    if a[i] != b[i] {
      return i
    }
  }
  if a.length() != b.length() {
    n
  } else {
    -1
  }
}

///|
/// A two-or-more-player deterministic rollback session backed by fixed-capacity
/// `SnapshotRing` and `InputQueue` buffers (zero unbounded map growth),
/// confirmed-frame checksum tracking, disconnect detection, and spectator queue.
#derive(Debug)
pub(all) struct RollbackSession {
  num_players : Int32
  max_rollback : Int32
  input_delay : Int32
  checksum_interval : Int32
  mut current_frame : Int32
  mut confirmed_frame : Int32
  mut rollback_count : Int32
  snapshots : SnapshotRing
  inputs : InputQueue
  last_confirmed : Array[Bytes]
  peer_last_frame : Array[Int32]
  peer_last_seen_ms : Array[Int64]
  peer_disconnected : Array[Bool]
  events : Array[@spec.SessionEvent]
  spectator_queue : Array[(Int32, Bytes)]
  timesync : TimeSync
}

///|
/// Create a session. Defaults: two players, a 16-frame rollback window, no
/// input delay and a one-byte input size.
pub fn RollbackSession::new(
  num_players~ : Int32 = 2,
  max_rollback~ : Int32 = 16,
  input_delay~ : Int32 = 0,
  input_size~ : Int32 = 1,
  checksum_interval~ : Int32 = 30,
) -> RollbackSession {
  let n = if num_players > 0 { num_players } else { 1 }
  let mr = if max_rollback > 0 { max_rollback } else { 1 }
  let cap = mr + 8
  let in_cap = mr + input_delay + 16
  let empty = Bytes::make(if input_size > 0 { input_size } else { 1 }, b'\x00')
  let last_confirmed = Array::make(n, empty)
  {
    num_players: n,
    max_rollback: mr,
    input_delay: if input_delay >= 0 {
      input_delay
    } else {
      0
    },
    checksum_interval: if checksum_interval >= 0 {
      checksum_interval
    } else {
      0
    },
    current_frame: 0,
    confirmed_frame: -1,
    rollback_count: 0,
    snapshots: SnapshotRing::new(cap~),
    inputs: InputQueue::new(num_players=n, cap=in_cap, input_size~),
    last_confirmed,
    peer_last_frame: Array::make(n, -1),
    peer_last_seen_ms: Array::make(n, 0L),
    peer_disconnected: Array::make(n, false),
    events: [],
    spectator_queue: [],
    timesync: TimeSync::new(),
  }
}

///|
/// Create a session from a validated `@spec.RollConfig`.
pub fn RollbackSession::from_config(
  cfg : @spec.RollConfig,
) -> RollbackSession raise @spec.RollError {
  cfg.validate()
  RollbackSession::new(
    num_players=cfg.num_players,
    max_rollback=cfg.max_rollback,
    input_delay=cfg.input_delay,
    input_size=cfg.input_size,
    checksum_interval=cfg.checksum_interval,
  )
}

///|
/// Returns `true` when advancing further would exceed `max_rollback` unconfirmed
/// frames behind `current_frame`.
pub fn RollbackSession::is_frozen(self : RollbackSession) -> Bool {
  self.current_frame - self.confirmed_frame > self.max_rollback
}

///|
/// Drain all queued session events since the last drain.
pub fn RollbackSession::drain_events(
  self : RollbackSession,
) -> Array[@spec.SessionEvent] {
  let out = self.events.copy()
  self.events.clear()
  out
}

///|
/// Drain buffered confirmed-frame inputs for read-only spectators.
pub fn RollbackSession::drain_spectator_frames(
  self : RollbackSession,
) -> Array[(Int32, Bytes)] {
  let out = self.spectator_queue.copy()
  self.spectator_queue.clear()
  out
}

///|
/// Retrieve a stored snapshot for `frame`, if still inside the ring window.
pub fn RollbackSession::confirmed_snapshot(
  self : RollbackSession,
  frame : Int32,
) -> @spec.Snapshot? {
  self.snapshots.get(frame)
}

///|
/// Save a snapshot for the current frame, record the local input, predict
/// missing inputs from each player's last confirmed value, step the state,
/// advance the frame and return the post-step xxhash64 digest.
pub fn RollbackSession::advance_frame(
  self : RollbackSession,
  state : &@spec.SimState,
  local_player : Int32,
  local_input : Bytes,
) -> UInt64 {
  let f = self.current_frame
  let snap_bytes = state.save()
  let csum = state_checksum(snap_bytes)
  let _ = self.snapshots.put(
    { frame: f, data: snap_bytes, checksum: csum, },
    confirmed_frame=self.confirmed_frame,
  )

  let target_f = f + self.input_delay
  self.inputs.set(target_f, local_player, local_input, confirmed=true)
  if local_player >= 0 && local_player < self.num_players {
    self.last_confirmed[local_player] = local_input
  }

  let step_inputs = self.inputs.frame_inputs(f)
  state.step(step_inputs)
  self.current_frame += 1
  self.confirmed_frame = self.inputs.advance_confirmed(self.current_frame - 1)
  if self.confirmed_frame == f && f >= 0 {
    self.spectator_queue.push((f, snap_bytes))
  }
  state_checksum(state.save())
}

///|
/// Deliver a remote player's input for `frame`. Returns `false` when the
/// frame is still ahead (or the snapshot was overwritten/pruned) or when the
/// input matches the prediction; otherwise reloads that snapshot, replays up
/// to the current frame, increments `rollback_count` and returns `true`.
pub fn RollbackSession::on_remote_input(
  self : RollbackSession,
  state : &@spec.SimState,
  player : Int32,
  frame : Int32,
  remote_input : Bytes,
) -> Bool {
  if player < 0 || player >= self.num_players || frame < 0 {
    return false
  }
  let predicted = self.inputs.get_or_predict(frame, player)
  self.inputs.set(frame, player, remote_input, confirmed=true)
  self.last_confirmed[player] = remote_input
  if frame > self.peer_last_frame[player] {
    self.peer_last_frame[player] = frame
  }

  let prev_confirmed = self.confirmed_frame
  self.confirmed_frame = self.inputs.advance_confirmed(self.current_frame - 1)
  if self.confirmed_frame > prev_confirmed && frame >= 0 {
    match self.snapshots.get(self.confirmed_frame) {
      Some(s) => self.spectator_queue.push((s.frame, s.data))
      None => ()
    }
  }

  if frame >= self.current_frame {
    return false
  }
  if self.current_frame - frame > self.max_rollback {
    return false
  }
  if predicted == remote_input {
    return false
  }
  match self.snapshots.get(frame) {
    None => false
    Some(snap) => {
      state.load(snap.data)
      for f = frame; f < self.current_frame; f = f + 1 {
        let sbytes = state.save()
        let _ = self.snapshots.put(
          { frame: f, data: sbytes, checksum: state_checksum(sbytes), },
          confirmed_frame=self.confirmed_frame,
        )
        let step_inputs = self.inputs.frame_inputs(f)
        state.step(step_inputs)
      }
      self.rollback_count += 1
      true
    }
  }
}

///|
/// Verify a remote peer's confirmed-frame checksum against our stored snapshot.
/// Returns `true` when matching or unavailable; emits `DesyncDetected` and
/// returns `false` on mismatch.
pub fn RollbackSession::on_remote_checksum(
  self : RollbackSession,
  frame : Int32,
  remote_sum : UInt64,
) -> Bool {
  match self.snapshots.get(frame) {
    None => true
    Some(local_snap) =>
      if local_snap.checksum == remote_sum {
        true
      } else {
        self.events.push(
          @spec.SessionEvent::DesyncDetected(
            frame~,
            ours=local_snap.checksum,
            remote=remote_sum,
          ),
        )
        false
      }
  }
}

///|
/// Update peer liveness and feed the Rift frame advantage estimator.
pub fn RollbackSession::record_remote_progress(
  self : RollbackSession,
  peer : Int32,
  remote_frame : Int32,
  now_ms : Int64,
  rtt_frames~ : Double = 0.0,
) -> Unit {
  if peer < 0 || peer >= self.num_players {
    return
  }
  self.peer_last_frame[peer] = remote_frame
  self.peer_last_seen_ms[peer] = now_ms
  self.peer_disconnected[peer] = false
  self.timesync.record(self.current_frame, remote_frame, rtt_frames~)
  let wait = self.timesync.recommend_wait()
  if wait > 0 {
    self.events.push(@spec.SessionEvent::WaitRecommendation(wait))
  }
}

///|
/// Check all peers for silence exceeding `timeout_ms` relative to `now_ms`.
/// Emits `PeerDisconnected` once per newly timed-out peer.
pub fn RollbackSession::check_disconnects(
  self : RollbackSession,
  now_ms : Int64,
  timeout_ms~ : Int64 = 3000L,
) -> Array[Int32] {
  let dropped : Array[Int32] = []
  for p = 0; p < self.num_players; p = p + 1 {
    if !self.peer_disconnected[p] &&
      self.peer_last_seen_ms[p] > 0L &&
      now_ms - self.peer_last_seen_ms[p] >= timeout_ms {
      self.peer_disconnected[p] = true
      self.events.push(@spec.SessionEvent::PeerDisconnected(p))
      dropped.push(p)
    }
  }
  dropped
}
