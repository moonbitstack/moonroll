///|
/// Hard decoding and buffering limits that protect rollback and replication
/// endpoints from malformed or oversized payloads.
#derive(Eq, Debug)
pub(all) struct Limits {
  max_packet_bytes : Int32
  max_inputs_per_packet : Int32
  max_input_bytes : Int32
  max_snapshot_bytes : Int32
  max_rollback_frames : Int32
  max_entities : Int32
  max_rewind_ms : Int64
}

///|
/// Safe default limits suitable for fast action games and P2P rollback.
pub fn Limits::default() -> Limits {
  {
    max_packet_bytes: 1400,
    max_inputs_per_packet: 16,
    max_input_bytes: 64,
    max_snapshot_bytes: 1_048_576,
    max_rollback_frames: 64,
    max_entities: 8192,
    max_rewind_ms: 400L,
  }
}

///|
/// Configuration for a deterministic GGPO rollback session.
#derive(Eq, Debug)
pub(all) struct RollConfig {
  num_players : Int32
  max_rollback : Int32
  input_delay : Int32
  input_size : Int32
  checksum_interval : Int32
  disconnect_timeout_ms : Int64
  disconnect_notify_start_ms : Int64
  redundant_inputs : Int32
  limits : Limits
}

///|
/// Default 2-player rollback configuration.
pub fn RollConfig::default() -> RollConfig {
  {
    num_players: 2,
    max_rollback: 16,
    input_delay: 0,
    input_size: 1,
    checksum_interval: 30,
    disconnect_timeout_ms: 3000L,
    disconnect_notify_start_ms: 1000L,
    redundant_inputs: 4,
    limits: Limits::default(),
  }
}

///|
/// Validate `RollConfig` invariants before creating a session.
pub fn RollConfig::validate(self : RollConfig) -> Unit raise RollError {
  if self.num_players <= 0 {
    raise RollError::Malformed("num_players must be positive")
  }
  if self.max_rollback <= 0 ||
    self.max_rollback > self.limits.max_rollback_frames {
    raise RollError::LimitExceeded(
      limit=self.limits.max_rollback_frames,
      actual=self.max_rollback,
    )
  }
  if self.input_delay < 0 || self.input_delay > 8 {
    raise RollError::Malformed("input_delay must be in 0..8")
  }
  if self.input_size <= 0 || self.input_size > self.limits.max_input_bytes {
    raise RollError::LimitExceeded(
      limit=self.limits.max_input_bytes,
      actual=self.input_size,
    )
  }
  if self.checksum_interval < 0 {
    raise RollError::Malformed("checksum_interval must be non-negative")
  }
  if self.redundant_inputs <= 0 ||
    self.redundant_inputs > self.limits.max_inputs_per_packet {
    raise RollError::LimitExceeded(
      limit=self.limits.max_inputs_per_packet,
      actual=self.redundant_inputs,
    )
  }
}

///|
/// Configuration for authoritative snapshot replication, interpolation, AOI,
/// and lag compensation.
#derive(Eq, Debug)
pub(all) struct ReplConfig {
  mtu_bytes : Int32
  max_rewind_ms : Int64
  interp_delay_ms : Double
  min_interp_ms : Double
  max_interp_ms : Double
  aoi_cell_size : Double
  aoi_radius : Double
  reconcile_epsilon : Double
  limits : Limits
}

///|
/// Default authoritative replication configuration (1200-byte MTU budget).
pub fn ReplConfig::default() -> ReplConfig {
  {
    mtu_bytes: 1200,
    max_rewind_ms: 400L,
    interp_delay_ms: 100.0,
    min_interp_ms: 33.0,
    max_interp_ms: 250.0,
    aoi_cell_size: 32.0,
    aoi_radius: 128.0,
    reconcile_epsilon: 0.01,
    limits: Limits::default(),
  }
}

///|
/// Validate `ReplConfig` invariants.
pub fn ReplConfig::validate(self : ReplConfig) -> Unit raise RollError {
  if self.mtu_bytes <= 0 || self.mtu_bytes > self.limits.max_packet_bytes {
    raise RollError::LimitExceeded(
      limit=self.limits.max_packet_bytes,
      actual=self.mtu_bytes,
    )
  }
  if self.max_rewind_ms < 0L || self.max_rewind_ms > self.limits.max_rewind_ms {
    raise RollError::Malformed("max_rewind_ms out of limits")
  }
  if self.min_interp_ms < 0.0 || self.max_interp_ms < self.min_interp_ms {
    raise RollError::Malformed("invalid interpolation delay bounds")
  }
  if self.aoi_cell_size <= 0.0 || self.aoi_radius < 0.0 {
    raise RollError::Malformed("invalid AOI grid dimensions")
  }
}
