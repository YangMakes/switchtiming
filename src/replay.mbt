///|
/// An observed focus event in a replay. At is the time since the original
/// request. Phase is measured on the page immediately before the action.
#derive(Eq, @debug.Debug)
pub(all) struct Hit {
  page : String
  phase : Int32
  at : Int32
  action : Action
}

///|
/// This verifier uses the raw continuous focus runs. Checking only the
/// two endpoint actions would miss a change away and back in between.
fn Wheel::contains_event(self : Wheel, press : Press, timing : Timing) -> Bool {
  if self.runs.length() == 1 {
    return self.runs[0].action == press.action
  }
  let earliest = press.phase + press.earliest
  let latest = press.phase + press.latest
  let left = earliest - timing.settle
  let right = latest + timing.reserve
  for run in self.runs {
    if run.action == press.action {
      let start = mod_time(left - run.start, self.period)
      if start + (right - left) < run.width {
        return true
      }
    }
  }
  false
}

///|
/// Check a compact route independently of the planner's costs. Every
/// possible input delay must preserve the planned action at every step.
/// This checks feasibility, not optimality. A compact route uses at most
/// one initial jump plus one step per page, and waits less than a full
/// rotation beyond readiness at each step.
pub fn Plan::verify(
  self : Plan,
  phase : Int32,
  route : Route,
) -> Unit raise InputError {
  if phase < 0 || phase >= self.period() {
    raise InvalidPhase(phase)
  }
  let n = route.steps.length()
  if n == 0 || n > self.layout.wheels.length() + 1 {
    raise InvalidRoute(-1, "invalid step count")
  }
  let mut page = self.root
  let mut earliest = 0
  let mut latest = 0
  for i, press in route.steps {
    let wheel = self.layout.wheels[page]
    let start = if i == 0 { phase } else { 0 }
    let ready = if i == 0 { self.timing.first } else { self.timing.repeat }
    if press.page != wheel.id || press.phase != start {
      raise InvalidRoute(i, "page or initial phase mismatch")
    }
    if press.wait < ready || press.wait >= ready + wheel.period {
      raise InvalidRoute(i, "press outside the first available rotation")
    }
    if press.earliest != press.wait + self.timing.delay_min ||
      press.latest != press.wait + self.timing.delay_max {
      raise InvalidRoute(i, "arrival bounds mismatch")
    }
    if !wheel.contains_event(press, self.timing) {
      raise InvalidRoute(
        i, "focus may change during the guarded delay interval",
      )
    }
    earliest += press.earliest
    latest += press.latest
    match press.action {
      Select(id) =>
        if i != n - 1 || id != self.item {
          raise InvalidRoute(i, "unexpected terminal selection")
        }
      Enter(dest) => {
        if i == n - 1 {
          raise InvalidRoute(i, "missing terminal selection")
        }
        page = self.layout.index[dest]
      }
    }
  }
  if route.earliest != earliest || route.latest != latest {
    raise InvalidRoute(-1, "route totals mismatch")
  }
}

///|
/// Validate a route for the full latency interval, then replay it with
/// one concrete latency for each press. Clock resets happen at actual hits.
pub fn Plan::replay(
  self : Plan,
  phase : Int32,
  route : Route,
  delays : Array[Int32],
) -> Array[Hit] raise InputError {
  self.verify(phase, route)
  if delays.length() != route.steps.length() {
    raise InvalidRoute(-1, "provide one input delay per step")
  }
  let hits : Array[Hit] = []
  let mut at = 0
  for i, press in route.steps {
    let delay = delays[i]
    if delay < self.timing.delay_min || delay > self.timing.delay_max {
      raise InvalidRoute(i, "input delay outside the model")
    }
    let elapsed = press.wait + delay
    let period = self.layout.period(press.page)
    let landing = (press.phase + elapsed) % period
    at += elapsed
    hits.push({
      page: press.page,
      phase: landing,
      at,
      action: self.layout.focus(press.page, landing),
    })
  }
  hits
}
