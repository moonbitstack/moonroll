///|
priv struct DemoSim {
  mut acc : Int32
}

///|
impl @spec.SimState for DemoSim with fn save(self) {
  Bytes::from_array([(self.acc & 0xFF).to_byte()])
}

///|
impl @spec.SimState for DemoSim with fn load(self, data) {
  self.acc = data[0].to_int()
}

///|
impl @spec.SimState for DemoSim with fn step(self, inputs) {
  for inp in inputs {
    self.acc += inp[0].to_int()
  }
}

///|
fn main {
  let sim : DemoSim = { acc: 0, }
  let ok = @moonroll.synctest(
    sim,
    [
      [b"\x01", b"\x02"],
      [b"\x02", b"\x01"],
      [b"\x03", b"\x03"],
      [b"\x01", b"\x01"],
    ],
    check_distance=2,
  )
  println("synctest=" + ok.to_string() + " acc=" + sim.acc.to_string())
}
