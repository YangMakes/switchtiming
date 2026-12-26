///|
/// Guaranteed completion time on the half-open phase interval [start, stop).
/// If falling, subtract one millisecond per tick after start. Otherwise
/// the time stays at value.
#derive(Eq, @debug.Debug)
pub(all) struct Span {
  start : Int32
  stop : Int32
  value : Int32
  falling : Bool
}

///|
/// A half-open interval of initial phases. The final value is excluded.
#derive(Eq, @debug.Debug)
pub(all) struct Interval {
  start : Int32
  stop : Int32
}

///|
/// Exact count of phases meeting the deadline and disjoint intervals of
/// misses. A gap across the cycle boundary is returned in two pieces.
#derive(Eq, @debug.Debug)
pub(all) struct Coverage {
  on_time : Int32
  total : Int32
  misses : Array[Interval]
}

///|
/// Statistics over equally weighted integer starting phases. The earliest
/// phase attaining the worst case is included for replay.
#derive(Eq, @debug.Debug)
pub(all) struct Summary {
  best : Int32
  median : Int32
  p95 : Int32
  worst : Int32
  worst_phase : Int32
}

///|
priv struct Opening {
  start : Int32
  stop : Int32
  base : Int32
}

///|
fn build_curve(
  exits : Array[Choice],
  period : Int32,
  timing : Timing,
) -> Array[Span] {
  if exits.is_empty() {
    return []
  }
  let openings : Array[Opening] = []
  for exit in exits {
    let base = timing.first + timing.delay_max + exit.rest.cost
    let start = mod_time(
      exit.band.safe_start - timing.first - timing.delay_min,
      period,
    )
    let stop = start + exit.band.safe_width
    if stop <= period {
      openings.push({ start, stop, base, })
    } else {
      openings.push({ start, stop: period, base, })
      openings.push({ start: 0, stop: stop - period, base, })
    }
  }
  // Rotation preserves disjointness. The cheapest future opening costs
  // (base + next start) - current phase. Seed with the next revolution.
  openings.sort_by_key(o => o.start)
  let mut future = openings[0].start + openings[0].base + period
  for o in openings {
    future = future.min(o.start + o.base + period)
  }
  let descending : Array[Span] = []
  let mut cursor = period
  for i in 0..<openings.length() {
    let o = openings[openings.length() - 1 - i]
    if o.stop < cursor {
      descending.push({
        start: o.stop,
        stop: cursor,
        value: future - o.stop,
        falling: true,
      })
    }
    // Within a band, acting now costs base. Waiting past it can still win
    // if this action leads to a slow submenu. The two lines cross once.
    let cut = (future - o.base + 1).max(o.start).min(o.stop)
    if cut < o.stop {
      descending.push({
        start: cut,
        stop: o.stop,
        value: future - cut,
        falling: true,
      })
    }
    if o.start < cut {
      descending.push({
        start: o.start,
        stop: cut,
        value: o.base,
        falling: false,
      })
    }
    future = future.min(o.start + o.base)
    cursor = o.start
  }
  if cursor > 0 {
    descending.push({ start: 0, stop: cursor, value: future, falling: true, })
  }
  descending.rev()
}

///|
/// Copy the compact cost curve. No entry means the target is unreachable.
pub fn Plan::spans(self : Plan) -> Array[Span] {
  self.curve.copy()
}

///|
/// Minimum guaranteed completion time from one starting phase. Uses a
/// binary search without constructing a route.
pub fn Plan::latency(self : Plan, phase : Int32) -> Int32? raise InputError {
  if phase < 0 || phase >= self.period() {
    raise InvalidPhase(phase)
  }
  if self.curve.is_empty() {
    return None
  }
  let mut lo = 0
  let mut hi = self.curve.length()
  while lo < hi {
    let mid = (lo + hi) / 2
    if self.curve[mid].stop <= phase {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  let span = self.curve[lo]
  if span.falling {
    Some(span.value - (phase - span.start))
  } else {
    Some(span.value)
  }
}

///|
fn Span::miss_count(self : Span, deadline : Int32) -> Int32 {
  if self.value <= deadline {
    0
  } else if self.falling {
    (self.value - deadline).min(self.stop - self.start)
  } else {
    self.stop - self.start
  }
}

///|
/// A deadline includes its last tick. For an unreachable target the
/// entire period is a miss, regardless of the deadline.
pub fn Plan::coverage(
  self : Plan,
  deadline : Int32,
) -> Coverage raise InputError {
  if deadline < 0 {
    raise InvalidQuery("deadline cannot be negative")
  }
  let total = self.period()
  if self.curve.is_empty() {
    return { on_time: 0, total, misses: [{ start: 0, stop: total, }], }
  }
  let misses : Array[Interval] = []
  let mut on_time = total
  for span in self.curve {
    let n = span.miss_count(deadline)
    if n == 0 {
      continue
    }
    on_time -= n
    let stop = span.start + n
    match misses.last() {
      Some(old) if old.stop == span.start =>
        misses[misses.length() - 1] = { start: old.start, stop, }
      _ => misses.push({ start: span.start, stop, })
    }
  }
  { total, on_time, misses, }
}

///|
/// Nearest-rank quantile computed by inverting an exact integer CDF.
fn Plan::quantile(
  self : Plan,
  percent : Int32,
  low : Int32,
  high : Int32,
) -> Int32 {
  let total = self.period()
  let rank = (percent * total + 99) / 100
  let mut left = low
  let mut right = high
  while left < right {
    let mid = left + (right - left) / 2
    let mut count = total
    for span in self.curve {
      count -= span.miss_count(mid)
    }
    if count >= rank {
      right = mid
    } else {
      left = mid + 1
    }
  }
  left
}

///|
/// Summarize the cost curve without sampling or expanding the rotation.
pub fn Plan::summary(self : Plan) -> Summary? {
  if self.curve.is_empty() {
    return None
  }
  let mut best = self.curve[0].value
  let mut worst = best
  let mut worst_phase = 0
  for span in self.curve {
    if span.value > worst {
      worst = span.value
      worst_phase = span.start
    }
    let last = if span.falling {
      span.value - (span.stop - span.start - 1)
    } else {
      span.value
    }
    best = best.min(last)
  }
  Some({
    best,
    median: self.quantile(50, best, worst),
    p95: self.quantile(95, best, worst),
    worst,
    worst_phase,
  })
}
