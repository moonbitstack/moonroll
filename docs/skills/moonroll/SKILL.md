---
name: moonroll
description: Use when building deterministic GGPO rollback sessions, input prediction, SyncTest xxhash64 checks, XOR-RLE snapshot deltas or transport adapters in MoonBit with moonroll.
---

# moonroll

Deterministic frame-sync and rollback netcode for MoonBit. The engine owns prediction, a bounded snapshot ring, replay, SyncTest verification and delta replication; your host owns the simulation world and one transport.

## Install

```bash
moon add moonbitstack/moonroll
```

## Core workflow

1. Implement `@spec.SimState` on your deterministic simulation: `save` returns a byte image, `load` restores it, `step(inputs)` advances one frame from one input slice per player.
2. Create a session with `@moonroll.new_session(...)` and call `advance_frame(state, local_player, input)` to save a snapshot, record the local input, predict missing remote inputs and step.
3. Deliver remote inputs with `on_remote_input(state, player, frame, bytes)`. A mismatch reloads the frame snapshot, replays to the present, rewrites snapshots and returns `true`.
4. Validate determinism with `@moonroll.synctest(state, frames, check_distance=...)` and compress state images with `@moonroll.delta_encode` / `@moonroll.delta_decode`.

```mbt
///|
priv struct CounterSim {
  mut total : Int32
}

///|
impl @spec.SimState for CounterSim with fn save(self) {
  Bytes::from_array([(self.total & 0xFF).to_byte()])
}

///|
impl @spec.SimState for CounterSim with fn load(self, data) {
  self.total = data[0].to_int()
}

///|
impl @spec.SimState for CounterSim with fn step(self, inputs) {
  for inp in inputs {
    self.total += inp[0].to_int()
  }
}

///|
test "skill example" {
  let sim : CounterSim = { total: 0, }
  let session = @moonroll.new_session(num_players=2, max_rollback=16)
  let digest = session.advance_frame(sim, 0, b"\x01")
  assert_eq(sim.total, 1)
  assert_eq(session.on_remote_input(sim, 1, 0, b"\x02"), true)
  assert_eq(session.rollback_count, 1)
  assert_eq(sim.total, 3)
  assert_eq(@moonroll.synctest(sim, [[b"\x01", b"\x02"]], check_distance=1), true)
  ignore(digest)
}
```

## Rules and pitfalls

- `save` must capture every piece of state that affects `step`; maps must iterate deterministically and no wall clock, unseeded RNG or host pointer may leak into `step`.
- `max_rollback` (default 16) bounds how far back `on_remote_input` can repair a frame; older snapshots are pruned. A pruned frame returns `false` without replay.
- A remote input that equals the prediction returns `false` and costs nothing; `rollback_count` only increments on real mispredictions.
- `input_delay` stores local inputs ahead by that many frames, trading latency for fewer rollbacks.
- `@moonroll.delta_encode` and `delta_decode` are pure XOR + zero-run RLE helpers over fixed-size images; use `@repl.InterpBuffer` to sample timestamped replication values smoothly.
- Transports implement `@spec.Transport` (`send(peer, bytes)` / `recv()`); `@net` ships a wire packet codec, `LoopbackTransport` and `ShmTransport`.
- Use `@moonroll.new_session(...)` defaults (two players, 16-frame window, one-byte inputs) unless the game needs more seats or wider inputs.
