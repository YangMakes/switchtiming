///|
test "asymmetric delay and margins leave exactly one admissible instant" {
  let layout = @switchtiming.compile([
    {
      id: "r",
      slots: [
        { action: Select("send"), ms: 110, },
        { action: Select("skip"), ms: 109, },
      ],
    },
  ])
  let timing : @switchtiming.Timing = {
    first: 2,
    repeat: 3,
    delay_min: 11,
    delay_max: 100,
    settle: 13,
    reserve: 7,
  }
  let bands = layout.windows("r", timing)
  @debug.assert_eq(bands[0].safe_width, 1)
  @debug.assert_eq(bands[0].safe_start, 13)
  @debug.assert_eq(bands[1].safe_width, 0)
  @debug.assert_eq(bands[1].shortfall, 1)
}

///|
test "one visible action stays focused for any delay" {
  let layout = @switchtiming.compile([
    {
      id: "r",
      slots: [
        { action: Select("stay"), ms: 1, },
        { action: Select("stay"), ms: 2, },
      ],
    },
  ])
  let timing : @switchtiming.Timing = {
    ..@switchtiming.Timing::instant(),
    delay_max: 8000000,
    settle: 700,
    reserve: 50,
  }
  let bands = layout.windows("r", timing)
  @debug.assert_eq(bands.length(), 1)
  @debug.assert_eq(bands[0].safe_start, 0)
  @debug.assert_eq(bands[0].safe_width, 3)
}

///|
test "the beginning and end of a scan can be one continuous focus" {
  let layout = @switchtiming.compile([
    {
      id: "r",
      slots: [
        { action: Select("A"), ms: 2, },
        { action: Select("B"), ms: 2, },
        { action: Select("A"), ms: 2, },
      ],
    },
  ])
  let timing = @switchtiming.Timing::instant()
  let bands = layout.windows("r", { ..timing, settle: 1, delay_max: 1, })
  @debug.assert_eq(bands.length(), 2)
  @debug.assert_eq(bands[0].shortfall, 1)
  @debug.assert_eq(bands[1].safe_start, 5)
  @debug.assert_eq(bands[1].safe_width, 2)
}

///|
test "inverted latency bounds and out-of-range timing fail validation" {
  let t = @switchtiming.Timing::instant()
  for
    bad in [
      { ..t, delay_min: 1, },
      { ..t, first: -1, },
      { ..t, repeat: 8000001, },
      { ..t, settle: 2147483647, },
    ] {
    let failed = try {
      bad.check()
      false
    } catch {
      _ => true
    }
    assert_true(failed)
  }
}
