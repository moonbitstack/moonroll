///|
priv struct CounterSim {
  mut value : Int32
}

///|
impl @spec.SimState for CounterSim with fn save(self) {
  let b0 = (self.value & 0xFF).to_byte()
  let b1 = ((self.value >> 8) & 0xFF).to_byte()
  let b2 = ((self.value >> 16) & 0xFF).to_byte()
  let b3 = ((self.value >> 24) & 0xFF).to_byte()
  Bytes::from_array([b0, b1, b2, b3])
}

///|
impl @spec.SimState for CounterSim with fn load(self, data) {
  self.value = data[0].to_int() |
    (data[1].to_int() << 8) |
    (data[2].to_int() << 16) |
    (data[3].to_int() << 24)
}

///|
impl @spec.SimState for CounterSim with fn step(self, inputs) {
  for inp in inputs {
    let v = inp[0].to_int()
    self.value += v
  }
}

///|
test "ggpo rollback corrects misprediction to exact truth" {
  // Truth inputs: frame 0: (1, 2), frame 1: (1, 1), frame 2: (2, 3), frame 3: (0, 1) -> sum = 11
  let truth : CounterSim = { value: 0, }
  let truth_frames = [
    [b"\x01", b"\x02"],
    [b"\x01", b"\x01"],
    [b"\x02", b"\x03"],
    [b"\x00", b"\x01"],
  ]
  for f in truth_frames {
    (truth as &@spec.SimState).step(f)
  }
  assert_eq(truth.value, 11)

  // Live session with rollback: player 1 remote inputs arrive late after prediction
  let sim : CounterSim = { value: 0, }
  let sess = @moonroll.new_session(
    num_players=2,
    max_rollback=8,
    input_delay=0,
    input_size=1,
  )
  let _ = sess.advance_frame(sim, 0, b"\x01")
  assert_true(sess.on_remote_input(sim, 1, 0, b"\x02"))
  let _ = sess.advance_frame(sim, 0, b"\x01")
  // Predicted p1=2 on frame 1 (wrong), then advance frame 2 & 3
  let _ = sess.advance_frame(sim, 0, b"\x02")
  let _ = sess.advance_frame(sim, 0, b"\x00")
  // Now late remote inputs arrive for frames 1, 2, 3
  assert_true(sess.on_remote_input(sim, 1, 1, b"\x01"))
  assert_true(sess.on_remote_input(sim, 1, 2, b"\x03"))
  assert_true(sess.on_remote_input(sim, 1, 3, b"\x01"))
  assert_eq(sim.value, 11)
  assert_eq(
    @moonroll.checksum((sim as &@spec.SimState).save()),
    @moonroll.checksum((truth as &@spec.SimState).save()),
  )

  let st_sim : CounterSim = { value: 0, }
  assert_true(@moonroll.synctest(st_sim, truth_frames, check_distance=2))
}

///|
test "xor-rle delta replication and interp buffer" {
  let prev = b"\x0A\x14\x1E\x28\x32\x3C\x46\x50"
  let curr = b"\x0A\x14\x23\x28\x32\x3C\x46\x63"
  let delta = @moonroll.delta_encode(prev, curr)
  assert_true(delta.length() < curr.length())
  let rec = @moonroll.delta_decode(prev, delta)
  assert_eq(rec, curr)

  let ib = @repl.InterpBuffer::new()
  ib.push(0.0, 10.0)
  ib.push(1.0, 20.0)
  assert_true((ib.sample(0.5) - 15.0).abs() < 1.0e-9)
}

///|
test "input packet wire framing and loopback transport" {
  let pkt : @spec.InputPacket = { player: 1, frame: 42, input: b"\x03\x04", }
  let raw = @net.encode_input_packet(pkt)
  assert_eq(@net.decode_input_packet(raw), Ok(pkt))

  let tp = @net.LoopbackTransport::new()
  (tp as &@spec.Transport).send(1, raw)
  let msgs = (tp as &@spec.Transport).recv()
  assert_eq(msgs.length(), 1)
  assert_eq(msgs[0].1, raw)
}
