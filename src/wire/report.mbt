///|
fn action_json(action : @scan.Action) -> Json {
  match action {
    Select(id) => { "select": id }
    Enter(page) => { "enter": page }
  }
}

///|
fn window_json(w : @scan.Window) -> Json {
  {
    "action": action_json(w.action),
    "start": w.start,
    "width": w.width,
    "safe_start": w.safe_start,
    "safe_width": w.safe_width,
    "shortfall": w.shortfall,
  }
}

///|
fn span_json(s : @scan.Span) -> Json {
  { "start": s.start, "stop": s.stop, "value": s.value, "falling": s.falling }
}

///|
fn gap_json(g : @scan.Interval) -> Json {
  { "start": g.start, "stop": g.stop }
}

///|
fn summary_json(s : @scan.Summary) -> Json {
  {
    "best": s.best,
    "median": s.median,
    "p95": s.p95,
    "worst": s.worst,
    "worst_phase": s.worst_phase,
  }
}

///|
fn step_json(p : @scan.Press) -> Json {
  {
    "page": p.page,
    "phase": p.phase,
    "action": action_json(p.action),
    "wait": p.wait,
    "earliest": p.earliest,
    "latest": p.latest,
  }
}

///|
fn hit_json(h : @scan.Hit) -> Json {
  {
    "page": h.page,
    "phase": h.phase,
    "at": h.at,
    "action": action_json(h.action),
  }
}

///|
fn barrier_json(b : @scan.Barrier) -> Json {
  { "page": b.page, "window": window_json(b.window) }
}

///|
fn report(req : Request) -> Json raise {
  let plan = req.layout.plan(req.page, req.item, req.timing)
  let coverage = plan.coverage(req.deadline)
  let (status, barriers) = match plan.diagnose() {
    Available =>
      if coverage.total == coverage.on_time {
        ("pass", [])
      } else {
        ("miss", [])
      }
    Blocked(cut) => ("blocked", cut.map(barrier_json))
    Disconnected => ("disconnected", [])
  }
  let summary = plan.summary()
  let phase = match (req.phase, summary) {
    (Some(p), _) => p
    (None, Some(s)) => s.worst_phase
    _ => 0
  }
  let trace : Json = match plan.route(phase) {
    None => {
      if req.delays is Some(_) {
        raise BadRequest("no route to replay")
      }
      @json.null
    }
    Some(route) => {
      let delays = match req.delays {
        Some(values) => values
        None => Array::make(route.steps.length(), req.timing.delay_max)
      }
      let hits = plan.replay(phase, route, delays)
      {
        "earliest": route.earliest,
        "latest": route.latest,
        "steps": route.steps.map(step_json),
        "delays": delays,
        "hits": hits.map(hit_json),
      }
    }
  }
  let summary_value : Json = match summary {
    None => @json.null
    Some(s) => summary_json(s)
  }
  {
    "version": 1,
    "status": status,
    "page": req.page,
    "item": req.item,
    "phase": phase,
    "deadline": req.deadline,
    "period": plan.period(),
    "on_time": coverage.on_time,
    "misses": coverage.misses.map(gap_json),
    "summary": summary_value,
    "route": trace,
    "windows": req.layout.windows(req.page, req.timing).map(window_json),
    "spans": plan.spans().map(span_json),
    "barriers": barriers,
  }
}

///|
fn invalid(message : String) -> Json {
  { "version": 1, "status": "invalid", "error": message }
}

///|
/// Check a version 1 request. Returns a JSON string for every input, with
/// status pass, miss, blocked, disconnected or invalid. The route defaults
/// to the worst starting phase, with maximum latency for each press.
pub fn audit(text : String) -> String {
  respond(() => report(read(text)))
}

///|
fn respond(work : () -> Json raise) -> String {
  let result = work() catch {
    BadRequest(reason) => invalid(reason)
    @scan.InvalidLayout(reason) => invalid(reason)
    @scan.InvalidTiming(reason) => invalid(reason)
    @scan.InvalidQuery(reason) => invalid(reason)
    @scan.InvalidPhase(_) => invalid("phase must be within the first rotation")
    @scan.UnknownPage(_) => invalid("unknown page")
    @scan.UnknownItem(_) => invalid("unknown item")
    @scan.InvalidRoute(_, reason) => invalid(reason)
    _ => invalid("invalid request")
  }
  result.stringify()
}
