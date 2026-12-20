<p align="center">
  <img src="docs/assets/logo.svg" width="96" height="96" alt="moonroll logo">
</p>

<h1 align="center">moonroll</h1>

<p align="center">
  Deterministic frame-sync and GGPO-style rollback netcode for MoonBit games.
</p>

<p align="center">
  <a href="https://moonbitstack.github.io/moonroll/">Homepage</a> ·
  <a href="https://moonbitstack.github.io/moonroll/guide.html">Guide</a> ·
  <a href="https://moonbitstack.github.io/moonroll/api.html">API reference</a> ·
  <a href="https://mooncakes.io/docs/moonbitstack/moonroll">mooncakes</a>
</p>

A rollback engine records the state of a simulation before every frame, predicts missing remote inputs, and rewinds only the frames that changed when the truth arrives late. moonroll gives that loop to MoonBit hosts as six small packages: contracts, rollback replay, snapshot replication, transport adapters, formal invariants and a one-call facade.

## Install

```bash
moon add moonbitstack/moonroll
```

Requires the MoonBit toolchain (`mooncakes` resolves the `moonbitstack` dependencies). The library builds on `wasm`, `wasm-gc`, `js` and `native`.

## Three methods drive the recorder

moonroll never owns your world. Implement `SimState` once:

| Method | What it does | Recorder key |
|:--|:--|:--:|
| `save(Self) -> Bytes` | Writes the deterministic world image for the current frame | **REC** |
| `load(Self, Bytes) -> Unit` | Restores a saved image byte-for-byte | **REW** |
| `step(Self, Array[Bytes]) -> Unit` | Advances one frame from one input slice per player | **PLAY** |

A simulation for a two-player counter looks like this:

```mbt
///|
priv struct WalkSim {
  mut sum : Int32
}

///|
impl @spec.SimState for WalkSim with fn save(self) {
  Bytes::from_array([
    (self.sum & 0xFF).to_byte(),
    ((self.sum >> 8) & 0xFF).to_byte(),
    ((self.sum >> 16) & 0xFF).to_byte(),
    ((self.sum >> 24) & 0xFF).to_byte(),
  ])
}

///|
impl @spec.SimState for WalkSim with fn load(self, data) {
  self.sum = data[0].to_int() |
    (data[1].to_int() << 8) |
    (data[2].to_int() << 16) |
    (data[3].to_int() << 24)
}

///|
impl @spec.SimState for WalkSim with fn step(self, inputs) {
  for inp in inputs {
    self.sum += inp[0].to_int()
  }
}
```

## Quick start

```mbt
///|
test "rollback keeps the world in step" {
  let sim : WalkSim = { sum: 0, }
  let session = @moonroll.new_session(
    num_players=2, max_rollback=16,
  )
  // REC: save frame 0 and run it with white predicted as 0
  let take = session.advance_frame(sim, 0, b"\x01")
  assert_eq(sim.sum, 1)
  // REW: the real white byte arrives late and differs
  let rewound = session.on_remote_input(sim, 1, 0, b"\x02")
  assert_eq(rewound, true)
  assert_eq(session.rollback_count, 1)
  assert_eq(sim.sum, 3)
  // SyncTest seals the take: same inputs, same xxhash64 digest
  assert_eq(@moonroll.synctest(sim, [[b"\x01", b"\x02"]], check_distance=1), true)
  ignore(take)
}
```

## Packages

| Package | Responsibility |
|:--|:--|
| `moonroll` | Facade: `new_session`, `checksum`, `delta_encode`, `delta_decode`, `synctest` |
| `moonroll/spec` | Contracts: `Snapshot`, `InputPacket`, `SimState`, `Transport` |
| `moonroll/ggpo` | `RollbackSession` input prediction and replay, `SyncTestRunner`, `state_checksum` (xxhash64) |
| `moonroll/repl` | `delta_encode` / `delta_decode` (XOR + zero-run RLE), `InterpBuffer` |
| `moonroll/net` | Input packet wire codec, `LoopbackTransport`, shared-memory `ShmTransport` |
| `moonroll/laws` | Five formally checked invariants for windows, ring slots, delay bounds and snapshot lengths |

## What is inside

- **Input prediction** — frames advance immediately; a silent peer repeats its last confirmed input and is corrected when a real packet lands.
- **Bounded snapshot ring** — snapshots are stored by frame and trimmed outside `max_rollback` (16 frames by default).
- **Rollback replay** — a mismatch reloads the snapshot at the bad frame, replays up to the present and rewrites snapshots and digests in place.
- **SyncTest verification** — replays from stored snapshots and compares xxhash64 checksums to catch nondeterminism at the exact frame.
- **Delta snapshots** — `delta_encode` XORs two state images and folds zero runs into two-byte marks; `delta_decode` restores the image.
- **Interpolation** — `InterpBuffer` linearly samples timestamped replication values between received updates.
- **Transport-agnostic wire** — implement `Transport` (`send` / `recv`) for UDP, QUIC, shared memory or your own signalling; `net` includes loopback and `moonsync/shm` adapters plus a compact input packet codec.
- **Formal invariants** — `moonroll/laws` carries `moon prove` obligations for rollback bounds and ring indexing.

## Transport contract

| Method | Role |
|:--|:--|
| `send(Self, Int32, Bytes) -> Unit` | Hand one payload to a peer id |
| `recv(Self) -> Array[(Int32, Bytes)]` | Drain received `(peer, payload)` pairs |

`encode_input_packet` / `decode_input_packet` map `InputPacket` to five header bytes (player + little-endian frame) followed by the input bytes.

## Conformance

| Suite | Scope | Command |
| :---: | :--- | :--- |
| Four-target unit tests | `spec`, `ggpo`, `repl`, `net` and `laws` | `moon test --target all` |
| Formal laws | Rollback windows, ring slots, delay bounds and snapshot lengths | `moon prove src/laws` |
| Docs and showcase | API reference, snippet compilation and site checks | `python3 scripts/gen_api.py && python3 scripts/check_snippets.py && python3 scripts/check_site.py` |

## Documentation

- [Homepage](https://moonbitstack.github.io/moonroll/) — the state recorder, a live rollback deck and a tape log.
- [Kifu showcase](https://moonbitstack.github.io/moonroll/showcase.html) — a playable 9×9 board driven by the compiled engine in the browser.
- [Guide](https://moonbitstack.github.io/moonroll/guide.html) — progressive, compiled snippets from `SimState` to transports.
- [API reference](https://moonbitstack.github.io/moonroll/api.html) — generated from the package interfaces and doc comments.

## License

Apache-2.0. See [LICENSE](LICENSE).
