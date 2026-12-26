///|
/// Independent, deliberately slow reference. Expand the raw input into a
/// per-tick tape. This code never sees merged runs, eroded bands, graph
/// labels or the cost curve.
priv struct Tape {
  rows : Array[Array[@switchtiming.Action]]
  ids : Map[String, Int32]
  timing : @switchtiming.Timing
}

///|
fn tape(
  pages : Array[@switchtiming.Page],
  timing : @switchtiming.Timing,
) -> Tape {
  let rows : Array[Array[@switchtiming.Action]] = []
  let ids : Map[String, Int32] = Map([])
  for i, page in pages {
    ids[page.id] = i
    let row : Array[@switchtiming.Action] = []
    for slot in page.slots {
      for _ in 0..<slot.ms {
        row.push(slot.action)
      }
    }
    rows.push(row)
  }
  { rows, ids, timing, }
}

///|
fn Tape::best(
  self : Tape,
  page : Int32,
  phase : Int32,
  ready : Int32,
  suffix : Array[(Int32, Int32)?],
) -> (Int32, Int32)? {
  let row = self.rows[page]
  let p = row.length()
  let t = self.timing
  let mut result : (Int32, Int32)? = None
  for wait in ready..<(ready + p) {
    let earliest = phase + wait + t.delay_min
    let action = row[earliest % p]
    let mut safe = true
    for
      tick in (earliest - t.settle)..<(phase +
      wait +
      t.delay_max +
      t.reserve +
      1) {
      if row[(tick % p + p) % p] != action {
        safe = false
        break
      }
    }
    if !safe {
      continue
    }
    let tail = match action {
      Select("goal") => Some((0, 0))
      Select(_) => None
      Enter(id) => suffix[self.ids[id]]
    }
    if tail is Some((time, presses)) {
      let cost = wait + t.delay_max + time
      match result {
        Some((prev, n)) if prev < cost || (prev == cost && n <= presses + 1) =>
          ()
        _ => result = Some((cost, presses + 1))
      }
    }
  }
  result
}

///|
/// Exhaustively enumerate waits with a bounded number of remaining presses.
/// An optimal reset path can visit each reset state at most once. The
/// initial state may have an arbitrary phase and a different waiting rule.
fn Tape::reference(self : Tape) -> Array[(Int32, Int32)?] {
  let n = self.rows.length()
  let mut suffix : Array[(Int32, Int32)?] = Array::make(n, None)
  for _ in 0..<n {
    let prev = suffix
    suffix = Array::makei(n, i => self.best(i, 0, self.timing.repeat, prev))
  }
  Array::makei(self.rows[0].length(), p => {
    self.best(0, p, self.timing.first, suffix)
  })
}

///|
fn verify_table(
  pages : Array[@switchtiming.Page],
  t : @switchtiming.Timing,
) -> Int32 raise {
  let raw = tape(pages, t)
  let expected = raw.reference()
  let board = @switchtiming.compile(pages)
  let plan = board.plan("p0", "goal", t)
  let times : Array[Int32] = []
  let mut worst_phase = 0
  let mut worst = -1
  for phase, pair in expected {
    @debug.assert_eq(board.focus("p0", phase), raw.rows[0][phase])
    match pair {
      None => {
        @debug.assert_eq(plan.route(phase), None)
        @debug.assert_eq(plan.latency(phase), None)
        @debug.assert_eq(plan.summary(), None)
        assert_false(plan.reachable())
      }
      Some((cost, count)) => {
        times.push(cost)
        if cost > worst {
          worst = cost
          worst_phase = phase
        }
        @debug.assert_eq(plan.latency(phase), Some(cost))
        let route = plan.route(phase).unwrap()
        @debug.assert_eq(route.latest, cost)
        @debug.assert_eq(route.steps.length(), count)
        @debug.assert_eq(
          route.earliest,
          cost - count * (t.delay_max - t.delay_min),
        )
        plan.verify(phase, route)
        let early = plan.replay(phase, route, Array::make(count, t.delay_min))
        let late = plan.replay(phase, route, Array::make(count, t.delay_max))
        @debug.assert_eq(early[count - 1].at, route.earliest)
        @debug.assert_eq(late[count - 1].at, route.latest)
        @debug.assert_eq(late[count - 1].action, Select("goal"))
      }
    }
  }
  let n = expected.length()
  if times.is_empty() {
    assert_true(plan.spans().is_empty())
    @debug.assert_eq(plan.coverage(2000).misses, [{ start: 0, stop: n, }])
    match plan.diagnose() {
      Blocked(frontier) => assert_false(frontier.is_empty())
      Disconnected => ()
      Available => fail("unexpected route")
    }
  } else {
    @debug.assert_eq(plan.diagnose(), Available)
    @debug.assert_eq(times.length(), n)
    times.sort()
    let s = plan.summary().unwrap()
    @debug.assert_eq(s.best, times[0])
    @debug.assert_eq(s.worst, worst)
    @debug.assert_eq(s.worst_phase, worst_phase)
    @debug.assert_eq(s.median, times[(n - 1) / 2])
    @debug.assert_eq(s.p95, times[(95 * n - 1) / 100])
    let mut cursor = 0
    for span in plan.spans() {
      @debug.assert_eq(span.start, cursor)
      assert_true(span.stop > span.start)
      cursor = span.stop
    }
    @debug.assert_eq(cursor, n)
    for d in 0..<(worst + 2) {
      let result = plan.coverage(d)
      let missed = Array::make(n, false)
      let mut last = -1
      for gap in result.misses {
        assert_true(gap.start > last && gap.start < gap.stop && gap.stop <= n)
        for i in gap.start..<gap.stop {
          missed[i] = true
        }
        last = gap.stop
      }
      let mut count = 0
      for phase, pair in expected {
        let (cost, _) = pair.unwrap()
        @debug.assert_eq(missed[phase], cost > d)
        if cost <= d {
          count += 1
        }
      }
      @debug.assert_eq(result.on_time, count)
      @debug.assert_eq(result.total, n)
    }
  }
  n
}

///|
test "compare 1500 deterministic menu graphs with per-tick search" {
  let mut seed = 5491
  fn draw(bound : Int32) -> Int32 {
    seed = (seed * 25173 + 13849) % 65521
    seed % bound
  }
  let mut phases = 0
  for _ in 0..<1500 {
    let n = draw(4) + 1
    let pages : Array[@switchtiming.Page] = []
    for j in 0..<n {
      let slots : Array[@switchtiming.Slot] = []
      for _ in 0..<(draw(6) + 1) {
        let action : @switchtiming.Action = match draw(5) {
          0 => Select("goal")
          1 => Select("other")
          2 => Select("skip")
          _ => Enter("p\{draw(n)}")
        }
        slots.push({ action, ms: draw(5) + 1, })
      }
      if j == n - 1 {
        slots.push({ action: Select("goal"), ms: draw(4) + 1, })
      }
      pages.push({ id: "p\{j}", slots, })
    }
    let low = draw(7)
    let timing : @switchtiming.Timing = {
      first: draw(14),
      repeat: draw(8),
      delay_min: low,
      delay_max: low + draw(4),
      settle: draw(3),
      reserve: draw(3),
    }
    phases += verify_table(pages, timing)
  }
  @debug.assert_eq(phases, 16552)
}
