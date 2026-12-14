///|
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
pub fn checksum(data : BytesView) -> UInt64 {
  @ggpo.state_checksum(data)
}

///|
pub fn delta_encode(prev : Bytes, curr : Bytes) -> Bytes {
  @repl.delta_encode(prev, curr)
}

///|
pub fn delta_decode(prev : Bytes, delta : Bytes) -> Bytes {
  @repl.delta_decode(prev, delta)
}

///|
pub fn synctest(
  state : &@spec.SimState,
  frames : Array[Array[Bytes]],
  check_distance~ : Int32 = 4,
) -> Bool {
  @ggpo.SyncTestRunner::new(check_distance~).run_check(state, frames)
}
