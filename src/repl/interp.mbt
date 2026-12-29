///|
/// A timestamped sample buffer for client-side linear interpolation between
/// received replication snapshots.
#derive(Eq, Debug)
pub(all) struct InterpBuffer {
  samples : Array[(Double, Double)]
}

///|
/// Create an empty interpolation buffer.
pub fn InterpBuffer::new() -> InterpBuffer {
  { samples: [], }
}

///|
/// Append a `(time, value)` sample to the buffer.
pub fn InterpBuffer::push(
  self : InterpBuffer,
  time : Double,
  val : Double,
) -> Unit {
  self.samples.push((time, val))
}

///|
/// Sample the buffer at `time`: clamps to the first/last sample and linearly
/// interpolates between neighbouring samples in between.
pub fn InterpBuffer::sample(self : InterpBuffer, time : Double) -> Double {
  if self.samples.is_empty() {
    return 0.0
  }
  if time <= self.samples[0].0 {
    return self.samples[0].1
  }
  for i = 0; i < self.samples.length() - 1; i = i + 1 {
    let (t0, v0) = self.samples[i]
    let (t1, v1) = self.samples[i + 1]
    if time >= t0 && time <= t1 {
      let dt = t1 - t0
      let alpha = if dt > 1.0e-12 { (time - t0) / dt } else { 0.0 }
      return v0 + alpha * (v1 - v0)
    }
  }
  self.samples[self.samples.length() - 1].1
}

///|
/// Cubic Hermite interpolation on `[0, 1]` between endpoints `(p0, v0)` and
/// `(p1, v1)` separated by `dt`.
pub fn hermite_sample(
  p0 : Double,
  v0 : Double,
  p1 : Double,
  v1 : Double,
  t : Double,
  dt : Double,
) -> Double {
  let u = if t < 0.0 { 0.0 } else if t > 1.0 { 1.0 } else { t }
  let u2 = u * u
  let u3 = u2 * u
  let h00 = 2.0 * u3 - 3.0 * u2 + 1.0
  let h10 = u3 - 2.0 * u2 + u
  let h01 = -2.0 * u3 + 3.0 * u2
  let h11 = u3 - u2
  h00 * p0 + h10 * (v0 * dt) + h01 * p1 + h11 * (v1 * dt)
}

///|
/// Full 3D pose sample with position, linear velocity, quaternion rotation,
/// and discrete state tag (for non-interpolated events/animations).
#derive(Eq, Debug)
pub(all) struct PoseSample {
  time_ms : Double
  x : Double
  y : Double
  z : Double
  vx : Double
  vy : Double
  vz : Double
  rot : Quat
  state_tag : Int32
}

///|
/// Adaptive jitter-buffered multi-channel snapshot interpolator supporting
/// cubic Hermite position interpolation and shortest-arc `Quat::slerp`.
#derive(Debug)
pub(all) struct SnapshotInterp {
  cap : Int32
  samples : Array[PoseSample]
  mut last_arrival_ms : Double
  mut has_arrival : Bool
  mut avg_interval_ms : Double
  mut jitter_ms : Double
  min_delay_ms : Double
  max_delay_ms : Double
}

///|
/// Create a bounded `SnapshotInterp` buffer.
pub fn SnapshotInterp::new(
  cap~ : Int32 = 32,
  min_delay_ms~ : Double = 33.0,
  max_delay_ms~ : Double = 250.0,
) -> SnapshotInterp {
  let c = if cap >= 2 { cap } else { 2 }
  {
    cap: c,
    samples: [],
    last_arrival_ms: 0.0,
    has_arrival: false,
    avg_interval_ms: 50.0,
    jitter_ms: 0.0,
    min_delay_ms,
    max_delay_ms,
  }
}

///|
/// Record a newly received pose snapshot and update arrival jitter statistics.
pub fn SnapshotInterp::push(
  self : SnapshotInterp,
  sample : PoseSample,
  arrival_ms~ : Double = -1.0,
) -> Unit {
  if arrival_ms >= 0.0 {
    if self.has_arrival {
      let interval = arrival_ms - self.last_arrival_ms
      if interval > 0.0 {
        let diff = (interval - self.avg_interval_ms).abs()
        self.jitter_ms = self.jitter_ms * 0.75 + diff * 0.25
        self.avg_interval_ms = self.avg_interval_ms * 0.875 + interval * 0.125
      }
    }
    self.last_arrival_ms = arrival_ms
    self.has_arrival = true
  }
  // Insert keeping samples sorted by time_ms
  let mut idx = self.samples.length()
  while idx > 0 && self.samples[idx - 1].time_ms > sample.time_ms {
    idx -= 1
  }
  self.samples.insert(idx, sample)
  if self.samples.length() > self.cap {
    ignore(self.samples.remove(0))
  }
}

///|
/// Current adaptive playout delay in milliseconds derived from arrival cadence
/// and measured jitter.
pub fn SnapshotInterp::playout_delay(self : SnapshotInterp) -> Double {
  let raw = self.avg_interval_ms + self.jitter_ms * 2.0
  if raw < self.min_delay_ms {
    self.min_delay_ms
  } else if raw > self.max_delay_ms {
    self.max_delay_ms
  } else {
    raw
  }
}

///|
/// Sample the interpolated pose at `render_time_ms` using binary search,
/// cubic Hermite position interpolation, and shortest-arc `Quat::slerp`.
pub fn SnapshotInterp::sample(
  self : SnapshotInterp,
  render_time_ms : Double,
) -> PoseSample? {
  let n = self.samples.length()
  if n == 0 {
    return None
  }
  if render_time_ms <= self.samples[0].time_ms {
    return Some(self.samples[0])
  }
  if render_time_ms >= self.samples[n - 1].time_ms {
    return Some(self.samples[n - 1])
  }
  let mut lo = 0
  let mut hi = n - 1
  while lo + 1 < hi {
    let mid = (lo + hi) / 2
    if self.samples[mid].time_ms <= render_time_ms {
      lo = mid
    } else {
      hi = mid
    }
  }
  let s0 = self.samples[lo]
  let s1 = self.samples[hi]
  let dt_ms = s1.time_ms - s0.time_ms
  let alpha = if dt_ms > 1.0e-9 {
    (render_time_ms - s0.time_ms) / dt_ms
  } else {
    0.0
  }
  let dt_s = dt_ms * 0.001
  Some({
    time_ms: render_time_ms,
    x: hermite_sample(s0.x, s0.vx, s1.x, s1.vx, alpha, dt_s),
    y: hermite_sample(s0.y, s0.vy, s1.y, s1.vy, alpha, dt_s),
    z: hermite_sample(s0.z, s0.vz, s1.z, s1.vz, alpha, dt_s),
    vx: s0.vx + alpha * (s1.vx - s0.vx),
    vy: s0.vy + alpha * (s1.vy - s0.vy),
    vz: s0.vz + alpha * (s1.vz - s0.vz),
    rot: s0.rot.slerp(s1.rot, alpha),
    state_tag: s0.state_tag,
  })
}
