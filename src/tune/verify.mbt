///|
/// Verify each bound against the problem and add the inequalities. The
/// left sides telescope only for an ordered, closed chain.
fn Conflict::valid(
  self : Conflict,
  ctx : Context,
  lateness : Int64,
  change : Int32,
) -> Bool {
  let n = self.cycle.length()
  if n == 0 || n > ctx.spec.slots.length() + 1 {
    return false
  }
  let allowed = ctx.bounds(lateness, change)
  let mut sum = 0L
  for i, step in self.cycle {
    if step.to != self.cycle[(i + 1) % n].from || !allowed.contains(step) {
      return false
    }
    sum += step.bound
  }
  sum < 0L
}

///|
/// Check a schedule and its two optimality bounds without running the
/// optimizer. Timing is recomputed by the general multi-page planner.
/// An Err result is checked against an unrestricted edit and a deadline
/// allowance of one full rotation after the earliest eligible press.
pub fn Problem::verify(
  self : Problem,
  result : Result[Solution, Conflict],
) -> Bool raise @scan.InputError {
  let ctx = self.context()
  let proposal = match result {
    Ok(s) => s
    Err(c) =>
      return c.valid(ctx, (ctx.baseline + ctx.period).to_int64(), ctx.period)
  }
  if proposal.durations.length() != self.slots.length() {
    return false
  }
  let slots : Array[@scan.Slot] = []
  let mut sum = 0
  let mut peak = 0
  for i, entry in self.slots {
    let ms = proposal.durations[i]
    if ms < entry.low ||
      ms > entry.high ||
      ms <= ctx.erosion ||
      ms > ctx.period - sum {
      return false
    }
    sum += ms
    peak = peak.max((ms - entry.ms).abs())
    slots.push({ action: Select(entry.item), ms, })
  }
  if sum != ctx.period || peak != proposal.peak_change {
    return false
  }
  let board = @scan.compile([{ id: "check", slots, }])
  let mut latest = -2147483647
  for item, budget in self.deadlines {
    let plan = board.plan("check", item, self.timing)
    guard plan.summary() is Some(stats) else { return false }
    latest = latest.max(stats.worst - budget)
  }
  if proposal.max_lateness != latest {
    return false
  }
  if !proposal.earlier.valid(ctx, latest.to_int64() - 1L, ctx.period) {
    return false
  }
  match proposal.closer {
    None => peak == 0
    Some(cut) => peak > 0 && cut.valid(ctx, latest.to_int64(), peak - 1)
  }
}
