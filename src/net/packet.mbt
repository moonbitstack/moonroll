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
/// Redundant sliding-window input bundle carrying multiple consecutive frames
/// plus a 64-bit sliding ACK mask (`ack_frame` + `ack_bits`).
#derive(Eq, Debug)
pub(all) struct InputBundle {
  player : Int32
  start_frame : Int32
  ack_frame : Int32
  ack_bits : UInt64
  inputs : Array[Bytes]
}

///|
/// Encode an `InputBundle` with LEB128 headers and consecutive XOR compression
/// across the carried input frames.
pub fn encode_bundle(bundle : InputBundle) -> Bytes {
  let buf = @buffer.Buffer(capacity=64)
  buf.write_byte(b'\xB1')
  buf.write_byte((bundle.player & 0xFF).to_byte())
  buf.write_int_le(bundle.start_frame)
  buf.write_int_le(bundle.ack_frame)
  buf.write_uint64_le(bundle.ack_bits)
  @leb128.write(buf, bundle.inputs.length().to_uint64())
  let mut prev = b""
  for inp in bundle.inputs {
    @leb128.write(buf, inp.length().to_uint64())
    for i = 0; i < inp.length(); i = i + 1 {
      let base = if i < prev.length() { prev[i].to_int() } else { 0 }
      buf.write_byte((inp[i].to_int() ^ base).to_byte())
    }
    prev = inp
  }
  buf.to_bytes()
}

///|
/// Decode an `InputBundle` with strict packet, frame-count, and input-size
/// limits to guard against malformed payloads.
pub fn decode_bundle(
  data : BytesView,
  max_bytes~ : Int32 = 1400,
  max_frames~ : Int32 = 16,
  max_input_bytes~ : Int32 = 64,
) -> InputBundle raise @spec.RollError {
  if data.length() > max_bytes {
    raise @spec.RollError::LimitExceeded(limit=max_bytes, actual=data.length())
  }
  if data.length() < 18 {
    raise @spec.RollError::TooShort
  }
  if data[0] != b'\xB1' {
    raise @spec.RollError::Malformed("bad bundle magic")
  }
  let player = data[1].to_int()
  let start_frame = data[2].to_int() |
    (data[3].to_int() << 8) |
    (data[4].to_int() << 16) |
    (data[5].to_int() << 24)
  let ack_frame = data[6].to_int() |
    (data[7].to_int() << 8) |
    (data[8].to_int() << 16) |
    (data[9].to_int() << 24)
  let mut ack_bits = 0UL
  for i = 0; i < 8; i = i + 1 {
    ack_bits = ack_bits | (data[10 + i].to_uint64() << (i * 8))
  }
  let (count_u, n0) = @leb128.decode(data, at=18) catch {
    e => raise @spec.RollError::Malformed(e.to_string())
  }
  let pos0 = 18 + n0
  if count_u > max_frames.to_uint64() {
    raise @spec.RollError::LimitExceeded(
      limit=max_frames,
      actual=count_u.to_int(),
    )
  }
  let count = count_u.to_int()
  let inputs : Array[Bytes] = []
  let mut pos = pos0
  let mut prev = b""
  for _k = 0; _k < count; _k = _k + 1 {
    let (len_u, nlen) = @leb128.decode(data, at=pos) catch {
      e => raise @spec.RollError::Malformed(e.to_string())
    }
    let next_pos = pos + nlen
    if len_u > max_input_bytes.to_uint64() {
      raise @spec.RollError::LimitExceeded(
        limit=max_input_bytes,
        actual=len_u.to_int(),
      )
    }
    let len = len_u.to_int()
    if next_pos + len > data.length() {
      raise @spec.RollError::TooShort
    }
    let out = Array::make(len, b'\x00')
    for i = 0; i < len; i = i + 1 {
      let base = if i < prev.length() { prev[i].to_int() } else { 0 }
      out[i] = (data[next_pos + i].to_int() ^ base).to_byte()
    }
    let inp = Bytes::from_array(out)
    inputs.push(inp)
    prev = inp
    pos = next_pos + len
  }
  { player, start_frame, ack_frame, ack_bits, inputs, }
}

///|
/// Periodic confirmed-frame checksum packet used for remote desync detection.
#derive(Eq, Debug)
pub(all) struct ChecksumPacket {
  frame : Int32
  checksum : UInt64
}

