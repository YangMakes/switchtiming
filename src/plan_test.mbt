///|
test "a 4-second lane scanner has exactly 2460 starts within two seconds" {
  let slots : Array[@switchtiming.Slot] = ["left", "centre", "right", "centre"].map(item => {
      action: Select(item),
      ms: 1000,
    },
  )
  let board = @switchtiming.compile([{ id: "lane", slots, }])
  let timing : @switchtiming.Timing = {
    first: 200,
    repeat: 250,
    delay_min: 40,
    delay_max: 140,
    settle: 50,
    reserve: 50,
  }
  let left = board.plan("lane", "left", timing)
  let stats = left.summary().unwrap()
  @debug.assert_eq(stats.best, 340)
  @debug.assert_eq(stats.worst, 3540)
  @debug.assert_eq(stats.worst_phase, 610)
  @debug.assert_eq(stats.median, 1540)
  @debug.assert_eq(stats.p95, 3340)
  let coverage = left.coverage(2000)
  @debug.assert_eq(coverage.on_time, 2460)
  @debug.assert_eq(coverage.misses, [{ start: 610, stop: 2150, }])
  @debug.assert_eq(left.coverage(340).on_time, 800)
  @debug.assert_eq(left.coverage(339).on_time, 0)
  @debug.assert_eq(left.coverage(3540).on_time, 4000)
  let worst = left.route(610).unwrap()
  @debug.assert_eq(worst.steps[0].wait, 3400)
  @debug.assert_eq(worst.earliest, 3440)
  @debug.assert_eq(worst.latest, 3540)
  @debug.assert_eq(left.latency(609), Some(340))
  @debug.assert_eq(left.latency(610), Some(3540))
  let centre = board.plan("lane", "centre", timing)
  @debug.assert_eq(centre.coverage(2000).on_time, 4000)
}

///|
test "a direct action may beat the group currently focused" {
  let board = @switchtiming.compile([
    {
      id: "home",
      slots: [
        { action: Enter("slow"), ms: 6, },
        { action: Select("ok"), ms: 1, },
      ],
    },
    {
      id: "slow",
      slots: [{ action: Select("x"), ms: 5, }, { action: Select("ok"), ms: 1, }],
    },
  ])
  let plan = board.plan("home", "ok", @switchtiming.Timing::instant())
  for phase, ms in [5, 5, 4, 3, 2, 1, 0] {
    @debug.assert_eq(plan.latency(phase), Some(ms))
    let r = plan.route(phase).unwrap()
    @debug.assert_eq(r.latest, ms)
    @debug.assert_eq(r.steps.length(), if phase == 0 { 2 } else { 1 })
  }
}

///|
test "a zero-time reset can beat waiting for the next lap" {
  let board = @switchtiming.compile([
    {
      id: "home",
      slots: [
        { action: Select("go"), ms: 1, },
        { action: Enter("home"), ms: 9, },
      ],
    },
  ])
  let plan = board.plan("home", "go", @switchtiming.Timing::instant())
  let r = plan.route(1).unwrap()
  @debug.assert_eq(r.steps.length(), 2)
  @debug.assert_eq(r.steps[0].action, Enter("home"))
  @debug.assert_eq(r.steps[1].action, Select("go"))
  @debug.assert_eq(plan.summary().unwrap().worst, 0)
  @debug.assert_eq(plan.route(0).unwrap().steps.length(), 1)
}

///|
test "each page waits from its observed entry time" {
  let b = @switchtiming.compile([
    { id: "p", slots: [{ action: Enter("g"), ms: 1, }], },
    { id: "g", slots: [{ action: Select("yes"), ms: 1, }], },
  ])
  let timing : @switchtiming.Timing = {
    first: 10,
    repeat: 30,
    delay_min: 5,
    delay_max: 50,
    settle: 0,
    reserve: 0,
  }
  let plan = b.plan("p", "yes", timing)
  let r = plan.route(0).unwrap()
  @debug.assert_eq(r.earliest, 50)
  @debug.assert_eq(r.latest, 140)
  @debug.assert_eq(r.steps[1].wait, 30)
  @debug.assert_eq(plan.coverage(139).on_time, 0)
  @debug.assert_eq(plan.coverage(140).on_time, 1)
}

///|
test "a trapped loop, disconnected action and narrow slot are unreachable" {
  let board = @switchtiming.compile([
    { id: "p", slots: [{ action: Enter("q"), ms: 1, }], },
    { id: "q", slots: [{ action: Enter("p"), ms: 3, }], },
    {
      id: "r",
      slots: [
        { action: Select("go"), ms: 1, },
        { action: Select("stop"), ms: 4, },
      ],
    },
  ])
  let t = @switchtiming.Timing::instant()
  for
    plan in [
      board.plan("p", "go", t),
      board.plan("r", "go", { ..t, delay_max: 1, }),
    ] {
    assert_false(plan.reachable())
    @debug.assert_eq(plan.summary(), None)
    @debug.assert_eq(plan.route(0), None)
    @debug.assert_eq(plan.latency(0), None)
    @debug.assert_eq(plan.coverage(2147483647).misses, [
      { start: 0, stop: plan.period(), },
    ])
  }
}

///|
test "eight million phases are represented by a handful of spans" {
  let board = @switchtiming.compile([
    {
      id: "p",
      slots: [
        { action: Select("other"), ms: 7999999, },
        { action: Select("go"), ms: 1, },
      ],
    },
  ])
  let plan = board.plan("p", "go", @switchtiming.Timing::instant())
  @debug.assert_eq(plan.summary().unwrap().worst, 7999999)
  @debug.assert_eq(plan.summary().unwrap().p95, 7599999)
  @debug.assert_eq(plan.coverage(1999999).on_time, 2000000)
  assert_true(plan.spans().length() <= 3)
}
