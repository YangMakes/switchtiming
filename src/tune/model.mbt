///|
/// One appearance of an item. The order and total duration are fixed.
/// Low and high bound the proposed dwell, inclusive.
#derive(Eq, @debug.Debug)
pub(all) struct Dwell {
  item : String
  ms : Int32
  low : Int32
  high : Int32
}

///|
/// One flat, cyclic page. Repeated items may have several distinct
/// appearances. Every appearance must have a nonempty safe window.
#derive(Eq, @debug.Debug)
pub(all) struct Problem {
  slots : Array[Dwell]
  deadlines : Map[String, Int32]
  timing : @scan.Timing
}

///|
/// Name a difference constraint on the prefix times of the schedule.
/// The index of a slot is zero-based.
#derive(Eq, @debug.Debug)
pub(all) enum Rule {
  PeriodUpper
  PeriodLower
  DwellUpper(Int32)
  DwellLower(Int32)
  GapAfter(Int32)
}

///|
/// The inequality for a step in a conflict is time[to] - time[from] <= bound.
#derive(Eq, @debug.Debug)
pub(all) struct Bound {
  rule : Rule
  from : Int32
  to : Int32
  bound : Int64
}

///|
/// A closed chain of inequalities with a strictly negative sum. Adding
/// their left sides yields zero, witnessing an impossible requirement.
#derive(Eq, @debug.Debug)
pub(all) struct Conflict {
  cycle : Array[Bound]
}

///|
/// A feasible schedule, and certificates at one millisecond tighter
/// bounds. Negative max_lateness means all targets have time to spare.
#derive(Eq, @debug.Debug)
pub(all) struct Solution {
  durations : Array[Int32]
  max_lateness : Int32
  peak_change : Int32
  earlier : Conflict
  closer : Conflict?
}

///|
priv struct Context {
  spec : Problem
  period : Int32
  next : Array[Int32]
  erosion : Int32
  baseline : Int32
}

///|
fn Problem::context(self : Problem) -> Context raise @scan.InputError {
  let n = self.slots.length()
  if n < 2 || n > 128 {
    raise @scan.InvalidQuery("balancing requires 2 to 128 slots")
  }
  self.timing.check()
  let slots : Array[@scan.Slot] = self.slots.map(s => {
    action: Select(s.item),
    ms: s.ms,
  })
  let layout = @scan.compile([{ id: "wheel", slots, }])
  let period = layout.period("wheel")
  let last : Map[String, Int32] = Map([])
  let next = Array::make(n, 0)
  for i, slot in self.slots {
    if slot.low < 1 || slot.low > slot.high || slot.high > 8000000 {
      raise @scan.InvalidQuery("invalid dwell bounds at slot \{i}")
    }
    if self.slots[(i + 1) % n].item == slot.item {
      raise @scan.InvalidQuery("merge adjacent equal items before balancing")
    }
    if self.deadlines.get_or_default(slot.item, -1) < 0 {
      raise @scan.InvalidQuery("missing or negative deadline for slot \{i}")
    }
    if !last.contains(slot.item) {
      last[slot.item] = i
    }
  }
  if last.length() != self.deadlines.length() {
    raise @scan.InvalidQuery("deadline for an item outside the order")
  }
  // Traverse backwards. Seed with the first occurrence in the next cycle.
  for i in 0..<n {
    let j = n - 1 - i
    let id = self.slots[j].item
    next[j] = last[id]
    last[id] = j
  }
  let t = self.timing
  {
    spec: self,
    period,
    next,
    erosion: t.settle + t.reserve + t.delay_max - t.delay_min,
    baseline: t.first + t.delay_max,
  }
}

///|
/// With W usable milliseconds the worst wait for an item is its longest
/// gap between safe bands. Across two appearances the gap is exactly the
/// intervening dwell sum plus the same erosion at every boundary.
fn Context::bounds(
  self : Context,
  lateness : Int64,
  change : Int32,
) -> Array[Bound] {
  let n = self.spec.slots.length()
  let cycle = self.period.to_int64()
  let edges : Array[Bound] = [
    { rule: PeriodUpper, from: 0, to: n, bound: cycle, },
    { rule: PeriodLower, from: n, to: 0, bound: -cycle, },
  ]
  for i, slot in self.spec.slots {
    let upper = slot.high.min(slot.ms + change)
    let lower = slot.low.max(slot.ms - change).max(self.erosion + 1)
    edges.push({
      rule: DwellUpper(i),
      from: i,
      to: i + 1,
      bound: upper.to_int64(),
    })
    edges.push({
      rule: DwellLower(i),
      from: i + 1,
      to: i,
      bound: -lower.to_int64(),
    })
    let j = self.next[i]
    let wrap = if j <= i { cycle } else { 0L }
    let allowance = self.spec.deadlines[slot.item].to_int64() +
      lateness -
      self.baseline.to_int64() -
      self.erosion.to_int64() -
      wrap
    edges.push({ rule: GapAfter(i), from: i + 1, to: j, bound: allowance, })
  }
  edges
}
