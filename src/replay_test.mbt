///|
test "endpoints that agree with an intervening action are not enough" {
  let board = @switchtiming.compile([
    {
      id: "menu",
      slots: [
        { action: Select("same"), ms: 1, },
        { action: Select("other"), ms: 1, },
        { action: Select("same"), ms: 4, },
      ],
    },
  ])
  let t = @switchtiming.Timing::instant()
  let plan = board.plan("menu", "same", { ..t, delay_max: 2, })
  let route = plan.route(0).unwrap()
  @debug.assert_eq(route.latest, 4)
  let fake : @switchtiming.Route = {
    earliest: 0,
    latest: 2,
    steps: [
      {
        page: "menu",
        phase: 0,
        wait: 0,
        action: Select("same"),
        earliest: 0,
        latest: 2,
      },
    ],
  }
  let rejected = try {
    plan.verify(0, fake)
    false
  } catch {
    _ => true
  }
  assert_true(rejected)
}

///|
test "replay checks every transition and arrival range against the model" {
  let board = @switchtiming.compile([
    { id: "top", slots: [{ action: Enter("sub"), ms: 5, }], },
    {
      id: "sub",
      slots: [
        { action: Select("x"), ms: 4, },
        { action: Select("ok"), ms: 12, },
      ],
    },
  ])
  let t = @switchtiming.Timing::instant()
  let plan = board.plan("top", "ok", {
    ..t,
    first: 2,
    repeat: 1,
    delay_min: 2,
    delay_max: 5,
  })
  let route = plan.route(3).unwrap()
  let a = route.steps[0]
  let b = route.steps[1]
  let observed = plan.replay(3, route, [4, 2])
  @debug.assert_eq(observed[0].at, 6)
  @debug.assert_eq(observed[0].phase, 4)
  @debug.assert_eq(observed[1].at, 10)
  @debug.assert_eq(observed[1].phase, 4)
  let bad : Array[@switchtiming.Route] = [
    { ..route, earliest: 2147483647, },
    { ..route, latest: 0, },
    { ..route, steps: [], },
    { ..route, steps: [a], },
    { ..route, steps: [a, b, b, b], },
    { ..route, steps: [b, a], },
    { ..route, steps: [{ ..a, phase: 2, }, b], },
    { ..route, steps: [{ ..a, wait: 1, }, b], },
    { ..route, steps: [{ ..a, wait: 2147483647, }, b], },
    { ..route, steps: [{ ..a, action: Enter("missing"), }, b], },
    { ..route, steps: [a, { ..b, earliest: -1, }], },
    { ..route, steps: [a, { ..b, action: Select("x"), }], },
  ]
  for trace in bad {
    let rejected = try {
      plan.verify(3, trace)
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
  for delays in [[1, 5], [5, 6], [2], [2, 3, 4]] {
    let rejected = try {
      ignore(plan.replay(3, route, delays))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
  route.steps[0] = b
  @debug.assert_eq(plan.route(3).unwrap().steps[0], a)
}

///|
test "only timing barriers leading towards the requested item are reported" {
  let board = @switchtiming.compile([
    {
      id: "p",
      slots: [
        { action: Enter("dead"), ms: 1, },
        { action: Enter("q"), ms: 3, },
        { action: Select("other"), ms: 12, },
      ],
    },
    { id: "dead", slots: [{ action: Enter("dead"), ms: 1, }], },
    { id: "q", slots: [{ action: Select("tea"), ms: 1, }], },
  ])
  let t = @switchtiming.Timing::instant()
  let plan = board.plan("p", "tea", { ..t, delay_max: 3, })
  guard plan.diagnose() is Blocked(frontier) else { fail("missing barrier") }
  @debug.assert_eq(frontier.length(), 1)
  @debug.assert_eq(frontier[0].page, "p")
  @debug.assert_eq(frontier[0].window.action, Enter("q"))
  @debug.assert_eq(frontier[0].window.shortfall, 1)
  @debug.assert_eq(board.plan("dead", "tea", t).diagnose(), Disconnected)
  @debug.assert_eq(board.plan("p", "tea", t).diagnose(), Available)
}

///|
test "64 pages at allowed timing limits fit in signed milliseconds" {
  let pages : Array[@switchtiming.Page] = Array::makei(64, i => {
    let action : @switchtiming.Action = if i == 63 {
      Select("go")
    } else {
      Enter("p\{i+1}")
    }
    { id: "p\{i}", slots: [{ action, ms: 8000000, }], }
  })
  let max = 8000000
  let board = @switchtiming.compile(pages)
  let plan = board.plan("p0", "go", {
    first: max,
    repeat: max,
    delay_min: max,
    delay_max: max,
    settle: max,
    reserve: max,
  })
  let route = plan.route(max - 1).unwrap()
  @debug.assert_eq(route.latest, 1024000000)
  @debug.assert_eq(plan.summary().unwrap().best, route.latest)
  plan.verify(max - 1, route)
}

///|
test "invalid queries do not produce timing answers" {
  let board = @switchtiming.compile([
    { id: "case", slots: [{ action: Select("go"), ms: 5, }], },
  ])
  let t = @switchtiming.Timing::instant()
  let plan = board.plan("case", "go", t)
  for which in 0..<5 {
    let rejected = try {
      match which {
        0 => ignore(plan.latency(-1))
        1 => ignore(plan.route(5))
        2 => ignore(plan.coverage(-1))
        3 => ignore(board.plan("case", "ghost", t))
        _ => ignore(board.plan("ghost", "go", t))
      }
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
}
