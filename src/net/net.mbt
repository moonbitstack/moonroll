///|
/// Encode an `InputPacket` on the wire: one byte player id, four bytes
/// little-endian frame, then the raw input bytes.
pub fn encode_input_packet(pkt : @spec.InputPacket) -> Bytes {
  let out : Array[Byte] = []
  out.push((pkt.player & 0xFF).to_byte())
  out.push((pkt.frame & 0xFF).to_byte())
  out.push(((pkt.frame >> 8) & 0xFF).to_byte())
  out.push(((pkt.frame >> 16) & 0xFF).to_byte())
  out.push(((pkt.frame >> 24) & 0xFF).to_byte())
  for i = 0; i < pkt.input.length(); i = i + 1 {
    out.push(pkt.input[i])
  }
  Bytes::from_array(out)
}

///|
/// Decode an `InputPacket` from wire bytes. Returns an error when the buffer
/// is shorter than the five-byte header.
pub fn decode_input_packet(
  data : BytesView,
) -> Result[@spec.InputPacket, String] {
  if data.length() < 5 {
    return Err("Packet too short")
  }
  let player = data[0].to_int()
  let frame = data[1].to_int() |
    (data[2].to_int() << 8) |
    (data[3].to_int() << 16) |
    (data[4].to_int() << 24)
  let input_bytes : Array[Byte] = []
  for i = 5; i < data.length(); i = i + 1 {
    input_bytes.push(data[i])
  }
  Ok({ player, frame, input: Bytes::from_array(input_bytes), })
}

///|
/// In-memory `Transport` that queues sent payloads and drains them on `recv`.
#derive(Eq, Debug)
pub(all) struct LoopbackTransport {
  inbox : Array[(Int32, Bytes)]
}

///|
/// Create an empty loopback transport.
pub fn LoopbackTransport::new() -> LoopbackTransport {
  { inbox: [], }
}

///|
/// Queue a payload for the peer; `recv` returns and clears all queued pairs.
pub impl @spec.Transport for LoopbackTransport with fn send(self, peer, payload) {
  self.inbox.push((peer, payload))
}

///|
/// Drain every queued `(peer, payload)` pair and clear the inbox.
pub impl @spec.Transport for LoopbackTransport with fn recv(self) {
  let out = self.inbox.copy()
  self.inbox.clear()
  out
}
