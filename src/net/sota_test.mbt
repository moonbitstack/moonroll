///|
test "input bundle roundtrips redundant xor inputs and enforces limits" {
  let bundle : @net.InputBundle = {
    player: 1,
    start_frame: 100,
    ack_frame: 98,
    ack_bits: 0x0000_0000_0000_000BUL,
    inputs: [b"\x01\x02", b"\x01\x03", b"\x01\x03"],
  }
  let wire = @net.encode_bundle(bundle)
  let decoded = @net.decode_bundle(wire)
  assert_eq(decoded, bundle)

  let rejected = try {
    let _ = @net.decode_bundle(wire, max_frames=2)
    false
  } catch {
    @spec.RollError::LimitExceeded(..) => true
    _ => false
  }
  assert_true(rejected)
}

///|
test "checksum packet roundtrips frame and xxhash64" {
  let pkt : @net.ChecksumPacket = { frame: 42, checksum: 0x123456789ABCDEF0UL, }
  let raw = @net.encode_checksum(pkt)
  assert_eq(raw.length(), 13)
  assert_eq(@net.decode_checksum(raw), pkt)
}

///|
test "chaos transport deterministically injects drops and reorders" {
  let inner = @net.LoopbackTransport::new()
  let cfg : @net.ChaosConfig = {
    drop_percent: 25,
    dup_percent: 10,
    reorder_percent: 25,
    seed: 12345UL,
  }
  let chaos = @net.ChaosTransport::wrap(inner, cfg)
  for i = 0; i < 40; i = i + 1 {
    (chaos as &@spec.Transport).send(1, Bytes::from_array([i.to_byte()]))
  }
  chaos.flush_delayed()
  let received = (chaos as &@spec.Transport).recv()
  assert_true(chaos.dropped > 0)
  assert_true(chaos.reordered > 0)
  assert_true(received.length() > 0)
}

///|
test "udp transport routes to registered peers and drops after close" {
  let udp = @net.UdpTransport::new()
  udp.register_peer(1, "127.0.0.1:7001")
  (udp as &@spec.Transport).send(1, b"\xAA\xBB")
  (udp as &@spec.Transport).send(99, b"\xCC")
  let out = udp.drain_outbox()
  assert_eq(out.length(), 1)
  assert_eq(out[0].0, "127.0.0.1:7001")
  assert_eq(out[0].1, b"\xAA\xBB")
  udp.deliver(1, b"\x11\x22")
  let rec = (udp as &@spec.Transport).recv()
  assert_eq(rec.length(), 1)
  assert_eq(rec[0].1, b"\x11\x22")
  (udp as &@moonsync.Closable).close_sync()
  assert_true(udp.is_closed())
  (udp as &@spec.Transport).send(1, b"\xDD")
  assert_eq(udp.drain_outbox().length(), 0)
}
