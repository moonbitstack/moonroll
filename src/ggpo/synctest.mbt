///|
/// Fingerprint a state image with xxhash64 (`seed = 0`), the digest used by
/// snapshots and SyncTest.
pub fn state_checksum(data : BytesView) -> UInt64 {
  @xxhash.xxhash(data, kind=@xxhash.Kind::Xxh64, seed=0UL)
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
