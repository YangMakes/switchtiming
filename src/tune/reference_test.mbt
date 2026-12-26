///|
/// Small exhaustive reference. Enumerate allocations, then enumerate
/// guarded press instants on a tape of individual slot indices. This
/// calculation knows nothing about prefix constraints or negative cycles.
fn score(problem : @tune.Problem, lengths : Array[Int32]) -> (Int32, Int32)? {
  let tape : Array[Int32] = []
  let t = problem.timing
  let mut edit = 0
  for i, ms in lengths {
    for _ in 0..<ms {
      tape.push(i)
    }
    edit = edit.max((ms - problem.slots[i].ms).abs())
  }
  let p = tape.length()
  let legal = Array::make(p, -1)
  let covered = Array::make(lengths.length(), false)
  for phase in 0..<p {
    let first = phase + t.first + t.delay_min
    let i = tape[first % p]
    let mut ok = true
    for
      tick in (first - t.settle)..<(phase +
      t.first +
      t.delay_max +
      t.reserve +
      1) {
      if tape[(tick % p + p) % p] != i {
        ok = false
        break
      }
    }
    if ok {
      legal[phase] = i
      covered[i] = true
    }
  }
  if covered.contains(false) {
    return None
  }
  let mut lateness = -2147483647
  for item, deadline in problem.deadlines {
    for phase in 0..<p {
      for extra in 0..<p {
        let slot = legal[(phase + extra) % p]
        if slot >= 0 && problem.slots[slot].item == item {
          lateness = lateness.max(t.first + t.delay_max + extra - deadline)
          break
        }
      }
    }
  }
  Some((lateness, edit))
}

///|
fn exhaustive(p : @tune.Problem) -> (Int32, Int32)? {
  let mut optimum : (Int32, Int32)? = None
  let lengths = Array::make(p.slots.length(), 0)
  let mut total = 0
  for slot in p.slots {
    total += slot.ms
  }
  fn visit(i : Int32, left : Int32) -> Unit {
    if i == p.slots.length() {
      if left != 0 {
        return
      }
      if score(p, lengths) is Some((time, edit)) {
        match optimum {
          Some((prev, a)) if prev < time || (prev == time && a <= edit) => ()
          _ => optimum = Some((time, edit))
        }
      }
      return
    }
    let slot = p.slots[i]
    for d in slot.low..<(slot.high.min(left) + 1) {
      lengths[i] = d
      visit(i + 1, left - d)
    }
  }
  visit(0, total)
  optimum
}

///|
test "420 independent exhaustive optimizations, including repeated items" {
  let orders = [
    ["a", "b"],
    ["a", "b", "c"],
    ["a", "b", "a", "c"],
    ["a", "b", "c", "a", "b", "c"],
    ["a", "b", "a", "c", "b"],
    ["a", "b", "c", "d"],
    ["a", "b", "a", "b"],
  ]
  let mut seed = 1997
  fn draw(bound : Int32) -> Int32 {
    seed = (seed * 25173 + 13849) % 65521
    seed % bound
  }
  let mut feasible = 0
  for i in 0..<420 {
    let ids = orders[i % orders.length()]
    let deadlines : Map[String, Int32] = Map([])
    let slots : Array[@tune.Dwell] = []
    for item in ids {
      let low = draw(2) + 1
      slots.push({ item, ms: draw(4) + 1, low, high: low + draw(4), })
      deadlines[item] = draw(25)
    }
    let lower = draw(5)
    let p : @tune.Problem = {
      slots,
      deadlines,
      timing: {
        first: draw(6),
        repeat: 0,
        delay_min: lower,
        delay_max: lower + draw(2),
        settle: draw(2),
        reserve: draw(2),
      },
    }
    let solution = p.solve()
    assert_true(p.verify(solution))
    let actual = match solution {
      Ok(best) => {
        feasible += 1
        Some((best.max_lateness, best.peak_change))
      }
      Err(_) => None
    }
    @debug.assert_eq(actual, exhaustive(p))
  }
  assert_true(feasible > 30 && feasible < 390)
}

///|
test "reject adjacent duplicates, stale budgets and malformed limits" {
  let sample = river_spec()
  let slots = sample.slots
  let invalid : Array[@tune.Problem] = [
    { ..sample, slots: [], },
    { ..sample, slots: [slots[0], slots[1], slots[0]], },
    { ..sample, slots: [slots[0], slots[0], slots[1], slots[2]], },
    { ..sample, slots: [{ ..slots[0], low: 0, }, slots[1], slots[2]], },
    { ..sample, slots: [{ ..slots[0], high: 10, }, slots[1], slots[2]], },
    { ..sample, deadlines: { "L": 2 }, },
    { ..sample, deadlines: { "L": 2, "C": 1, "R": 2, "X": 0 }, },
  ]
  for p in invalid {
    let bad = try {
      ignore(p.solve())
      false
    } catch {
      _ => true
    }
    assert_true(bad)
  }
}

///|
fn river_spec() -> @tune.Problem {
  {
    slots: ["L", "C", "R", "C"].map(item => {
      item,
      ms: 200,
      low: 100,
      high: 300,
    }),
    deadlines: { "L": 1, "C": 1, "R": 1 },
    timing: {
      first: 0,
      repeat: 0,
      delay_min: 0,
      delay_max: 0,
      settle: 0,
      reserve: 0,
    },
  }
}
