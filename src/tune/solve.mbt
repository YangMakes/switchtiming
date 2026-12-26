///|
/// Bellman–Ford from a virtual source with a zero edge to every vertex.
/// Feasible potentials yield dwell times by differencing. On the final
/// pass a change witnesses a negative cycle in the predecessor graph.
fn Context::feasible(
  self : Context,
  lateness : Int64,
  change : Int32,
) -> Result[Array[Int32], Conflict] {
  let edges = self.bounds(lateness, change)
  let n = self.spec.slots.length() + 1
  let distance = Array::make(n, 0L)
  let previous = Array::make(n, -1)
  let mut updated = -1
  for _ in 0..<n {
    updated = -1
    for i, edge in edges {
      let cost = distance[edge.from] + edge.bound
      if cost < distance[edge.to] {
        distance[edge.to] = cost
        previous[edge.to] = i
        updated = edge.to
      }
    }
    if updated == -1 {
      return Ok(
        Array::makei(n - 1, i => (distance[i + 1] - distance[i]).to_int()),
      )
    }
  }
  let mut current = updated
  for _ in 0..<n {
    current = edges[previous[current]].from
  }
  let start = current
  let cycle : Array[Bound] = []
  while true {
    let edge = edges[previous[current]]
    cycle.push(edge)
    current = edge.from
    if current == start {
      break
    }
  }
  Err({ cycle: cycle.rev(), })
}

///|
/// Minimize the largest signed deadline overrun across all items, then
/// minimize the largest absolute edit to any one slot. All results are
/// exact to 1 ms. Err certifies no schedule can preserve all appearances.
pub fn Problem::solve(
  self : Problem,
) -> Result[Solution, Conflict] raise @scan.InputError {
  let ctx = self.context()
  let cap = ctx.period
  let mut high = (ctx.baseline + cap).to_int64()
  if ctx.feasible(high, cap) is Err(cut) {
    return Err(cut)
  }
  // A deadline is non-negative and at most Int32::MAX. Signed search
  // endpoints are widened before subtraction.
  let mut low = -2147483647L
  while low < high {
    let mid = low + (high - low) / 2L
    if ctx.feasible(mid, cap) is Ok(_) {
      high = mid
    } else {
      low = mid + 1L
    }
  }
  let optimal = high
  let mut a = 0
  let mut b = cap
  while a < b {
    let mid = a + (b - a) / 2
    if ctx.feasible(optimal, mid) is Ok(_) {
      b = mid
    } else {
      a = mid + 1
    }
  }
  guard ctx.feasible(optimal, b) is Ok(durations) else {
    abort("missing optimal schedule")
  }
  guard ctx.feasible(optimal - 1L, cap) is Err(earlier) else {
    abort("missing timing certificate")
  }
  let closer = if b == 0 {
    None
  } else {
    guard ctx.feasible(optimal, b - 1) is Err(conflict) else {
      abort("missing edit certificate")
    }
    Some(conflict)
  }
  Ok({
    durations,
    max_lateness: optimal.to_int(),
    peak_change: b,
    earlier,
    closer,
  })
}
