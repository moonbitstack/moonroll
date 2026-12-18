///|
/// Zero-copy shared-memory rollback `Transport` backed by `moonsync/shm::ShmRing`.
pub struct ShmTransport {
  ring : @shm.ShmRing
}

///|
/// Create a `ShmTransport` with `capacity` queued frames of up to `slot_bytes` each.
pub fn ShmTransport::new(
  capacity~ : Int32 = 64,
  slot_bytes~ : Int32 = 1024,
) -> ShmTransport raise @moonsync.SyncError {
  { ring: @shm.ShmRing::new(capacity~, slot_bytes~), }
}

///|
/// Serialize `(peer, payload)` into the shared ring slot; messages that do
/// not fit are dropped rather than blocking the simulation.
pub impl @spec.Transport for ShmTransport with fn send(self, peer, payload) {
  let buf = @buffer.Buffer(capacity=4 + payload.length())
  buf.write_int_le(peer)
  buf.write_bytesview(payload[:])
  ignore(self.ring.try_push(buf.to_bytes()[:]))
}

///|
/// Drain queued messages from the shared ring as `(peer, payload)` pairs.
pub impl @spec.Transport for ShmTransport with fn recv(self) {
  let out : Array[(Int32, Bytes)] = []
  while true {
    match self.ring.try_pop() {
      Some(raw) =>
        if raw.length() >= 4 {
          let peer = raw[0].to_int() |
            (raw[1].to_int() << 8) |
            (raw[2].to_int() << 16) |
            (raw[3].to_int() << 24)
          out.push((peer, raw[4:].to_owned()))
        }
      None => break
    }
  }
  out
}

///|
/// Close the underlying shared-memory ring; further sends are dropped.
pub impl @moonsync.Closable for ShmTransport with fn close_sync(self) {
  self.ring.close()
}
