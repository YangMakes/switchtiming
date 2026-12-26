///|
fn river() -> @tune.Problem {
  {
    slots: ["left", "centre", "right", "centre"].map(item => {
      item,
      ms: 1000,
      low: 400,
      high: 2000,
    }),
    deadlines: { "left": 3040, "right": 3040, "centre": 2040 },
    timing: {
      first: 200,
      repeat: 250,
      delay_min: 40,
      delay_max: 140,
      settle: 50,
      reserve: 50,
    },
  }
}

///|
test "reallocate time between lane highlights with a proof of optimality" {
  let p = river()
  let result = p.solve()
  guard result is Ok(best) else { fail("unexpected impossibility") }
  @debug.assert_eq(best.durations, [1500, 500, 1500, 500])
  @debug.assert_eq(best.max_lateness, 0)
  @debug.assert_eq(best.peak_change, 500)
  assert_true(p.verify(result))
  assert_false(p.verify(Ok({ ..best, max_lateness: -1, })))
  assert_false(p.verify(Ok({ ..best, durations: [1499, 501, 1500, 500], })))
  assert_false(p.verify(Ok({ ..best, peak_change: 499, })))
  assert_false(p.verify(Ok({ ..best, earlier: { cycle: [], }, })))
  assert_false(p.verify(Ok({ ..best, closer: None, })))
  let altered = best.earlier.cycle.copy()
  altered[0] = { ..altered[0], bound: altered[0].bound - 1L, }
  assert_false(p.verify(Ok({ ..best, earlier: { cycle: altered, }, })))
}

///|
test "a tight dwell floor certifies unavoidable lateness" {
  let p = river()
  let restricted = { ..p, slots: p.slots.map(s => { ..s, low: 600, }), }
  let result = restricted.solve()
  guard result is Ok(best) else { fail("expected feasible dwells") }
  @debug.assert_eq(best.max_lateness, 100)
  @debug.assert_eq(best.peak_change, 400)
  @debug.assert_eq(best.durations, [1400, 600, 1400, 600])
  assert_true(restricted.verify(result))
}

///|
test "every appearance must fit at least one safe press" {
  let p = river()
  let impossible = { ..p, timing: { ..p.timing, delay_max: 940, }, }
  let result = impossible.solve()
  guard result is Err(cut) else { fail("no safe allocation fits") }
  assert_true(impossible.verify(result))
  assert_false(p.verify(Err(cut)))
  assert_false(impossible.verify(Err({ cycle: [], })))
}

///|
test "negative lateness and extreme deadlines avoid 32-bit wraparound" {
  let p = river()
  let fixed = {
    ..p,
    slots: p.slots.map(s => { ..s, low: 1000, high: 1000, }),
    deadlines: { "left": 2147483647, "right": 2147483647, "centre": 2147483647 },
  }
  let result = fixed.solve()
  guard result is Ok(best) else { fail("expected a valid allocation") }
  @debug.assert_eq(best.max_lateness, 3540 - 2147483647)
  @debug.assert_eq(best.peak_change, 0)
  assert_true(fixed.verify(result))
}
