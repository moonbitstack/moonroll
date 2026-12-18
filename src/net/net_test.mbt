///|
test "decode_input_packet rejects short headers" {
  assert_eq(@net.decode_input_packet(b""), Err("Packet too short"))
  assert_eq(
    @net.decode_input_packet(b"\x01\x02\x03\x04"),
    Err("Packet too short"),
  )
}

///|
test "packet codec keeps player, frame and empty input" {
  let pkt : @spec.InputPacket = { player: 2, frame: 0x04030201, input: b"", }
  let raw = @net.encode_input_packet(pkt)
  assert_eq(raw.length(), 5)
  assert_eq(raw, b"\x02\x01\x02\x03\x04")
  assert_eq(@net.decode_input_packet(raw), Ok(pkt))
}

///|
test "loopback transport drains in FIFO order and clears its inbox" {
  let wire = @net.LoopbackTransport::new()
  assert_eq((wire as &@spec.Transport).recv(), [])
  (wire as &@spec.Transport).send(1, b"\xAA")
  (wire as &@spec.Transport).send(2, b"\xBB\xCC")
  let first = (wire as &@spec.Transport).recv()
  assert_eq(first.length(), 2)
  assert_eq(first[0].0, 1)
  assert_eq(first[0].1, b"\xAA")
  assert_eq(first[1].0, 2)
  assert_eq((wire as &@spec.Transport).recv(), [])
}
