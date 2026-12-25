// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "quic datagram framing roundtrip and stream fallback" {
  let a = @quic.QuicTransport::new(max_datagram=8, stream_id=4UL)
  let b = @quic.QuicTransport::new(max_datagram=8, stream_id=4UL)
  let small : Bytes = b"\x01\x02\x03\x04\x05"
  let large : Bytes = b"\x10\x11\x12\x13\x14\x15\x16\x17\x18\x19"

  // Send small payload through Transport trait (datagram path)
  let tr : &@spec.Transport = a
  tr.send(1, small)
  assert_eq(a.sent_datagrams, 1)
  assert_eq(a.sent_streams, 0)

  // Send large payload (automatic stream fallback) and explicit reliable snapshot
  tr.send(1, large)
  a.send_reliable(1, b"\xAA\xBB")
  assert_eq(a.sent_datagrams, 1)
  assert_eq(a.sent_streams, 2)
  assert_eq(a.stream_offset, 12UL)

  let wires = a.drain_wire()
  assert_eq(wires.length(), 3)
  assert_eq(
    @quic.decode_frame(wires[0].1[:]),
    Ok((@quic.QuicMode::Datagram, small)),
  )
  assert_eq(
    @quic.decode_frame(wires[1].1[:]),
    Ok((@quic.QuicMode::Stream(4UL), large)),
  )
  assert_eq(
    @quic.decode_frame(wires[2].1[:]),
    Ok((@quic.QuicMode::Stream(4UL), b"\xAA\xBB")),
  )

  // Deliver to remote peer and verify Transport::recv order and payloads
  for w in wires {
    assert_true(b.deliver(0, w.1[:]) is Ok(_))
  }
  let got = (b : &@spec.Transport).recv()
  assert_eq(got.length(), 3)
  assert_eq(got[0], (0, small))
  assert_eq(got[1], (0, large))
  assert_eq(got[2], (0, b"\xAA\xBB"))
  assert_eq((b : &@spec.Transport).recv().length(), 0)
}

///|
test "quic transfer_to and malformed frame rejection" {
  let a = @quic.QuicTransport::new()
  let b = @quic.QuicTransport::new()
  (a : &@spec.Transport).send(1, b"tick-42")
  assert_eq(a.transfer_to(b, 0), Ok(1))
  assert_eq((b : &@spec.Transport).recv(), [(0, b"tick-42")])
  assert_true(@quic.decode_frame(b""[:]) is Err(_))
  // Reject frames with trailing garbage bytes
  let valid = a.encode_frame(b"hi")
  let extra : Array[Byte] = []
  for i = 0; i < valid.length(); i = i + 1 {
    extra.push(valid[i])
  }
  extra.push(b'\x00')
  assert_true(@quic.decode_frame(Bytes::from_array(extra)[:]) is Err(_))
}
