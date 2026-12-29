///|
priv struct RingSim {
  mut x : Int32
}

///|
impl @spec.SimState for RingSim with fn save(self) {
  Bytes::from_array([
    (self.x & 0xFF).to_byte(),
    ((self.x >> 8) & 0xFF).to_byte(),
    ((self.x >> 16) & 0xFF).to_byte(),
    ((self.x >> 24) & 0xFF).to_byte(),
  ])
}

///|
impl @spec.SimState for RingSim with fn load(self, data) {
  self.x = data[0].to_int() |
    (data[1].to_int() << 8) |
    (data[2].to_int() << 16) |
    (data[3].to_int() << 24)
}

///|
impl @spec.SimState for RingSim with fn step(self, inputs) {
  for inp in inputs {
    self.x += inp[0].to_int()
  }
}

///|
test "snapshot ring protects unconfirmed slots from overwrite" {
  let ring = @ggpo.SnapshotRing::new(cap=4)
  let s0 : @spec.Snapshot = { frame: 0, data: b"\x00", checksum: 10UL, }
  let s4 : @spec.Snapshot = { frame: 4, data: b"\x04", checksum: 14UL, }
  assert_true(ring.put(s0, confirmed_frame=0))
  // Frame 4 aliases slot 0 while frame 0 is still unconfirmed (>= 0)
  assert_eq(ring.put(s4, confirmed_frame=0), false)
  assert_eq(ring.get(0), Some(s0))
  // Once confirmed moves past 0, frame 4 can reuse the slot
  assert_true(ring.put(s4, confirmed_frame=1))
  assert_eq(ring.get(4), Some(s4))
  assert_eq(ring.get(0), None)
}

///|
test "ack window slides across 64-bit mask accurately" {
  let aw = @ggpo.AckWindow::new()
  assert_true(aw.record(10))
  assert_eq(aw.record(10), false)
  assert_true(aw.is_acked(10))
  assert_eq(aw.is_acked(9), false)
  assert_true(aw.record(13))
  assert_true(aw.is_acked(13))
  assert_true(aw.is_acked(10))
  assert_eq(aw.is_acked(11), false)
  assert_true(aw.record(11))
  assert_true(aw.is_acked(11))
  assert_true(aw.record(100))
  assert_eq(aw.is_acked(13), false)
  assert_true(aw.is_acked(100))
}

///|
test "timesync recommends wait when local runs ahead and delay tuner tracks rtt" {
  let ts = @ggpo.TimeSync::new(window=8, threshold=2.0)
  for _i = 0; _i < 8; _i = _i + 1 {
    ts.record(20, 14, rtt_frames=2.0)
  }
  assert_true(ts.advantage() > 4.0)
  assert_true(ts.recommend_wait() >= 2)

  let dt = @ggpo.DelayTuner::new(min_delay=0, max_delay=8, frame_ms=16.6667)
  dt.record_rtt(60.0)
  dt.record_rtt(80.0)
  assert_true(dt.smoothed_rtt() > 60.0)
  assert_true(dt.jitter() > 0.0)
  assert_true(dt.recommended_delay() >= 2)
}

///|
test "rollback session detects remote checksum desync and first diff offset" {
  let cfg = @spec.RollConfig::default()
  let sess = @ggpo.RollbackSession::from_config(cfg)
  let sim : RingSim = { x: 0, }
  let _ = sess.advance_frame(sim, 0, b"\x05")
  let _ = sess.on_remote_input(sim, 1, 0, b"\x02")
  assert_true(
    sess.on_remote_checksum(0, sess.confirmed_snapshot(0).unwrap().checksum),
  )
  assert_eq(sess.on_remote_checksum(0, 0xDEADBEEFUL), false)
  let evs = sess.drain_events()
  assert_eq(evs.length(), 1)
  match evs[0] {
    @spec.SessionEvent::DesyncDetected(frame~, ..) => assert_eq(frame, 0)
    _ => assert_true(false)
  }
  assert_eq(
    @ggpo.first_diff_offset(b"\x01\x02\x03\x04", b"\x01\x02\xFF\x04"),
    2,
  )
  assert_eq(@ggpo.first_diff_offset(b"\x01\x02", b"\x01\x02"), -1)
}

///|
test "rollback session detects peer disconnect timeout and keeps spectator frames" {
  let sess = @ggpo.RollbackSession::new(num_players=2, max_rollback=8)
  let sim : RingSim = { x: 0, }
  let _ = sess.advance_frame(sim, 0, b"\x01")
  let _ = sess.on_remote_input(sim, 1, 0, b"\x01")
  let spec_frames = sess.drain_spectator_frames()
  assert_eq(spec_frames.length(), 1)
  sess.record_remote_progress(1, 1, 1000L)
  assert_eq(sess.check_disconnects(2500L, timeout_ms=3000L).length(), 0)
  assert_eq(sess.check_disconnects(4500L, timeout_ms=3000L), [1])
}
