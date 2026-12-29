///|
/// A deterministic simulation state image stored for one frame, with its
/// xxhash64 fingerprint for SyncTest checks.
#derive(Eq, Debug)
pub(all) struct Snapshot {
  frame : Int32
  data : Bytes
  checksum : UInt64
}

///|
/// One player's input for one frame as carried over a transport.
#derive(Eq, Debug)
pub(all) struct InputPacket {
  player : Int32
  frame : Int32
  input : Bytes
}

///|
/// Structured errors returned by rollback wire codecs, configuration checks,
/// and bounded replication decoders.
#derive(Eq, Debug)
pub(all) suberror RollError {
  TooShort
  Malformed(String)
  Overflow(String)
  LimitExceeded(limit~ : Int32, actual~ : Int32)
  OutOfWindow(frame~ : Int32, confirmed~ : Int32)
  Disconnected
}

///|
/// Events emitted by a rollback session for pacing, desync alerts, and
/// connection health handling.
#derive(Eq, Debug)
pub(all) enum SessionEvent {
  WaitRecommendation(Int32)
  DesyncDetected(frame~ : Int32, ours~ : UInt64, remote~ : UInt64)
  PeerDisconnected(Int32)
  RollbackFrozen(confirmed~ : Int32, current~ : Int32)
}

///|
/// The deterministic simulation contract a host implements for rollback:
/// `save` returns a byte image, `load` restores it, and `step` advances one
/// frame from one input slice per player.
pub(open) trait SimState {
  fn save(Self) -> Bytes
  fn load(Self, Bytes) -> Unit
  fn step(Self, Array[Bytes]) -> Unit
}

///|
/// The carrier contract: send a payload to a peer and drain received
/// `(peer, payload)` messages.
pub(open) trait Transport {
  fn send(Self, Int32, Bytes) -> Unit
  fn recv(Self) -> Array[(Int32, Bytes)]
}

///|
/// Open typed codec contract for player inputs carried over the wire.
pub(open) trait InputCodec {
  fn encode(Self) -> Bytes
  fn decode(BytesView) -> Self raise RollError
}

///|
/// Open typed codec contract for state snapshots carried over the wire.
pub(open) trait SnapshotCodec {
  fn encode(Self) -> Bytes
  fn decode(BytesView) -> Self raise RollError
}
