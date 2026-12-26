///|
/// A press is scheduled relative to the request (first press) or the last
/// observed page transition (subsequent presses). Earliest and latest are
/// the bounds on the corresponding focus event relative to that same origin.
#derive(Eq, @debug.Debug)
pub(all) struct Press {
  page : String
  phase : Int32
  wait : Int32
  earliest : Int32
  latest : Int32
  action : Action
}

///|
/// A policy for one starting phase. Follow the waits in order, resetting
/// the clock after each observed Enter. Both endpoints are attainable.
#derive(Eq, @debug.Debug)
pub(all) struct Route {
  earliest : Int32
  latest : Int32
  steps : Array[Press]
}

///|
priv struct Tail {
  cost : Int32
  presses : Int32
}

///|
priv struct Choice {
  band : Window
  rest : Tail
}

///|
priv struct Best {
  value : Tail
  wait : Int32
  band : Window
}

///|
priv struct Incoming {
  origin : Int32
  band : Window
}

///|
/// Analysis for one item and one starting page. It includes optimal
/// continuations from the reset position of all reachable later pages.
struct Plan {
  layout : Layout
  root : Int32
  item : String
  timing : Timing
  exits : Array[Choice]
  after : Array[Best?]
  curve : Array[Span]
}

///|
fn Window::wait_from(
  self : Window,
  phase : Int32,
  period : Int32,
  ready : Int32,
  delay_min : Int32,
) -> Int32 {
  let first = (phase + ready + delay_min) % period
  let offset = mod_time(first - self.safe_start, period)
  if offset < self.safe_width {
    ready
  } else {
    ready + period - offset
  }
}

///|
fn Choice::pick(
  self : Choice,
  phase : Int32,
  period : Int32,
  ready : Int32,
  timing : Timing,
) -> Best {
  let wait = self.band.wait_from(phase, period, ready, timing.delay_min)
  {
    wait,
    band: self.band,
    value: {
      cost: wait + timing.delay_max + self.rest.cost,
      presses: 1 + self.rest.presses,
    },
  }
}

///|
/// Prefer the smallest guaranteed time, then the fewest presses. Every
/// edge strictly increases this pair, including a zero-duration reset.
fn Tail::beats(self : Tail, other : Tail) -> Bool {
  self.cost < other.cost ||
  (self.cost == other.cost && self.presses < other.presses)
}

///|
fn prefer(candidate : Best, current : Best?) -> Best? {
  match current {
    None => Some(candidate)
    Some(old) =>
      if candidate.value.beats(old.value) ||
        (
          candidate.value.cost == old.value.cost &&
          candidate.value.presses == old.value.presses &&
          (
            candidate.wait < old.wait ||
            (
              candidate.wait == old.wait &&
              candidate.band.start < old.band.start
            )
          )
        ) {
        Some(candidate)
      } else {
        current
      }
  }
}

///|
/// Reverse shortest paths. A settled page has a guaranteed cost starting
/// just after an observed transition. Only its incoming edges need updating.
fn continuations(
  layout : Layout,
  target : String,
  timing : Timing,
) -> Array[Best?] {
  let n = layout.wheels.length()
  let incoming : Array[Array[Incoming]] = Array::makei(n, _ => [])
  let best : Array[Best?] = Array::make(n, None)
  let done = Array::make(n, false)
  for origin, wheel in layout.wheels {
    for band in wheel.windows(timing) {
      if band.safe_width == 0 {
        continue
      }
      match band.action {
        Select(id) if id == target => {
          let exit : Choice = { band, rest: { cost: 0, presses: 0, }, }
          best[origin] = prefer(
            exit.pick(0, wheel.period, timing.repeat, timing),
            best[origin],
          )
        }
        Select(_) => ()
        Enter(dest) => incoming[layout.index[dest]].push({ origin, band, })
      }
    }
  }
  for _ in 0..<n {
    let mut next : (Int32, Tail)? = None
    for i, entry in best {
      if done[i] {
        continue
      }
      if entry is Some(hit) {
        match next {
          Some((_, old)) if !hit.value.beats(old) => ()
          _ => next = Some((i, hit.value))
        }
      }
    }
    guard next is Some((index, rest)) else { break }
    done[index] = true
    for edge in incoming[index] {
      let origin = edge.origin
      if done[origin] {
        continue
      }
      let exit : Choice = { band: edge.band, rest, }
      let period = layout.wheels[origin].period
      best[origin] = prefer(
        exit.pick(0, period, timing.repeat, timing),
        best[origin],
      )
    }
  }
  best
}

///|
/// Plan a guaranteed selection. Waits are chosen after observing each
/// transition. Every delay in the inclusive range must land on the same
/// intended action, respecting both margins. Cycles and resets are allowed.
pub fn Layout::plan(
  self : Layout,
  page : String,
  item : String,
  timing : Timing,
) -> Plan raise InputError {
  timing.check()
  let root = self.wheel_index(page)
  if !self.items.contains(item) {
    raise UnknownItem(item)
  }
  let after = continuations(self, item, timing)
  let exits : Array[Choice] = []
  for band in self.wheels[root].windows(timing) {
    if band.safe_width == 0 {
      continue
    }
    match band.action {
      Select(id) if id == item =>
        exits.push({ band, rest: { cost: 0, presses: 0, }, })
      Select(_) => ()
      Enter(dest) =>
        if after[self.index[dest]] is Some(route) {
          exits.push({ band, rest: route.value, })
        }
    }
  }
  let curve = build_curve(exits, self.wheels[root].period, timing)
  { layout: self, root, item, timing, exits, after, curve, }
}

///|
/// Period of the initial page. Valid initial phases are in [0, period).
pub fn Plan::period(self : Plan) -> Int32 {
  self.layout.wheels[self.root].period
}

///|
/// Return the target identifier.
pub fn Plan::item(self : Plan) -> String {
  self.item
}

///|
/// Is there a guaranteed route if there is no deadline? Waiting a full
/// rotation is always an option, so this answer is independent of phase.
pub fn Plan::reachable(self : Plan) -> Bool {
  !self.exits.is_empty()
}

///|
/// Produce an optimal, replayable route or None if no timing-safe route
/// exists. On ties prefer fewer presses, then an earlier first press.
pub fn Plan::route(self : Plan, phase : Int32) -> Route? raise InputError {
  let period = self.period()
  if phase < 0 || phase >= period {
    raise InvalidPhase(phase)
  }
  let mut hit : Best? = None
  for exit in self.exits {
    hit = prefer(exit.pick(phase, period, self.timing.first, self.timing), hit)
  }
  let steps : Array[Press] = []
  let mut wheel = self.root
  let mut start = phase
  let mut earliest = 0
  let mut latest = 0
  while hit is Some(step) {
    let press : Press = {
      page: self.layout.wheels[wheel].id,
      phase: start,
      wait: step.wait,
      earliest: step.wait + self.timing.delay_min,
      latest: step.wait + self.timing.delay_max,
      action: step.band.action,
    }
    steps.push(press)
    earliest += press.earliest
    latest += press.latest
    match press.action {
      Select(_) => return Some({ earliest, latest, steps, })
      Enter(dest) => {
        wheel = self.layout.index[dest]
        start = 0
        hit = self.after[wheel]
      }
    }
  }
  None
}
