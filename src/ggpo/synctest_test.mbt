///|
priv struct StepSim {
  mut value : Int32
}

///|
impl @spec.SimState for StepSim with fn save(self) {
  Bytes::from_array([(self.value & 0xFF).to_byte()])
}

///|
impl @spec.SimState for StepSim with fn load(self, data) {
  self.value = data[0].to_int()
}

///|
impl @spec.SimState for StepSim with fn step(self, inputs) {
  for inp in inputs {
    self.value += inp[0].to_int()
  }
}

///|
priv struct FlakySim {
  mut value : Int32
  mut calls : Int32
}

///|
impl @spec.SimState for FlakySim with fn save(self) {
  Bytes::from_array([(self.value & 0xFF).to_byte()])
}

///|
impl @spec.SimState for FlakySim with fn load(self, data) {
  self.value = data[0].to_int()
}

///|
impl @spec.SimState for FlakySim with fn step(self, inputs) {
  ignore(inputs)
  self.value += self.calls + 1
  self.calls += 1
}

///|
test "state_checksum is stable and content sensitive" {
  let a = @ggpo.state_checksum(b"\x01\x02\x03")
  let b = @ggpo.state_checksum(b"\x01\x02\x03")
  let c = @ggpo.state_checksum(b"\x01\x02\x04")
  assert_eq(a, b)
  assert_true(a != c)
}

///|
test "synctest runner passes a deterministic replay" {
  let sim : StepSim = { value: 0, }
  let runner = @ggpo.SyncTestRunner::new(check_distance=2)
  let frames : Array[Array[Bytes]] = [
    [b"\x01"],
    [b"\x02"],
    [b"\x03"],
    [b"\x04"],
  ]
  assert_true(runner.run_check(sim, frames))
}

///|
test "synctest runner reports a hidden non-deterministic counter" {
  let sim : FlakySim = { value: 0, calls: 0, }
  let frames : Array[Array[Bytes]] = [[b"\x01"], [b"\x01"], [b"\x01"]]
  assert_eq(
    @ggpo.SyncTestRunner::new(check_distance=1).run_check(sim, frames),
    false,
  )
}
