///|
/// XOR + zero-run RLE delta encoder for fixed-size state snapshots. Equal
/// zero runs collapse to two bytes (`0x00` followed by a run length up to 255).
pub fn delta_encode(prev : Bytes, curr : Bytes) -> Bytes {
  let n = if prev.length() < curr.length() {
    prev.length()
  } else {
    curr.length()
  }
  let out : Array[Byte] = []
  let mut i = 0
  while i < n {
    let x = prev[i].to_int() ^ curr[i].to_int()
    if x == 0 {
      let mut run = 1
      while i + run < n &&
            run < 255 &&
            (prev[i + run].to_int() ^ curr[i + run].to_int()) == 0 {
        run += 1
      }
      out.push(b'\x00')
      out.push(run.to_byte())
      i += run
    } else {
      out.push(x.to_byte())
      i += 1
    }
  }
  Bytes::from_array(out)
}

///|
/// XOR + zero-run RLE delta decoder. Reconstructs the current image from the
/// previous image and the delta produced by `delta_encode`.
pub fn delta_decode(prev : Bytes, delta : Bytes) -> Bytes {
  let xor : Array[Byte] = []
  let mut i = 0
  while i < delta.length() {
    if delta[i] == b'\x00' && i + 1 < delta.length() {
      let run = delta[i + 1].to_int()
      for _k = 0; _k < run; _k = _k + 1 {
        xor.push(b'\x00')
      }
      i += 2
    } else {
      xor.push(delta[i])
      i += 1
    }
  }
  let n = if prev.length() < xor.length() {
    prev.length()
  } else {
    xor.length()
  }
  let out : Array[Byte] = []
  for j = 0; j < n; j = j + 1 {
    out.push((prev[j].to_int() ^ xor[j].to_int()).to_byte())
  }
  Bytes::from_array(out)
}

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
