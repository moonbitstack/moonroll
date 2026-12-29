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
/// Variable-length baseline delta encoder (Quake III style) that handles
/// snapshot growth and shrinkage across entity spawns/despawns.
/// Format: LEB128(target_len), LEB128(common_len), XOR-RLE(common_len), raw tail.
pub fn var_delta_encode(prev : Bytes, curr : Bytes) -> Bytes {
  let buf = @buffer.Buffer(capacity=curr.length() + 8)
  let target_len = curr.length()
  let common = if prev.length() < target_len {
    prev.length()
  } else {
    target_len
  }
  @leb128.write(buf, target_len.to_uint64())
  @leb128.write(buf, common.to_uint64())
  let core = delta_encode(prev[:common].to_owned(), curr[:common].to_owned())
  @leb128.write(buf, core.length().to_uint64())
  buf.write_bytesview(core[:])
  if target_len > common {
    buf.write_bytesview(curr[common:target_len])
  }
  buf.to_bytes()
}

///|
/// Decode a variable-length baseline delta produced by `var_delta_encode`.
/// Enforces `max_bytes` before allocating output buffers.
pub fn var_delta_decode(
  prev : Bytes,
  delta : BytesView,
  max_bytes~ : Int32 = 1_048_576,
) -> Bytes raise @spec.RollError {
  let (tlen_u, n1) = @leb128.decode(delta, at=0) catch {
    e => raise @spec.RollError::Malformed(e.to_string())
  }
  let p1 = n1
  let (clen_u, n2) = @leb128.decode(delta, at=p1) catch {
    e => raise @spec.RollError::Malformed(e.to_string())
  }
  let p2 = p1 + n2
  let (rlen_u, n3) = @leb128.decode(delta, at=p2) catch {
    e => raise @spec.RollError::Malformed(e.to_string())
  }
  let p3 = p2 + n3
  if tlen_u > max_bytes.to_uint64() {
    raise @spec.RollError::LimitExceeded(
      limit=max_bytes,
      actual=tlen_u.to_int(),
    )
  }
  let target_len = tlen_u.to_int()
  let common = clen_u.to_int()
  let core_len = rlen_u.to_int()
  if common > prev.length() || common > target_len {
    raise @spec.RollError::Malformed("invalid common length")
  }
  if p3 + core_len > delta.length() {
    raise @spec.RollError::TooShort
  }
  let core = delta[p3:p3 + core_len].to_owned()
  let tail_start = p3 + core_len
  let tail_len = target_len - common
  if tail_start + tail_len > delta.length() {
    raise @spec.RollError::TooShort
  }
  let decoded_common = delta_decode(prev[:common].to_owned(), core)
  if decoded_common.length() != common {
    raise @spec.RollError::Malformed("common delta length mismatch")
  }
  let out = @buffer.Buffer(capacity=target_len)
  out.write_bytesview(decoded_common[:])
  if tail_len > 0 {
    out.write_bytesview(delta[tail_start:tail_start + tail_len])
  }
  out.to_bytes()
}

///|
/// Quantize a bounded floating-point value in `[min_val, max_val]` into an
/// unsigned integer using `bits` precision (`1 <= bits <= 31`).
pub fn quantize_ranged(
  value : Double,
  min_val : Double,
  max_val : Double,
  bits : Int32,
) -> UInt32 {
  let b = if bits < 1 { 1 } else if bits > 31 { 31 } else { bits }
  let span = max_val - min_val
  if span <= 1.0e-12 {
    return 0U
  }
  let clamped = if value < min_val {
    min_val
  } else if value > max_val {
    max_val
  } else {
    value
  }
  let max_q = ((1UL << b) - 1UL).to_uint()
  let norm = (clamped - min_val) / span
  let q = (norm * max_q.to_double() + 0.5).to_int().reinterpret_as_uint()
  if q > max_q {
    max_q
  } else {
    q
  }
}

///|
/// Dequantize a value produced by `quantize_ranged` back to `[min_val, max_val]`.
pub fn dequantize_ranged(
  q : UInt32,
  min_val : Double,
  max_val : Double,
  bits : Int32,
) -> Double {
  let b = if bits < 1 { 1 } else if bits > 31 { 31 } else { bits }
  let max_q = ((1UL << b) - 1UL).to_uint()
  let clamped = if q > max_q { max_q } else { q }
  let norm = clamped.to_double() / max_q.to_double()
  min_val + norm * (max_val - min_val)
}

