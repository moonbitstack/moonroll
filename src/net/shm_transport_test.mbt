///|
test "ShmTransport matches LoopbackTransport parity and Closable" {
  let shm = try! @net.ShmTransport::new(capacity=16, slot_bytes=256)
  let lb = @net.LoopbackTransport::new()
  let pkt1 = @net.encode_input_packet({
    player: 1,
    frame: 7,
    input: b"\xaa\xbb",
  })
  let pkt2 = @net.encode_input_packet({
    player: 2,
    frame: 8,
    input: b"\xcc\xdd",
  })
  @spec.Transport::send(shm, 1, pkt1)
  @spec.Transport::send(shm, 2, pkt2)
  @spec.Transport::send(lb, 1, pkt1)
  @spec.Transport::send(lb, 2, pkt2)
  assert_eq(@spec.Transport::recv(shm), @spec.Transport::recv(lb))
  assert_eq(@spec.Transport::recv(shm), [])
  @moonsync.Closable::close_sync(shm)
  @spec.Transport::send(shm, 1, pkt1)
  assert_eq(@spec.Transport::recv(shm), [])
}
