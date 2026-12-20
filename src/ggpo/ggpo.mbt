///|
/// Fingerprint a state image with xxhash64 (`seed = 0`), the digest used by
/// snapshots and SyncTest.
pub fn state_checksum(data : BytesView) -> UInt64 {
  @xxhash.xxhash(data, kind=@xxhash.Kind::Xxh64, seed=0UL)
}

///|
/// A two-or-more-player rollback session: input prediction, delayed local
/// input, bounded snapshot ring and replay from a mispredicted frame.
#derive(Debug)
pub(all) struct RollbackSession {
  num_players : Int32
  max_rollback : Int32
  input_delay : Int32
  mut current_frame : Int32
  mut rollback_count : Int32
  snapshots : Map[Int32, @spec.Snapshot]
  inputs : Map[Int32, Array[Bytes?]]
  last_confirmed : Array[Bytes]
}

///|
/// Create a session. Defaults: two players, a 16-frame rollback window, no
/// input delay and a one-byte input size.
pub fn RollbackSession::new(
  num_players~ : Int32 = 2,
  max_rollback~ : Int32 = 16,
  input_delay~ : Int32 = 0,
  input_size~ : Int32 = 1,
) -> RollbackSession {
  let last_confirmed : Array[Bytes] = []
  let empty = Bytes::make(input_size, b'\x00')
  for _p = 0; _p < num_players; _p = _p + 1 {
    last_confirmed.push(empty)
  }
  {
    num_players,
    max_rollback,
    input_delay,
    current_frame: 0,
    rollback_count: 0,
    snapshots: Map([]),
    inputs: Map([]),
    last_confirmed,
  }
}

///|
fn RollbackSession::ensure_frame_inputs(
  self : RollbackSession,
  frame : Int32,
) -> Array[Bytes?] {
  match self.inputs.get(frame) {
    Some(arr) => arr
    None => {
      let arr : Array[Bytes?] = Array::make(self.num_players, None)
      self.inputs[frame] = arr
      arr
    }
  }
}

///|
fn RollbackSession::get_input_for_frame(
  self : RollbackSession,
  frame : Int32,
  player : Int32,
) -> Bytes {
  match self.inputs.get(frame) {
    Some(arr) =>
      match arr[player] {
        Some(b) => b
        None => self.last_confirmed[player]
      }
    None => self.last_confirmed[player]
  }
}

///|
/// Save a snapshot for the current frame, record the local input, predict
/// missing inputs from each player's last confirmed value, step the state,
/// advance the frame, prune outside the rollback window and return the
/// post-step xxhash64 digest.
pub fn RollbackSession::advance_frame(
  self : RollbackSession,
  state : &@spec.SimState,
  local_player : Int32,
  local_input : Bytes,
) -> UInt64 {
  let f = self.current_frame
  let snap_bytes = state.save()
  let csum = state_checksum(snap_bytes)
  self.snapshots[f] = { frame: f, data: snap_bytes, checksum: csum, }

  let target_f = f + self.input_delay
  let row = self.ensure_frame_inputs(target_f)
  row[local_player] = Some(local_input)
  self.last_confirmed[local_player] = local_input

  let step_inputs : Array[Bytes] = []
  for p = 0; p < self.num_players; p = p + 1 {
    step_inputs.push(self.get_input_for_frame(f, p))
  }
  state.step(step_inputs)
  self.current_frame += 1
  // Prune old snapshots outside rollback window
  let prune_before = self.current_frame - self.max_rollback - 1
  if prune_before >= 0 {
    self.snapshots.remove(prune_before)
    self.inputs.remove(prune_before)
  }
  state_checksum(state.save())
}

///|
/// Deliver a remote player's input for `frame`. Returns `false` when the
/// frame is still ahead (or the snapshot was pruned) or when the input
/// matches the prediction; otherwise reloads that snapshot, replays up to
/// the current frame, increments `rollback_count` and returns `true`.
pub fn RollbackSession::on_remote_input(
  self : RollbackSession,
  state : &@spec.SimState,
  player : Int32,
  frame : Int32,
  remote_input : Bytes,
) -> Bool {
  let predicted = self.get_input_for_frame(frame, player)
  let row = self.ensure_frame_inputs(frame)
  row[player] = Some(remote_input)
  self.last_confirmed[player] = remote_input

  if frame >= self.current_frame {
    return false
  }
  if predicted == remote_input {
    return false
  }
  // Misprediction: load snapshot at `frame` and re-simulate up to `current_frame`
  match self.snapshots.get(frame) {
    None => false
    Some(snap) => {
      state.load(snap.data)
      for f = frame; f < self.current_frame; f = f + 1 {
        let sbytes = state.save()
        self.snapshots[f] = {
          frame: f,
          data: sbytes,
          checksum: state_checksum(sbytes),
        }
        let step_inputs : Array[Bytes] = []
        for p = 0; p < self.num_players; p = p + 1 {
          step_inputs.push(self.get_input_for_frame(f, p))
        }
        state.step(step_inputs)
      }
      self.rollback_count += 1
      true
    }
  }
}

///|
/// SyncTest configuration: how many frames back each replay comparison runs.
#derive(Eq, Debug)
pub(all) struct SyncTestRunner {
  check_distance : Int32
}

///|
/// Create a SyncTest runner; `check_distance` defaults to four frames.
pub fn SyncTestRunner::new(check_distance~ : Int32 = 4) -> SyncTestRunner {
  { check_distance, }
}

///|
/// Verifies deterministic save/load/step by re-simulating from earlier snapshots
/// and asserting identical xxhash64 checksums. Returns `false` on the first
/// frame whose replayed digest differs from the original run.
pub fn SyncTestRunner::run_check(
  self : SyncTestRunner,
  state : &@spec.SimState,
  frames : Array[Array[Bytes]],
) -> Bool {
  let snaps : Array[Bytes] = []
  let csums : Array[UInt64] = []
  for f = 0; f < frames.length(); f = f + 1 {
    snaps.push(state.save())
    state.step(frames[f])
    let post = state.save()
    csums.push(state_checksum(post))
    if f >= self.check_distance {
      let start = f - self.check_distance
      state.load(snaps[start])
      for k = start; k <= f; k = k + 1 {
        state.step(frames[k])
      }
      let replay_csum = state_checksum(state.save())
      if replay_csum != csums[f] {
        return false
      }
    }
  }
  true
}
