// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "webrtc datachannel rollback transport handshake and dual-lane delivery" {
  let offerer = @rtc.RtcTransport::new(peer_id=1, is_offerer=true)
  let answerer = @rtc.RtcTransport::new(peer_id=0, is_offerer=false)

  // Complete SCTP association and DCEP channel open exchange
  let setup_count = match @rtc.exchange(offerer, answerer) {
    Ok(n) => n
    Err(msg) => fail("handshake failed: \{msg}")
  }
  assert_true(setup_count > 0)

  // Send rollback input over unreliable channel and snapshot over reliable channel
  let tr_o : &@spec.Transport = offerer
  let tr_a : &@spec.Transport = answerer
  tr_o.send(1, b"\x00\x01\x00\x00\x00\xFF")
  offerer.send_reliable(1, b"snapshot-frame-1")
  tr_a.send(0, b"\x01\x01\x00\x00\x00\x0A")
  assert_eq(offerer.sent_unreliable, 1)
  assert_eq(offerer.sent_reliable, 1)
  assert_eq(answerer.sent_unreliable, 1)

  assert_true(@rtc.exchange(offerer, answerer) is Ok(_))

  let a_got = tr_a.recv()
  assert_eq(a_got.length(), 2)
  assert_eq(a_got[0], (0, b"\x00\x01\x00\x00\x00\xFF"))
  assert_eq(a_got[1], (0, b"snapshot-frame-1"))
  assert_eq(tr_a.recv().length(), 0)

  let o_got = tr_o.recv()
  assert_eq(o_got.length(), 1)
  assert_eq(o_got[0], (1, b"\x01\x01\x00\x00\x00\x0A"))
}

///|
test "webrtc datachannel rejects truncated sctp packet" {
  let peer = @rtc.RtcTransport::new(peer_id=1, is_offerer=false)
  assert_true(peer.receive_sctp(b"\x01\x02"[:]) is Err(_))
}
