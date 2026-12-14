---
name: moonroll
description: Use when building deterministic GGPO rollback sessions, SyncTest checksum verification, or delta snapshot replication in MoonBit with moonroll.
---

# moonroll

## Core Workflow

1. Implement `@spec.SimState` (`save`, `load`, `step`) on your deterministic simulation state.
2. Create a `@moonroll.new_session(...)` and step frames with `.advance_frame` / `.on_remote_input`.
3. Validate determinism with `@moonroll.synctest(state, frames)` and compress state diffs with `@moonroll.delta_encode` / `@moonroll.delta_decode`.
