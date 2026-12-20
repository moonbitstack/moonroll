///|
priv struct BoardSim {
  cells : Array[Byte]
}

///|
fn new_board() -> BoardSim {
  { cells: Array::make(81, b'\x00'), }
}

///|
impl @spec.SimState for BoardSim with fn save(self) {
  Bytes::from_array(self.cells.copy())
}

///|
impl @spec.SimState for BoardSim with fn load(self, data) {
  for i = 0; i < 81; i = i + 1 {
    self.cells[i] = if i < data.length() { data[i] } else { b'\x00' }
  }
}

///|
impl @spec.SimState for BoardSim with fn step(self, inputs) {
  let n = if inputs.length() < 2 { inputs.length() } else { 2 }
  for p = 0; p < n; p = p + 1 {
    let inp = inputs[p]
    if inp.length() > 0 {
      let v = inp[0].to_int()
      if v >= 1 && v <= 81 {
        let idx = v - 1
        if self.cells[idx] == b'\x00' {
          self.cells[idx] = if p == 0 { b'\x01' } else { b'\x02' }
        }
      }
    }
  }
}

///|
fn board_save(sim : BoardSim) -> Bytes {
  (sim as &@spec.SimState).save()
}

///|
fn BoardSim::board_json(self : BoardSim) -> String {
  let mut out = "["
  for i = 0; i < 81; i = i + 1 {
    if i > 0 {
      out += ","
    }
    out += self.cells[i].to_int().to_string()
  }
  out + "]"
}

///|
fn bool_json(b : Bool) -> String {
  if b {
    "true"
  } else {
    "false"
  }
}

///|
fn clamp_i32(x : Int32, lo : Int32, hi : Int32) -> Int32 {
  if x < lo {
    lo
  } else if x > hi {
    hi
  } else {
    x
  }
}

///|
fn cell_byte(value : Int32) -> Bytes {
  let v = clamp_i32(value, 0, 255)
  Bytes::from_array([v.to_byte()])
}

///|
/// Run a complete two-player rollback take on the deterministic demo board and
/// return every frame's hash, rollback flag and board state as JSON.
#export_name("mr_tape_scenario")
pub fn tape_scenario(latency : Int32, steps : Int32, inject : Bool) -> String {
  let lat = clamp_i32(latency, 0, 6)
  let n = clamp_i32(steps, 1, 16)
  let sim = new_board()
  let sess = @moonroll.new_session(
    num_players=2,
    max_rollback=16,
    input_delay=0,
    input_size=1,
  )
  let local_plan : Array[Int32] = [
    40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55,
  ]
  let remote_plan : Array[Int32] = [
    58, 58, 60, 60, 62, 62, 64, 64, 66, 66, 68, 68, 70, 70, 72, 72,
  ]
  let mut pending : Array[(Int32, Int32)] = []
  let mut steps_json = "["
  for t = 0; t < n; t = t + 1 {
    let local_val = local_plan[t % local_plan.length()] + 1
    let _ = sess.advance_frame(sim as &@spec.SimState, 0, cell_byte(local_val))
    let remote_val = if inject {
      remote_plan[t % remote_plan.length()] + 1
    } else {
      0
    }
    pending.push((t, remote_val))
    let before = @moonroll.checksum(board_save(sim))
    let inner : Array[(Int32, Int32)] = []
    let mut rolled_any = false
    let mut rewound_to : Int32 = -1
    for item in pending {
      let (pf, pv) = item
      if pf + lat <= t {
        let rolled = sess.on_remote_input(
          sim as &@spec.SimState,
          1,
          pf,
          cell_byte(pv),
        )
        if rolled {
          rolled_any = true
          if rewound_to < 0 {
            rewound_to = pf
          }
        }
      } else {
        inner.push(item)
      }
    }
    pending = inner
    let after = @moonroll.checksum(board_save(sim))
    if t > 0 {
      steps_json += ","
    }
    steps_json += "{\"frame\":" +
      (t + 1).to_string() +
      ",\"rolled\":" +
      bool_json(rolled_any) +
      ",\"rewound\":" +
      rewound_to.to_string() +
      ",\"prevHash\":\"" +
      before.to_string() +
      "\",\"hash\":\"" +
      after.to_string() +
      "\",\"rollbacks\":" +
      sess.rollback_count.to_string() +
      ",\"board\":" +
      sim.board_json() +
      "}"
  }
  steps_json += "]"
  let final_hash = @moonroll.checksum(board_save(sim))
  "{\"frames\":" +
  sess.current_frame.to_string() +
  ",\"rollbacks\":" +
  sess.rollback_count.to_string() +
  ",\"hash\":\"" +
  final_hash.to_string() +
  "\",\"latency\":" +
  lat.to_string() +
  ",\"steps\":" +
  steps_json +
  "}"
}

///|
priv struct KifuStudio {
  mut sim : BoardSim
  mut session : @ggpo.RollbackSession
  mut pending : Array[(Int32, Int32)]
  mut log : Array[(Int32, Int32, Int32, Bool)]
  mut latency : Int32
}

