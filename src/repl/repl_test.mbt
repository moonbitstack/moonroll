///|
test "delta encodes empty and all-zero images" {
  let empty = b""
  assert_eq(@repl.delta_encode(empty, empty), b"")
  let zeros = Bytes::make(300, b'\x00')
  let delta = @repl.delta_encode(zeros, zeros)
  assert_eq(delta.length(), 4)
  assert_eq(@repl.delta_decode(zeros, delta), zeros)
}

///|
test "delta handles 255-byte run boundary and zero-length deltas" {
  let prev = Bytes::make(260, b'\x00')
  let curr = Bytes::make(260, b'\x00')
  let encoded = @repl.delta_encode(prev, curr)
  assert_eq(encoded, b"\x00\xFF\x00\x05")
  assert_eq(@repl.delta_decode(prev, encoded), curr)
  assert_eq(@repl.delta_decode(b"\x01\x02", b""), b"")
}

///|
test "delta uses the shorter length when images differ in size" {
  let prev = b"\x01\x02\x03"
  let curr = b"\x01\x02\x03\x04\x05"
  let delta = @repl.delta_encode(prev, curr)
  assert_eq(delta, b"\x00\x03")
  assert_eq(@repl.delta_decode(prev, delta), prev)
}

///|
test "interpolation clamps outside samples and handles zero-width intervals" {
  let buf = @repl.InterpBuffer::new()
  assert_eq(buf.sample(1.0), 0.0)
  buf.push(1.0, 10.0)
  buf.push(1.0, 20.0)
  buf.push(3.0, 30.0)
  assert_eq(buf.sample(0.0), 10.0)
  assert_eq(buf.sample(1.0), 10.0)
  assert_true((buf.sample(2.0) - 25.0).abs() < 1.0e-9)
  assert_eq(buf.sample(9.0), 30.0)
}