///|
/// Encode a `ChecksumPacket` as 13 bytes: magic `0xC1`, LE frame, LE xxhash64.
pub fn encode_checksum(pkt : ChecksumPacket) -> Bytes {
  let buf = @buffer.Buffer(capacity=13)
  buf.write_byte(b'\xC1')
  buf.write_int_le(pkt.frame)
  buf.write_uint64_le(pkt.checksum)
  buf.to_bytes()
}

///|
/// Decode a `ChecksumPacket` produced by `encode_checksum`.
pub fn decode_checksum(
  data : BytesView,
) -> ChecksumPacket raise @spec.RollError {
  if data.length() < 13 {
    raise @spec.RollError::TooShort
  }
  if data[0] != b'\xC1' {
    raise @spec.RollError::Malformed("bad checksum magic")
  }
  let frame = data[1].to_int() |
    (data[2].to_int() << 8) |
    (data[3].to_int() << 16) |
    (data[4].to_int() << 24)
  let mut checksum = 0UL
  for i = 0; i < 8; i = i + 1 {
    checksum = checksum | (data[5 + i].to_uint64() << (i * 8))
  }
  { frame, checksum, }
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

///|
/// Deterministic weak-network fault injection settings for `ChaosTransport`.
#derive(Eq, Debug)
pub(all) struct ChaosConfig {
  drop_percent : Int32
  dup_percent : Int32
  reorder_percent : Int32
  seed : UInt64
}

///|
/// Default chaos configuration: zero faults (passthrough).
pub fn ChaosConfig::default() -> ChaosConfig {
  {
    drop_percent: 0,
    dup_percent: 0,
    reorder_percent: 0,
    seed: 0x9E3779B97F4A7C15UL,
  }
}

///|
/// Deterministic Kleisli decorator wrapping any `&@spec.Transport` to inject
/// reproducible packet drops, duplicates, and reordering.
pub struct ChaosTransport {
  inner : &@spec.Transport
  cfg : ChaosConfig
  mut rng : UInt64
  delayed : Array[(Int32, Bytes)]
  mut dropped : Int32
  mut duplicated : Int32
  mut reordered : Int32
}

///|
/// Wrap `inner` with deterministic weak-network fault injection.
pub fn ChaosTransport::wrap(
  inner : &@spec.Transport,
  cfg : ChaosConfig,
) -> ChaosTransport {
  {
    inner,
    cfg,
    rng: cfg.seed,
    delayed: [],
    dropped: 0,
    duplicated: 0,
    reordered: 0,
  }
}

///|
fn ChaosTransport::next_u64(self : ChaosTransport) -> UInt64 {
  self.rng = self.rng + 0x9E3779B97F4A7C15UL
  let mut z = self.rng
  z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL
  z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL
  z ^ (z >> 31)
}

///|
fn ChaosTransport::roll_pct(self : ChaosTransport, pct : Int32) -> Bool {
  if pct <= 0 {
    return false
  }
  if pct >= 100 {
    return true
  }
  (self.next_u64() % 100UL).to_int() < pct
}

///|
/// Flush any packets held back for reordering into the underlying transport.
pub fn ChaosTransport::flush_delayed(self : ChaosTransport) -> Unit {
  for pkt in self.delayed {
    self.inner.send(pkt.0, pkt.1)
  }
  self.delayed.clear()
}

///|
/// Apply deterministic drop/duplicate/reorder faults before delegating to `inner`.
pub impl @spec.Transport for ChaosTransport with fn send(self, peer, payload) {
  if self.roll_pct(self.cfg.drop_percent) {
    self.dropped += 1
    return
  }
  if self.roll_pct(self.cfg.reorder_percent) {
    self.delayed.push((peer, payload))
    self.reordered += 1
  } else {
    self.inner.send(peer, payload)
    // Release delayed packets behind the newer packet to induce reordering
    self.flush_delayed()
  }
  if self.roll_pct(self.cfg.dup_percent) {
    self.inner.send(peer, payload)
    self.duplicated += 1
  }
}

///|
/// Drain received packets from the underlying transport.
pub impl @spec.Transport for ChaosTransport with fn recv(self) {
  self.inner.recv()
}
