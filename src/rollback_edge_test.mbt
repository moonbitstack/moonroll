///|
priv struct WindowSim {
  mut value : Int32
}

///|
impl @spec.SimState for WindowSim with fn save(self) {
  Bytes::from_array([(self.value & 0xFF).to_byte()])
}

///|
impl @spec.SimState for WindowSim with fn load(self, data) {
  self.value = data[0].to_int()
}

///|
impl @spec.SimState for WindowSim with fn step(self, inputs) {
  for inp in inputs {
    self.value += inp[0].to_int()
  }
}

///|
priv struct WordSim {
  mut total : Int32
}

///|
impl @spec.SimState for WordSim with fn save(self) {
  Bytes::from_array([
    (self.total & 0xFF).to_byte(),
    ((self.total >> 8) & 0xFF).to_byte(),
  ])
}

///|
impl @spec.SimState for WordSim with fn load(self, data) {
  self.total = data[0].to_int() | (data[1].to_int() << 8)
}

///|
impl @spec.SimState for WordSim with fn step(self, inputs) {
  for inp in inputs {
    self.total += inp[0].to_int() + (inp[1].to_int() << 8)
  }
}

///|
test "matching remote prediction returns false without rollback" {
  let sim : WindowSim = { value: 0, }
  let sess = @moonroll.new_session(num_players=2, max_rollback=4)
  let _ = sess.advance_frame(sim, 0, b"\x01")
  assert_eq(sess.on_remote_input(sim, 1, 0, b"\x00"), false)
  assert_eq(sess.rollback_count, 0)
  assert_eq(sim.value, 1)
}

///|
test "future and pruned frames are rejected, window frames still replay" {
  let sim : WindowSim = { value: 0, }
  let sess = @moonroll.new_session(num_players=2, max_rollback=2)
  for _f = 0; _f < 4; _f = _f + 1 {
    let _ = sess.advance_frame(sim, 0, b"\x01")
  }
  let before = sim.value
  assert_eq(sess.on_remote_input(sim, 1, 0, b"\x02"), false)
  assert_eq(sim.value, before)
  assert_eq(sess.on_remote_input(sim, 1, 4, b"\x02"), false)
  assert_eq(sim.value, before)
  assert_eq(sess.on_remote_input(sim, 1, 2, b"\x03"), true)
  assert_eq(sess.rollback_count, 1)
}

///|
test "input delay applies stored inputs after the delay window" {
  let sim : WindowSim = { value: 0, }
  let sess = @moonroll.new_session(num_players=2, max_rollback=8, input_delay=2)
  let _ = sess.advance_frame(sim, 0, b"\x01")
  assert_eq(sim.value, 1)
  let _ = sess.advance_frame(sim, 0, b"\x02")
  assert_eq(sim.value, 3)
  let _ = sess.advance_frame(sim, 0, b"\x03")
  assert_eq(sim.value, 4)
  assert_eq(sess.current_frame, 3)
}

///|
test "multi-byte inputs stay isolated per player" {
  let sim : WordSim = { total: 0, }
  let sess = @moonroll.new_session(num_players=2, max_rollback=4, input_size=2)
  let _ = sess.advance_frame(sim, 0, b"\x02\x01")
  assert_eq(sim.total, 258)
  assert_eq(sess.on_remote_input(sim, 1, 0, b"\x03\x00"), true)
  assert_eq(sim.total, 261)
}
