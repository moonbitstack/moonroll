///|
#derive(Eq, Debug)
pub(all) struct Snapshot {
  frame : Int32
  data : Bytes
  checksum : UInt64
}

///|
#derive(Eq, Debug)
pub(all) struct InputPacket {
  player : Int32
  frame : Int32
  input : Bytes
}

///|
pub(open) trait SimState {
  fn save(Self) -> Bytes
  fn load(Self, Bytes) -> Unit
  fn step(Self, Array[Bytes]) -> Unit
}

///|
pub(open) trait Transport {
  fn send(Self, Int32, Bytes) -> Unit
  fn recv(Self) -> Array[(Int32, Bytes)]
}
