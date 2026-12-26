///|
test "a single offset can explain a recorder started between boundaries" {
  let layout = @switchtiming.compile([
    {
      id: "p",
      slots: [
        { action: Select("one"), ms: 4, },
        { action: Select("two"), ms: 4, },
      ],
    },
  ])
  let fit = layout.align("p", [
    { at: 0, action: Select("two"), },
    { at: 1, action: Select("one"), },
    { at: 4, action: Select("one"), },
    { at: 5, action: Select("two"), },
    { at: 2147483647, action: Select("two"), },
  ])
  @debug.assert_eq(fit.period, 8)
  @debug.assert_eq(fit.on_clock, 3)
  @debug.assert_eq(
    fit.first_mismatch,
    Some({ index: 0, at: 0, expected: Select("one"), observed: Select("two"), }),
  )
  @debug.assert_eq(fit.best, 5)
  @debug.assert_eq(fit.shift, -1)
  @debug.assert_eq(fit.offsets, [{ start: 7, stop: 8, }])
}

///|
test "flat scores, unknown actions and ties retain all possible offsets" {
  let layout = @switchtiming.compile([
    {
      id: "p",
      slots: [
        { action: Select("p"), ms: 1, },
        { action: Enter("p"), ms: 1, },
        { action: Select("p"), ms: 1, },
        { action: Enter("p"), ms: 1, },
      ],
    },
  ])
  let tie = layout.align("p", [{ at: 0, action: Enter("p"), }])
  @debug.assert_eq(tie.shift, 1)
  @debug.assert_eq(tie.offsets, [{ start: 1, stop: 2, }, { start: 3, stop: 4, }])
  let wrong = layout.align("p", [{ at: 0, action: Select("ghost"), }])
  @debug.assert_eq(wrong.best, 0)
  @debug.assert_eq(wrong.shift, 0)
  @debug.assert_eq(wrong.offsets, [{ start: 0, stop: 4, }])
  let disagree = layout.align("p", [
    { at: 0, action: Enter("p"), },
    { at: 0, action: Select("p"), },
  ])
  @debug.assert_eq(disagree.best, 1)
  @debug.assert_eq(disagree.offsets, [{ start: 0, stop: 4, }])
}

///|
test "period is independent of the sample and match budget" {
  let layout = @switchtiming.compile([
    { id: "p", slots: [{ action: Select("p"), ms: 8000000, }], },
  ])
  let one : @switchtiming.Observation = { at: 1, action: Select("p"), }
  let yes = layout.align("p", Array::make(16384, one))
  @debug.assert_eq(yes.on_clock, 16384)
  @debug.assert_eq(yes.offsets, [{ start: 0, stop: 8000000, }])
  @debug.assert_eq(yes.first_mismatch, None)
  let many = @switchtiming.compile([
    {
      id: "p",
      slots: Array::makei(64, i => {
        ms: 1,
        action: if i % 2 == 0 {
          Select("p")
        } else {
          Enter("p")
        },
      }),
    },
  ])
  for
    samples in [
      [],
      [{ ..one, at: -1, }],
      [one, { ..one, at: 0, }],
      [{ ..one, action: Select(" "), }],
      Array::make(16385, one),
      Array::make(8193, one),
    ] {
    try {
      ignore(many.align("p", samples))
      fail("invalid or excessive sample accepted")
    } catch {
      @switchtiming.InvalidQuery(_) => ()
      other => raise other
    }
  }
}

///|
test "event sweep agrees with enumerating all offsets on 900 small circles" {
  let mut seed = 7777
  fn draw(bound : Int32) -> Int32 {
    seed = (seed * 25173 + 13849) % 65521
    seed % bound
  }
  let choices : Array[@switchtiming.Action] = [
    Select("p"),
    Enter("p"),
    Select("z"),
    Select("外"),
  ]
  for _ in 0..<900 {
    let tape : Array[@switchtiming.Action] = []
    let slots : Array[@switchtiming.Slot] = []
    let count = 1 + draw(10)
    for _ in 0..<count {
      let a = choices[draw(3)]
      let n = 1 + draw(5)
      for _ in 0..<n {
        tape.push(a)
      }
      slots.push({ action: a, ms: n, })
    }
    let period = tape.length()
    let observations : Array[@switchtiming.Observation] = []
    let mut now = 0
    let n = 1 + draw(20)
    for _ in 0..<n {
      now += draw(11)
      observations.push({ at: now, action: choices[draw(4)], })
    }
    let result = @switchtiming.compile([{ id: "p", slots, }]).align(
      "p", observations,
    )
    let scores = Array::make(period, 0)
    let mut best = 0
    for shift in 0..<period {
      for obs in observations {
        if tape[(obs.at + shift) % period] == obs.action {
          scores[shift] += 1
        }
      }
      best = best.max(scores[shift])
    }
    @debug.assert_eq(result.on_clock, scores[0])
    @debug.assert_eq(result.best, best)
    let mut closest = period
    let mut i = 0
    let peaks : Array[@switchtiming.Interval] = []
    while i < period {
      if scores[i] != best {
        i += 1
        continue
      }
      let start = i
      while i < period && scores[i] == best {
        if i < closest.abs() {
          closest = i
        }
        if period - i < closest.abs() {
          closest = i - period
        }
        i += 1
      }
      peaks.push({ start, stop: i, })
    }
    @debug.assert_eq(result.shift, closest)
    @debug.assert_eq(result.offsets, peaks)
  }
}
