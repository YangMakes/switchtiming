///|
/// A blocked action on the frontier of the timing-reachable pages.
#derive(Eq, @debug.Debug)
pub(all) struct Barrier {
  page : String
  window : Window
}

///|
/// A structural disconnect cannot be fixed by adjusting durations alone.
/// For Blocked, at least one of the listed runs needs attention. A single
/// change may expose another problem farther along the route.
#derive(Eq, @debug.Debug)
pub(all) enum Diagnosis {
  Available
  Disconnected
  Blocked(Array[Barrier])
}

///|
/// Explain a failure to reach the item with unlimited time. The two walks
/// distinguish a missing link from a link too narrow for the timing model.
pub fn Plan::diagnose(self : Plan) -> Diagnosis {
  if self.reachable() {
    return Available
  }
  let wheels = self.layout.wheels
  let n = wheels.length()
  let reverse : Array[Array[Int32]] = Array::makei(n, _ => [])
  let viable = Array::make(n, false)
  let work : Array[Int32] = []
  for i, wheel in wheels {
    for run in wheel.runs {
      match run.action {
        Enter(dest) => reverse[self.layout.index[dest]].push(i)
        Select(id) =>
          if id == self.item && !viable[i] {
            viable[i] = true
            work.push(i)
          }
      }
    }
  }
  while work.pop() is Some(current) {
    for prev in reverse[current] {
      if !viable[prev] {
        viable[prev] = true
        work.push(prev)
      }
    }
  }
  if !viable[self.root] {
    return Disconnected
  }
  let seen = Array::make(n, false)
  seen[self.root] = true
  work.push(self.root)
  while work.pop() is Some(current) {
    for band in wheels[current].windows(self.timing) {
      if band.safe_width > 0 && band.action is Enter(dest) {
        let next = self.layout.index[dest]
        if !seen[next] {
          seen[next] = true
          work.push(next)
        }
      }
    }
  }
  let cut : Array[Barrier] = []
  for i, wheel in wheels {
    if !seen[i] {
      continue
    }
    for window in wheel.windows(self.timing) {
      if window.safe_width > 0 {
        continue
      }
      let relevant = match window.action {
        Select(id) => id == self.item
        Enter(dest) => {
          let next = self.layout.index[dest]
          viable[next] && !seen[next]
        }
      }
      if relevant {
        cut.push({ page: wheel.id, window, })
      }
    }
  }
  Blocked(cut)
}
