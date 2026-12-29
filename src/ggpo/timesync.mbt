///|
/// Sliding-window Rift frame advantage estimator for GGPO/ggrs time syncing.
/// Tracks `(local_frame - remote_frame) - rtt_frames / 2.0` across recent
/// ticks and recommends skip/wait frames when the local peer runs ahead.
#derive(Debug)
pub(all) struct TimeSync {
  window : Int32
  threshold : Double
  samples : Array[Double]
  mut cursor : Int32
  mut count : Int32
}

///|
/// Create a `TimeSync` estimator with window length `window` and wait
/// recommendation threshold `threshold` (in frames).
pub fn TimeSync::new(
  window~ : Int32 = 40,
  threshold~ : Double = 2.0,
) -> TimeSync {
  let w = if window > 0 { window } else { 1 }
  let th = if threshold > 0.0 { threshold } else { 1.0 }
  {
    window: w,
    threshold: th,
    samples: Array::make(w, 0.0),
    cursor: 0,
    count: 0,
  }
}

///|
/// Record one frame advantage observation. Positive values mean the local peer
/// is ahead of the remote peer after accounting for half-RTT.
pub fn TimeSync::record(
  self : TimeSync,
  local_frame : Int32,
  remote_frame : Int32,
  rtt_frames~ : Double = 0.0,
) -> Unit {
  let adv = (local_frame - remote_frame).to_double() - rtt_frames * 0.5
  self.samples[self.cursor] = adv
  self.cursor = (self.cursor + 1) % self.window
  if self.count < self.window {
    self.count += 1
  }
}

///|
/// Compute the mean frame advantage across the current sliding window.
pub fn TimeSync::advantage(self : TimeSync) -> Double {
  if self.count == 0 {
    return 0.0
  }
  let mut sum = 0.0
  for i = 0; i < self.count; i = i + 1 {
    sum += self.samples[i]
  }
  sum / self.count.to_double()
}

///|
/// Recommend how many frames the local peer should wait (sleep/skip stepping)
/// to let a slower remote peer catch up. Returns `0` when within threshold.
pub fn TimeSync::recommend_wait(self : TimeSync) -> Int32 {
  let adv = self.advantage()
  if adv <= self.threshold {
    return 0
  }
  let wait = (adv * 0.5).to_int()
  if wait < 1 {
    1
  } else if wait > 4 {
    4
  } else {
    wait
  }
}

///|
/// Clear all collected frame advantage observations.
pub fn TimeSync::reset(self : TimeSync) -> Unit {
  for i = 0; i < self.window; i = i + 1 {
    self.samples[i] = 0.0
  }
  self.cursor = 0
  self.count = 0
}

///|
/// Dynamic input-delay tuner driven by EWMA RTT and jitter estimates.
#derive(Debug)
pub(all) struct DelayTuner {
  min_delay : Int32
  max_delay : Int32
  frame_ms : Double
  mut initialized : Bool
  mut srtt_ms : Double
  mut jitter_ms : Double
}

///|
/// Create a delay tuner clamped to `[min_delay, max_delay]`.
pub fn DelayTuner::new(
  min_delay~ : Int32 = 0,
  max_delay~ : Int32 = 8,
  frame_ms~ : Double = 16.6667,
) -> DelayTuner {
  let lo = if min_delay >= 0 { min_delay } else { 0 }
  let hi = if max_delay >= lo { max_delay } else { lo }
  let fms = if frame_ms > 0.1 { frame_ms } else { 16.6667 }
  {
    min_delay: lo,
    max_delay: hi,
    frame_ms: fms,
    initialized: false,
    srtt_ms: 0.0,
    jitter_ms: 0.0,
  }
}

///|
/// Feed a round-trip time sample in milliseconds (RFC 6298-style EWMA).
pub fn DelayTuner::record_rtt(self : DelayTuner, rtt_ms : Double) -> Unit {
  let sample = if rtt_ms >= 0.0 { rtt_ms } else { 0.0 }
  if !self.initialized {
    self.initialized = true
    self.srtt_ms = sample
    self.jitter_ms = 0.0
    return
  }
  let diff = (sample - self.srtt_ms).abs()
  self.jitter_ms = self.jitter_ms * 0.75 + diff * 0.25
  self.srtt_ms = self.srtt_ms * 0.875 + sample * 0.125
}

///|
/// Current smoothed RTT in milliseconds.
pub fn DelayTuner::smoothed_rtt(self : DelayTuner) -> Double {
  self.srtt_ms
}

///|
/// Current smoothed jitter in milliseconds.
pub fn DelayTuner::jitter(self : DelayTuner) -> Double {
  self.jitter_ms
}

///|
/// Recommend an optimal input delay in frames to minimize visible rollbacks
/// while keeping local response tight.
pub fn DelayTuner::recommended_delay(self : DelayTuner) -> Int32 {
  if !self.initialized {
    return self.min_delay
  }
  let one_way = self.srtt_ms * 0.5 + self.jitter_ms
  let raw = (one_way / self.frame_ms).to_int()
  if raw < self.min_delay {
    self.min_delay
  } else if raw > self.max_delay {
    self.max_delay
  } else {
    raw
  }
}
