///|
/// Create a rollback session through the root facade. Defaults match
/// `@ggpo.RollbackSession::new`: two players, 16-frame rollback window, no
/// input delay and one-byte inputs.
pub fn new_session(
  num_players~ : Int32 = 2,
  max_rollback~ : Int32 = 16,
  input_delay~ : Int32 = 0,
  input_size~ : Int32 = 1,
) -> @ggpo.RollbackSession {
  @ggpo.RollbackSession::new(
    num_players~,
    max_rollback~,
    input_delay~,
    input_size~,
  )
}

///|
/// Fingerprint a state image with xxhash64 (shortcut for `@ggpo.state_checksum`).
pub fn checksum(data : BytesView) -> UInt64 {
  @ggpo.state_checksum(data)
}

///|
/// Encode a snapshot delta with XOR + zero-run RLE (shortcut for `@repl.delta_encode`).
pub fn delta_encode(prev : Bytes, curr : Bytes) -> Bytes {
  @repl.delta_encode(prev, curr)
}

///|
/// Decode a snapshot delta produced by `delta_encode` (shortcut for `@repl.delta_decode`).
pub fn delta_decode(prev : Bytes, delta : Bytes) -> Bytes {
  @repl.delta_decode(prev, delta)
}

///|
/// Run SyncTest determinism verification over frames using a fresh runner
/// with the given `check_distance` (default four).
pub fn synctest(
  state : &@spec.SimState,
  frames : Array[Array[Bytes]],
  check_distance~ : Int32 = 4,
) -> Bool {
  @ggpo.SyncTestRunner::new(check_distance~).run_check(state, frames)
}
