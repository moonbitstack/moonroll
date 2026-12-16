# moonroll

Deterministic frame-sync and GGPO-style rollback netcode engine in pure MoonBit, with `xxhash` SyncTest verification, XOR-RLE delta snapshot replication, and an open `Transport` contract (zero WebRTC/ASGI bloat in root).

## Packages

- `spec` — `Snapshot`, `InputPacket`, `SimState`, and `Transport` contracts.
- `ggpo` — `RollbackSession`, `SyncTestRunner`, and `state_checksum` (`mooncrypt/sum/xxhash`).
- `repl` — `delta_encode`, `delta_decode` (XOR + zero-run RLE), and `InterpBuffer`.
- `net` — `encode_input_packet`, `decode_input_packet`, and `LoopbackTransport`.

## Quick Start

```moonbit
test "readme quick start" {
  let prev = b"\x0A\x14\x1E\x28"
  let curr = b"\x0A\x14\x23\x28"
  let delta = @moonroll.delta_encode(prev, curr)
  assert_eq(@moonroll.delta_decode(prev, delta), curr)
}
```

## Conformance

- Deterministic rollback ring-buffer, input prediction, and state-hash invariants proved in `src/laws` (`moon prove src/laws`) and checked via `scripts/verify_roll_ref.py`.
