// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Framing mode selected for a QUIC rollback wire packet: RFC 9221 unreliable
/// `DATAGRAM` for per-frame input ticks, or reliable `STREAM` for full
/// snapshots and resync payloads.
#derive(Eq, Debug)
pub(all) enum QuicMode {
  Datagram
  Stream(UInt64)
}

///|
/// `@spec.Transport` adapter backed by `moonquic/frame` wire encoding.
///
/// Small input payloads (up to `max_datagram` bytes) are framed as QUIC
/// unreliable `DATAGRAM` frames; larger payloads and explicit `send_reliable`
/// calls fall back to sequential QUIC `STREAM` frames on `stream_id`.
pub struct QuicTransport {
  max_datagram : Int32
  stream_id : UInt64
  mut stream_offset : UInt64
  mut sent_datagrams : Int32
  mut sent_streams : Int32
  outbox : Array[(Int32, Bytes)]
  inbox : Array[(Int32, Bytes)]
}

///|
/// Create a QUIC rollback transport with the given datagram MTU threshold
/// (default 1200 bytes, matching QUIC initial MTU) and snapshot stream id.
pub fn QuicTransport::new(
  max_datagram~ : Int32 = 1200,
  stream_id~ : UInt64 = 0UL,
) -> QuicTransport {
  let limit = if max_datagram > 0 { max_datagram } else { 1200 }
  {
    max_datagram: limit,
    stream_id,
    stream_offset: 0UL,
    sent_datagrams: 0,
    sent_streams: 0,
    outbox: [],
    inbox: [],
  }
}

///|
/// Encode a rollback payload into a QUIC wire frame: `DATAGRAM` when
/// `!reliable` and `payload.length() <= max_datagram`, otherwise `STREAM`.
pub fn QuicTransport::encode_frame(
  self : QuicTransport,
  payload : Bytes,
  reliable~ : Bool = false,
) -> Bytes {
  if !reliable && payload.length() <= self.max_datagram {
    self.sent_datagrams += 1
    @qframe.encode(@qframe.Frame::Datagram(data=payload))
  } else {
    let offset = self.stream_offset
    self.stream_offset = offset + payload.length().to_uint64()
    self.sent_streams += 1
    @qframe.encode(
      @qframe.Frame::Stream(id=self.stream_id, offset~, fin=false, data=payload),
    )
  }
}

///|
/// Decode a QUIC `DATAGRAM` or `STREAM` wire frame back into `(mode, payload)`.
pub fn decode_frame(wire : BytesView) -> Result[(QuicMode, Bytes), String] {
  let (frame, consumed) = @qframe.decode(wire) catch {
    e => return Err(e.to_string())
  }
  if consumed != wire.length() {
    return Err("trailing bytes after QUIC frame")
  }
  match frame {
    @qframe.Frame::Datagram(data~) => Ok((QuicMode::Datagram, data))
    @qframe.Frame::Stream(id~, data~, ..) => Ok((QuicMode::Stream(id), data))
    _ => Err("unexpected QUIC frame kind for rollback transport")
  }
}

///|
/// Queue a payload over the reliable QUIC `STREAM` lane (for state snapshots
/// and resynchronization frames).
pub fn QuicTransport::send_reliable(
  self : QuicTransport,
  peer : Int32,
  payload : Bytes,
) -> Unit {
  let wire = self.encode_frame(payload, reliable=true)
  self.outbox.push((peer, wire))
}

///|
/// Drain all encoded QUIC wire frames waiting to be transmitted to peers.
pub fn QuicTransport::drain_wire(self : QuicTransport) -> Array[(Int32, Bytes)] {
  let out = self.outbox.copy()
  self.outbox.clear()
  out
}

///|
/// Decode a received QUIC wire frame from `peer` and enqueue its payload into
/// the transport inbox for `@spec.Transport::recv`.
pub fn QuicTransport::deliver(
  self : QuicTransport,
  peer : Int32,
  wire : BytesView,
) -> Result[QuicMode, String] {
  match decode_frame(wire) {
    Ok((mode, payload)) => {
      self.inbox.push((peer, payload))
      Ok(mode)
    }
    Err(msg) => Err(msg)
  }
}

///|
/// Transfer all queued outbound frames from `self` into `remote`, decoding
/// every QUIC frame along the way. Returns the number of delivered frames.
pub fn QuicTransport::transfer_to(
  self : QuicTransport,
  remote : QuicTransport,
  sender_peer : Int32,
) -> Result[Int32, String] {
  let packets = self.drain_wire()
  let mut count = 0
  for pkt in packets {
    match remote.deliver(sender_peer, pkt.1[:]) {
      Ok(_) => count += 1
      Err(msg) => return Err(msg)
    }
  }
  Ok(count)
}

///|
/// Frame a rollback payload as an unreliable QUIC `DATAGRAM` (or fall back to
/// `STREAM` when larger than `max_datagram`) and enqueue it for transmission.
pub impl @spec.Transport for QuicTransport with fn send(self, peer, payload) {
  let wire = self.encode_frame(payload, reliable=false)
  self.outbox.push((peer, wire))
}

///|
/// Drain all delivered `(peer, payload)` pairs and clear the inbox.
pub impl @spec.Transport for QuicTransport with fn recv(self) {
  let out = self.inbox.copy()
  self.inbox.clear()
  out
}
