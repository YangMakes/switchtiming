///|
/// Focus observed at a nonnegative elapsed millisecond on one page.
/// Samples belong to one continuous recording with no page reset.
#derive(Eq, @debug.Debug)
pub(all) struct Observation {
  at : Int32
  action : Action
}

///|
/// Zero-based index of the first disagreement on the declared clock.
#derive(Eq, @debug.Debug)
pub(all) struct Difference {
  index : Int32
  at : Int32
  expected : Action
  observed : Action
}

///|
/// Each best-fit phase offset in [0, period) maximizes agreement between
/// the sample and focus at (sample.at + offset) mod period. A signed
/// representative nearest zero is provided, with a positive tie-break.
#derive(Eq, @debug.Debug)
pub(all) struct Alignment {
  period : Int32
  total : Int32
  on_clock : Int32
  first_mismatch : Difference?
  best : Int32
  shift : Int32
  offsets : Array[Interval]
}

///|
fn mark(events : Map[Int32, Int32], at : Int32, delta : Int32) -> Unit {
  events[at] = events.get_or_default(at, 0) + delta
}

///|
/// Return all constant offsets that best explain a focus log, keeping the
/// unadjusted match count separate. A match with a shift does not pass
/// a conformance test at offset zero. Every record gets one vote.
pub fn Layout::align(
  self : Layout,
  page : String,
  samples : Array[Observation],
) -> Alignment raise InputError {
  let wheel = self.wheels[self.wheel_index(page)]
  let period = wheel.period
  if samples.is_empty() || samples.length() > 16384 {
    raise InvalidQuery("expected 1 to 16384 focus samples")
  }
  let runs : Map[Action, Array[Run]] = Map([])
  for run in wheel.runs {
    match runs.get(run.action) {
      Some(list) => list.push(run)
      None => runs[run.action] = [run]
    }
  }
  let events : Map[Int32, Int32] = Map([])
  events[0] = 0
  events[period] = 0
  let mut budget = 262144
  let mut on_clock = 0
  let mut first_mismatch : Difference? = None
  for i, sample in samples {
    if sample.at < 0 || (i > 0 && sample.at < samples[i - 1].at) {
      raise InvalidQuery("expected nonnegative ordered sample times")
    }
    match sample.action {
      Select(id) | Enter(id) =>
        if !valid_name(id) {
          raise InvalidQuery("invalid observed action")
        }
    }
    let expected = self.focus(page, sample.at)
    if expected == sample.action {
      on_clock += 1
    } else if first_mismatch is None {
      first_mismatch = Some({
        index: i,
        at: sample.at,
        expected,
        observed: sample.action,
      })
    }
    guard runs.get(sample.action) is Some(list) else { continue }
    budget -= list.length()
    if budget < 0 {
      raise InvalidQuery("more than 262144 matching sample/run pairs")
    }
    let phase = sample.at % period
    // Each matching run votes for an arc of possible offsets. The
    // different arcs for a single observation never overlap.
    for run in list {
      let start = mod_time(run.start - phase, period)
      let stop = start + run.width
      mark(events, start, 1)
      if stop > period {
        mark(events, 0, 1)
        mark(events, stop - period, -1)
      } else {
        mark(events, stop, -1)
      }
    }
  }
  let points = events.keys().to_array()
  points.sort()
  let offsets : Array[Interval] = []
  let mut best = -1
  let mut count = 0
  for i in 0..<(points.length() - 1) {
    let start = points[i]
    let stop = points[i + 1]
    count += events[start]
    if count > best {
      best = count
      offsets.clear()
    }
    if count == best {
      match offsets.last() {
        Some(last) if last.stop == start =>
          offsets[offsets.length() - 1] = { ..last, stop, }
        _ => offsets.push({ start, stop, })
      }
    }
  }
  let forward = offsets[0].start
  let backward = offsets[offsets.length() - 1].stop - 1 - period
  let shift = if forward <= -backward { forward } else { backward }
  {
    period,
    total: samples.length(),
    on_clock,
    first_mismatch,
    best,
    shift,
    offsets,
  }
}
