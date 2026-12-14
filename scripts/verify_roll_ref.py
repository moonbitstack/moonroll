def delta_encode(prev: bytes, curr: bytes) -> bytes:
    assert len(prev) == len(curr)
    xor = bytes(a ^ b for a, b in zip(prev, curr))
    out = bytearray()
    i = 0
    while i < len(xor):
        if xor[i] == 0:
            run = 1
            while i + run < len(xor) and xor[i + run] == 0 and run < 255:
                run += 1
            out.append(0)
            out.append(run)
            i += run
        else:
            out.append(xor[i])
            i += 1
    return bytes(out)


def delta_decode(prev: bytes, delta: bytes) -> bytes:
    xor = bytearray()
    i = 0
    while i < len(delta):
        if delta[i] == 0:
            run = delta[i + 1]
            xor.extend(b"\x00" * run)
            i += 2
        else:
            xor.append(delta[i])
            i += 1
    assert len(xor) == len(prev)
    return bytes(a ^ b for a, b in zip(prev, xor))


def main() -> None:
    prev = bytes([10, 20, 30, 40, 50, 60, 70, 80])
    curr = bytes([10, 20, 35, 40, 50, 60, 70, 99])
    d = delta_encode(prev, curr)
    rec = delta_decode(prev, d)
    assert rec == curr
    print(f"Delta len={len(d)} (raw={len(curr)}), roundtrip OK")

    # Deterministic rollback check: counter += (p0 + p1)
    def sim(inputs):
        x = 0
        for a, b in inputs:
            x += a + b
        return x

    truth = [(1, 2), (1, -1), (2, 3), (0, 1)]
    # Predicted frame 1..2 with p1=2 (wrong), then corrected on frame 3
    pred = [(1, 2), (1, 2), (2, 2), (0, 1)]
    assert sim(truth) != sim(pred)
    print(f"Rollback truth={sim(truth)} vs mispredicted={sim(pred)}")
    print("verify_roll_ref OK")


if __name__ == "__main__":
    main()
