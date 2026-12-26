///|
/// One run and its admissible *earliest* hit phases. A window of length
/// zero cannot accommodate every permitted input delay. Both the run and
/// the safe band may wrap around the period.
#derive(Eq, @debug.Debug)
pub(all) struct Window {
  action : Action
  start : Int32
  width : Int32
  safe_start : Int32
  safe_width : Int32
  shortfall : Int32
}

///|
/// Validate the ordering and range of all timing parameters.
pub fn Timing::check(self : Timing) -> Unit raise InputError {
  for
    ms in [
      self.first,
      self.repeat,
      self.delay_min,
      self.delay_max,
      self.settle,
      self.reserve,
    ] {
    if ms < 0 || ms > MAX_TIME {
      raise InvalidTiming("each duration must be between 0 and \{MAX_TIME} ms")
    }
  }
  if self.delay_min > self.delay_max {
    raise InvalidTiming("delay_min exceeds delay_max")
  }
}

///|
fn mod_time(time : Int32, period : Int32) -> Int32 {
  let remainder = time % period
  if remainder < 0 {
    remainder + period
  } else {
    remainder
  }
}

///|
fn Wheel::windows(self : Wheel, timing : Timing) -> Array[Window] {
  let spread = timing.delay_max - timing.delay_min
  self.runs.map(run => {
    // On a constant page there is no focus change, including at the seam.
    let held = run.width == self.period
    let start = if held {
      0
    } else {
      mod_time(run.start + timing.settle, self.period)
    }
    let width = if held {
      self.period
    } else {
      run.width - timing.settle - timing.reserve - spread
    }
    {
      action: run.action,
      start: run.start,
      width: run.width,
      safe_start: start,
      safe_width: if width > 0 {
        width
      } else {
        0
      },
      shortfall: if width > 0 {
        0
      } else {
        1 - width
      },
    }
  })
}

///|
/// Return one diagnostic per maximal run, sorted by run start. A positive
/// shortfall is the number of additional milliseconds of focus required to
/// accommodate at least one safe press, if the neighbouring actions stay
/// the same.
pub fn Layout::windows(
  self : Layout,
  page : String,
  timing : Timing,
) -> Array[Window] raise InputError {
  timing.check()
  self.wheels[self.wheel_index(page)].windows(timing)
}
