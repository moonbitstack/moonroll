///|
priv struct PredSim {
  mut pos : Int32
}

///|
impl @spec.SimState for PredSim with fn save(self) {
  Bytes::from_array([
    (self.pos & 0xFF).to_byte(),
    ((self.pos >> 8) & 0xFF).to_byte(),
  ])
}

///|
impl @spec.SimState for PredSim with fn load(self, data) {
  self.pos = data[0].to_int() | (data[1].to_int() << 8)
}

///|
impl @spec.SimState for PredSim with fn step(self, inputs) {
  self.pos += inputs[0][0].to_int()
}

///|
test "var_delta_encode roundtrips growing and shrinking snapshots" {
  let base = b"\x01\x02\x03\x04"
  let grown = b"\x01\x02\x09\x04\x0A\x0B\x0C"
  let d1 = @repl.var_delta_encode(base, grown)
  assert_eq(@repl.var_delta_decode(base, d1), grown)
  let shrunk = b"\x01\x02"
  let d2 = @repl.var_delta_encode(grown, shrunk)
  assert_eq(@repl.var_delta_decode(grown, d2), shrunk)
}

///|
test "ranged quantization and smallest-three 48-bit quat roundtrip" {
  let q = @repl.quantize_ranged(12.5, -100.0, 100.0, 12)
  let back = @repl.dequantize_ranged(q, -100.0, 100.0, 12)
  assert_true((back - 12.5).abs() < 0.1)

  let rot : @repl.Quat = { x: 0.25, y: 0.5, z: -0.25, w: 0.7905694, }
  let packed = @repl.pack_quat(rot)
  assert_eq(packed.length(), 6)
  let unpacked = @repl.unpack_quat(packed)
  let norm = rot.normalize()
  let dot = (norm.x * unpacked.x +
  norm.y * unpacked.y +
  norm.z * unpacked.z +
  norm.w * unpacked.w).abs()
  assert_true(dot > 0.9999)
}

///|
test "snapshot interp supports hermite sampling and adaptive jitter delay" {
  let interp = @repl.SnapshotInterp::new(
    cap=16,
    min_delay_ms=30.0,
    max_delay_ms=200.0,
  )
  let id = @repl.Quat::identity()
  interp.push(
    {
      time_ms: 0.0,
      x: 0.0,
      y: 0.0,
      z: 0.0,
      vx: 10.0,
      vy: 0.0,
      vz: 0.0,
      rot: id,
      state_tag: 1,
    },
    arrival_ms=0.0,
  )
  interp.push(
    {
      time_ms: 100.0,
      x: 1.0,
      y: 0.0,
      z: 0.0,
      vx: 10.0,
      vy: 0.0,
      vz: 0.0,
      rot: id,
      state_tag: 2,
    },
    arrival_ms=110.0,
  )
  let mid = interp.sample(50.0).unwrap()
  assert_true((mid.x - 0.5).abs() < 0.01)
  assert_eq(mid.state_tag, 1)
  assert_true(interp.playout_delay() >= 30.0)
}

///|
test "client predictor reconciles server impulse and replays unacked inputs" {
  let sim : PredSim = { pos: 0, }
  let pred = @repl.ClientPredictor::new(cap=16)
  let s0 = pred.predict(sim, b"\x02")
  let _s1 = pred.predict(sim, b"\x03")
  let _s2 = pred.predict(sim, b"\x04")
  assert_eq(sim.pos, 9)
  assert_eq(pred.pending_count(), 3)
  // Server says at seq 0, player was knocked to pos 10 (instead of 2)
  assert_true(pred.reconcile(sim, s0, b"\x0A\x00"))
  // Replay seq 1 (+3) and seq 2 (+4) -> 17
  assert_eq(sim.pos, 17)
  assert_eq(pred.pending_count(), 2)
  assert_true(pred.visual_error() > 0.0)
  assert_true(pred.smooth_error(0.1) < 1.0)
}

///|
test "lag comp rewinds hitboxes and clamps tampered timestamps" {
  let hist = @repl.LagCompHistory::new(max_frames=16, max_rewind_ms=400L)
  hist.record(1000L, [{ entity_id: 7, x: 0.0, y: 0.0, z: 0.0, radius: 1.0, }])
  hist.record(1200L, [{ entity_id: 7, x: 10.0, y: 0.0, z: 0.0, radius: 1.0, }])
  // Midpoint at 1100ms is x = 5.0
  assert_true(hist.check_hit(7, 1100L, 1200L, 5.0, 0.0, 0.0))
  assert_eq(hist.check_hit(7, 1200L, 1200L, 5.0, 0.0, 0.0), false)
  // Clamping prevents rewinding older than now - max_rewind_ms
  assert_eq(hist.clamp_time(100L, 1200L), 800L)
}

///|
test "server replicator tracks per-client ack baselines" {
  let rep = @repl.ServerReplicator::new(max_history=8)
  rep.add_client(1)
  rep.record_snapshot(1, b"\x01\x02\x03\x04")
  let (b0, p0) = rep.build_delta(1, 1).unwrap()
  assert_eq(b0, -1)
  assert_eq(p0, b"\x01\x02\x03\x04")
  rep.ack_client(1, 1)
  rep.record_snapshot(2, b"\x01\x02\x09\x04\x05")
  let (b1, p1) = rep.build_delta(1, 2).unwrap()
  assert_eq(b1, 1)
  assert_eq(
    @repl.var_delta_decode(b"\x01\x02\x03\x04", p1),
    b"\x01\x02\x09\x04\x05",
  )
}

///|
test "aoi grid filters radius and priority packer enforces mtu without starvation" {
  let grid = @repl.AoiGrid::new(cell_size=16.0)
  grid.upsert(1, 2.0, 0.0)
  grid.upsert(2, 50.0, 0.0)
  grid.upsert(3, 4.0, 3.0)
  let near = grid.query(0.0, 0.0, 10.0)
  assert_eq(near, [1, 3])
  let (entered, left) = grid.diff_membership([1, 2], [1, 3])
  assert_eq(entered, [3])
  assert_eq(left, [2])

  let packer = @repl.PriorityPacker::new(mtu_bytes=100)
  let items = [
    @repl.PackItem::new(1, 60, base_priority=5.0, dist_weight=1.0),
    @repl.PackItem::new(2, 60, base_priority=1.0, dist_weight=1.0),
  ]
  let (sel1, used1) = packer.pack(items)
  assert_eq(sel1, [1])
  assert_eq(used1, 60)
  // On subsequent ticks item 2's accumulated priority overtakes item 1
  let mut saw_2 = false
  for _t = 0; _t < 10; _t = _t + 1 {
    let (sel, used) = packer.pack(items)
    assert_true(used <= 100)
    if sel.contains(2) {
      saw_2 = true
    }
  }
  assert_true(saw_2)
}