///|
fn new_kifu() -> KifuStudio {
  {
    sim: new_board(),
    session: @moonroll.new_session(
      num_players=2,
      max_rollback=16,
      input_delay=0,
      input_size=1,
    ),
    pending: [],
    log: [],
    latency: 2,
  }
}

///|
let kifu : KifuStudio = new_kifu()

///|
/// The remote player's planned inputs: pairs of identical values so repeated
/// frames match the local prediction while a changed value exposes a mismatch.
fn kifu_remote_value(frame : Int32) -> Int32 {
  let plan : Array[Int32] = [
    74, 74, 76, 76, 78, 78, 56, 56, 58, 58, 60, 60, 62, 62, 64, 64, 66, 66, 72, 72,
    70, 70, 54, 54, 52, 52,
  ]
  plan[frame % plan.length()] + 1
}

///|
fn kifu_state_json(events : String, ignored : Bool) -> String {
  let board = kifu.sim.board_json()
  let mut pending_json = "["
  let mut pi = 0
  for item in kifu.pending {
    let (pf, _pv) = item
    if pi > 0 {
      pending_json += ","
    }
    pending_json += pf.to_string()
    pi += 1
  }
  pending_json += "]"
  let mut log_json = "["
  let mut li = 0
  for item in kifu.log {
    let (lf, lp, lv, lr) = item
    if li > 0 {
      log_json += ","
    }
    log_json += "[" +
      lf.to_string() +
      "," +
      lp.to_string() +
      "," +
      lv.to_string() +
      "," +
      bool_json(lr) +
      "]"
    li += 1
  }
  log_json += "]"
  let hash = @moonroll.checksum(board_save(kifu.sim))
  "{\"ignored\":" +
  bool_json(ignored) +
  ",\"frame\":" +
  kifu.session.current_frame.to_string() +
  ",\"rollbacks\":" +
  kifu.session.rollback_count.to_string() +
  ",\"hash\":\"" +
  hash.to_string() +
  "\",\"latency\":" +
  kifu.latency.to_string() +
  ",\"board\":" +
  board +
  ",\"pending\":" +
  pending_json +
  ",\"log\":" +
  log_json +
  ",\"events\":" +
  events +
  "}"
}

///|
/// Reset the interactive kifu board session with a wire latency in frames.
#export_name("mr_kifu_reset")
pub fn kifu_reset(latency : Int32) -> String {
  kifu.sim = new_board()
  kifu.session = @moonroll.new_session(
    num_players=2,
    max_rollback=16,
    input_delay=0,
    input_size=1,
  )
  kifu.pending = []
  kifu.log = []
  kifu.latency = clamp_i32(latency, 0, 6)
  kifu_state_json("[]", false)
}

///|
/// Local player places a stone at `cell` (0..80, -1 for pass). The session
/// predicts the remote input, advances one frame, then delivers any remote
/// inputs whose latency has elapsed, calling the real rollback engine.
#export_name("mr_kifu_play")
pub fn kifu_play(cell : Int32, latency : Int32) -> String {
  let lat = clamp_i32(latency, 0, 6)
  kifu.latency = lat
  if cell >= 0 && cell < 81 && kifu.sim.cells[cell] != b'\x00' {
    return kifu_state_json("[]", true)
  }
  let value = if cell >= 0 && cell < 81 { cell + 1 } else { 0 }
  let f = kifu.session.current_frame
  let _ = kifu.session.advance_frame(
    kifu.sim as &@spec.SimState,
    0,
    cell_byte(value),
  )
  kifu.log.push((f, 0, value, false))
  kifu.pending.push((f, kifu_remote_value(f)))
  let mut events = "["
  let mut evn = 0
  let rest : Array[(Int32, Int32)] = []
  for item in kifu.pending {
    let (pf, pv) = item
    if pf + lat <= f {
      let rolled = kifu.session.on_remote_input(
        kifu.sim as &@spec.SimState,
        1,
        pf,
        cell_byte(pv),
      )
      kifu.log.push((pf, 1, pv, rolled))
      if evn > 0 {
        events += ","
      }
      events += "{\"frame\":" +
        pf.to_string() +
        ",\"value\":" +
        pv.to_string() +
        ",\"rolled\":" +
        bool_json(rolled) +
        "}"
      evn += 1
    } else {
      rest.push(item)
    }
  }
  kifu.pending = rest
  events += "]"
  kifu_state_json(events, false)
}

///|
/// Run the SyncTest checker on a fixed four-frame deterministic scenario.
#export_name("mr_kifu_synctest")
pub fn kifu_synctest() -> String {
  let sim = new_board()
  let frames : Array[Array[Bytes]] = [
    [cell_byte(41), cell_byte(59)],
    [cell_byte(42), cell_byte(42)],
    [cell_byte(43), cell_byte(60)],
    [cell_byte(44), cell_byte(45)],
  ]
  let ok = @moonroll.synctest(sim, frames, check_distance=2)
  let delta = @moonroll.delta_encode(frames[0][0], frames[1][0])
  "{\"ok\":" +
  bool_json(ok) +
  ",\"frames\":4,\"checkDistance\":2,\"sampleDeltaBytes\":" +
  delta.length().to_string() +
  "}"
}