///|
/// Unit quaternion used by Smallest-Three compression and `slerp` interpolation.
#derive(Eq, Debug)
pub(all) struct Quat {
  x : Double
  y : Double
  z : Double
  w : Double
}

///|
/// Identity quaternion `(0, 0, 0, 1)`.
pub fn Quat::identity() -> Quat {
  { x: 0.0, y: 0.0, z: 0.0, w: 1.0, }
}

///|
/// Return a unit-length copy of `self` (identity when length is near zero).
pub fn Quat::normalize(self : Quat) -> Quat {
  let len2 = self.x * self.x +
    self.y * self.y +
    self.z * self.z +
    self.w * self.w
  if len2 <= 1.0e-18 {
    return Quat::identity()
  }
  let inv = 1.0 / len2.sqrt()
  { x: self.x * inv, y: self.y * inv, z: self.z * inv, w: self.w * inv, }
}

///|
/// Shortest-arc spherical linear interpolation between two quaternions.
pub fn Quat::slerp(self : Quat, other : Quat, t : Double) -> Quat {
  let a = self.normalize()
  let mut b = other.normalize()
  let mut dot = a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w
  if dot < 0.0 {
    dot = -dot
    b = { x: -b.x, y: -b.y, z: -b.z, w: -b.w, }
  }
  let alpha = if t < 0.0 { 0.0 } else if t > 1.0 { 1.0 } else { t }
  if dot > 0.9995 {
    return {
      x: a.x + alpha * (b.x - a.x),
      y: a.y + alpha * (b.y - a.y),
      z: a.z + alpha * (b.z - a.z),
      w: a.w + alpha * (b.w - a.w),
    }.normalize()
  }
  let theta_0 = @math.acos(dot)
  let theta = theta_0 * alpha
  let sin_theta = @math.sin(theta)
  let sin_theta_0 = @math.sin(theta_0)
  let s0 = @math.cos(theta) - dot * sin_theta / sin_theta_0
  let s1 = sin_theta / sin_theta_0
  {
    x: s0 * a.x + s1 * b.x,
    y: s0 * a.y + s1 * b.y,
    z: s0 * a.z + s1 * b.z,
    w: s0 * a.w + s1 * b.w,
  }.normalize()
}

///|
/// Pack a unit quaternion into 6 bytes (48 bits) using Smallest-Three encoding
/// built on `@moonvar/bit.BitWriter`: 2-bit dropped index + three 15-bit fields
/// covering `[-1/sqrt(2), +1/sqrt(2)]` (plus 1 padding bit).
pub fn pack_quat(q : Quat) -> Bytes {
  let n = q.normalize()
  let comps = [n.x, n.y, n.z, n.w]
  let mut largest = 0
  let mut max_abs = comps[0].abs()
  for i = 1; i < 4; i = i + 1 {
    let a = comps[i].abs()
    if a > max_abs {
      max_abs = a
      largest = i
    }
  }
  let sign = if comps[largest] < 0.0 { -1.0 } else { 1.0 }
  let bound = 0.7071067811865476
  let bw = @vbit.BitWriter::of(capacity=6)
  try {
    bw.write_bits(largest.to_uint64(), 2)
    for i = 0; i < 4; i = i + 1 {
      if i != largest {
        let qv = quantize_ranged(comps[i] * sign, -bound, bound, 15)
        bw.write_bits(qv.to_uint64(), 15)
      }
    }
    bw.write_bits(0UL, 1)
  } catch {
    _ => ()
  }
  bw.to_bytes()
}

///|
/// Unpack a 48-bit Smallest-Three quaternion produced by `pack_quat`.
pub fn unpack_quat(data : BytesView) -> Quat raise @spec.RollError {
  if data.length() < 6 {
    raise @spec.RollError::TooShort
  }
  let br = @vbit.BitReader::of(data[:6])
  let bound = 0.7071067811865476
  let largest = (br.read_bits(2) catch {
    e => raise @spec.RollError::Malformed(Show::to_string(e))
  }).to_int()
  let out = [0.0, 0.0, 0.0, 0.0]
  let mut sum_sq = 0.0
  for i = 0; i < 4; i = i + 1 {
    if i != largest {
      let qv = (br.read_bits(15) catch {
        e => raise @spec.RollError::Malformed(Show::to_string(e))
      }).to_uint()
      let v = dequantize_ranged(qv, -bound, bound, 15)
      out[i] = v
      sum_sq += v * v
    }
  }
  let rem = 1.0 - sum_sq
  out[largest] = if rem > 0.0 { rem.sqrt() } else { 0.0 }
  { x: out[0], y: out[1], z: out[2], w: out[3], }
}
