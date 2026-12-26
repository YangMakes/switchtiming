///|
fn parse_problem(text : String) -> @tune.Problem raise BadRequest {
  let obj = object_at(parse_text(text), "balance request", [
    "version", "slots", "deadlines", "timing",
  ])
  if number_at(obj, "version") != 1 {
    raise BadRequest("expected version 1")
  }
  guard required(obj, "slots") is Array(values) else {
    raise BadRequest("slots must be an array")
  }
  guard required(obj, "deadlines") is Object(limits) else {
    raise BadRequest("deadlines must be an object")
  }
  let deadlines : Map[String, Int32] = Map([])
  for item, budget in limits {
    deadlines[item] = natural(budget, "deadline")
  }
  let slots : Array[@tune.Dwell] = []
  for v in values {
    let slot = object_at(v, "dwell", ["item", "ms", "low", "high"])
    slots.push({
      item: text_at(slot, "item"),
      ms: number_at(slot, "ms"),
      low: number_at(slot, "low"),
      high: number_at(slot, "high"),
    })
  }
  { slots, deadlines, timing: read_timing(obj), }
}

///|
fn bound_json(step : @tune.Bound) -> Json {
  let (rule, slot) = match step.rule {
    PeriodUpper => ("period_upper", -1)
    PeriodLower => ("period_lower", -1)
    DwellUpper(i) => ("dwell_upper", i)
    DwellLower(i) => ("dwell_lower", i)
    GapAfter(i) => ("gap_after", i)
  }
  {
    "rule": rule,
    "slot": slot,
    "from": step.from,
    "to": step.to,
    "bound": step.bound.to_double(),
  }
}

///|
fn conflict_json(cut : @tune.Conflict) -> Json {
  Json::array(cut.cycle.map(bound_json))
}

///|
fn item_summary(
  plan : @scan.Plan,
  deadline : Int32,
) -> Json raise @scan.InputError {
  let on_time = plan.coverage(deadline).on_time
  match plan.summary() {
    None => { "on_time": on_time, "worst": @json.null }
    Some(s) => { "on_time": on_time, "worst": s.worst }
  }
}

///|
fn balance_report(p : @tune.Problem) -> Json raise {
  let answer = p.solve()
  if !p.verify(answer) {
    raise BadRequest("internal certificate check failed")
  }
  let best = match answer {
    Ok(best) => best
    Err(reason) =>
      return {
        "version": 1,
        "status": "impossible",
        "conflict": conflict_json(reason),
      }
  }
  let before : Array[@scan.Slot] = []
  let after : Array[@scan.Slot] = []
  for i, entry in p.slots {
    before.push({ action: Select(entry.item), ms: entry.ms, })
    after.push({ action: Select(entry.item), ms: best.durations[i], })
  }
  let a = @scan.compile([{ id: "page", slots: before, }])
  let b = @scan.compile([{ id: "page", slots: after, }])
  let reports : Array[Json] = []
  for item in a.items() {
    let deadline = p.deadlines[item]
    let original = item_summary(a.plan("page", item, p.timing), deadline)
    let revised = item_summary(b.plan("page", item, p.timing), deadline)
    reports.push({
      "item": item,
      "deadline": deadline,
      "before": original,
      "after": revised,
    })
  }
  let closer = match best.closer {
    None => @json.null
    Some(cut) => conflict_json(cut)
  }
  let status = if best.max_lateness <= 0 { "pass" } else { "miss" }
  {
    "version": 1,
    "status": status,
    "period": a.period("page"),
    "items": reports,
    "durations": best.durations,
    "max_lateness": best.max_lateness,
    "peak_change": best.peak_change,
    "earlier": conflict_json(best.earlier),
    "closer": closer,
  }
}

///|
/// Solve a flat cyclic dwell-allocation request, check its certificates,
/// then report the original and proposed worst times for every item.
pub fn balance(text : String) -> String {
  respond(() => balance_report(parse_problem(text)))
}
