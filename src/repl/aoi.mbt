///|
/// Internal 3D position stored in `AoiGrid`.
#derive(Eq, Debug)
pub(all) struct AoiPos {
  x : Double
  y : Double
  z : Double
}

///|
/// Spatial hash grid for 2D/3D Area-of-Interest (AOI) filtering.
#derive(Debug)
pub(all) struct AoiGrid {
  cell_size : Double
  positions : Map[Int32, AoiPos]
}

///|
/// Create an `AoiGrid` with cell width `cell_size` (must be positive).
pub fn AoiGrid::new(cell_size~ : Double = 32.0) -> AoiGrid {
  let cs = if cell_size > 1.0e-6 { cell_size } else { 32.0 }
  { cell_size: cs, positions: Map([]), }
}

///|
/// Insert or update an entity's world position.
pub fn AoiGrid::upsert(
  self : AoiGrid,
  id : Int32,
  x : Double,
  y : Double,
  z~ : Double = 0.0,
) -> Unit {
  self.positions[id] = { x, y, z, }
}

///|
/// Remove an entity from the spatial grid.
pub fn AoiGrid::remove(self : AoiGrid, id : Int32) -> Unit {
  self.positions.remove(id)
}

///|
/// Query all entity IDs within spherical distance `radius` of `(x, y, z)`.
/// Results are sorted in ascending ID order for deterministic packet packing.
pub fn AoiGrid::query(
  self : AoiGrid,
  x : Double,
  y : Double,
  radius : Double,
  z~ : Double = 0.0,
) -> Array[Int32] {
  let r = if radius >= 0.0 { radius } else { 0.0 }
  let r2 = r * r
  let out : Array[Int32] = []
  self.positions.each(fn(id, pos) {
    let dx = pos.x - x
    let dy = pos.y - y
    let dz = pos.z - z
    if dx * dx + dy * dy + dz * dz <= r2 {
      out.push(id)
    }
  })
  out.sort()
  out
}

///|
/// Compute `(entered, left)` entity ID diffs between two sorted AOI sets.
pub fn AoiGrid::diff_membership(
  self : AoiGrid,
  prev : Array[Int32],
  curr : Array[Int32],
) -> (Array[Int32], Array[Int32]) {
  ignore(self)
  let entered : Array[Int32] = []
  let left : Array[Int32] = []
  for id in curr {
    if !prev.contains(id) {
      entered.push(id)
    }
  }
  for id in prev {
    if !curr.contains(id) {
      left.push(id)
    }
  }
  (entered, left)
}

///|
/// One candidate entity update considered by `PriorityPacker`.
#derive(Debug)
pub(all) struct PackItem {
  id : Int32
  size_bytes : Int32
  base_priority : Double
  dist_weight : Double
  mut accumulator : Double
}

///|
/// Create a candidate replication item.
pub fn PackItem::new(
  id : Int32,
  size_bytes : Int32,
  base_priority~ : Double = 1.0,
  dist_weight~ : Double = 1.0,
) -> PackItem {
  {
    id,
    size_bytes: if size_bytes > 0 {
      size_bytes
    } else {
      0
    },
    base_priority: if base_priority >= 0.0 {
      base_priority
    } else {
      0.0
    },
    dist_weight: if dist_weight > 1.0e-6 {
      dist_weight
    } else {
      1.0
    },
    accumulator: 0.0,
  }
}

///|
/// Priority-accumulator packet packer (Glenn Fiedler pattern) enforcing a strict
/// `mtu_bytes` ceiling while preventing distant low-priority entities from
/// starving forever.
#derive(Eq, Debug)
pub(all) struct PriorityPacker {
  mtu_bytes : Int32
}

///|
/// Create a `PriorityPacker` capped at `mtu_bytes` per outgoing packet.
pub fn PriorityPacker::new(mtu_bytes~ : Int32 = 1200) -> PriorityPacker {
  { mtu_bytes: if mtu_bytes > 0 { mtu_bytes } else { 0 }, }
}

///|
/// Accumulate priorities, select highest-priority items that fit within
/// `mtu_bytes`, reset sent accumulators to `0.0`, and return `(selected_ids,
/// total_bytes_used)` where `total_bytes_used <= mtu_bytes`.
pub fn PriorityPacker::pack(
  self : PriorityPacker,
  items : Array[PackItem],
) -> (Array[Int32], Int32) {
  let n = items.length()
  let indices : Array[Int32] = []
  for i = 0; i < n; i = i + 1 {
    items[i].accumulator += items[i].base_priority / items[i].dist_weight
    indices.push(i)
  }
  // Sort indices by descending accumulator, tie-break by entity id ascending
  indices.sort_by(fn(a, b) {
    let pa = items[a].accumulator
    let pb = items[b].accumulator
    if pa > pb {
      -1
    } else if pa < pb {
      1
    } else if items[a].id < items[b].id {
      -1
    } else if items[a].id > items[b].id {
      1
    } else {
      0
    }
  })
  let selected : Array[Int32] = []
  let mut used = 0
  for idx in indices {
    let sz = items[idx].size_bytes
    if sz >= 0 && used + sz <= self.mtu_bytes {
      selected.push(items[idx].id)
      used += sz
      items[idx].accumulator = 0.0
    }
  }
  (selected, used)
}
