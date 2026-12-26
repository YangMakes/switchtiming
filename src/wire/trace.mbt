///|
fn trace_report(text : String) -> Json raise {
  let obj = object_at(parse_text(text), "trace request", [
    "version", "pages", "page", "samples",
  ])
  if number_at(obj, "version") != 1 {
    raise BadRequest("expected version 1")
  }
  let layout = read_pages(obj)
  let page = text_at(obj, "page")
  guard required(obj, "samples") is Array(data) else {
    raise BadRequest("samples must be an array")
  }
  let samples : Array[@scan.Observation] = []
  for v in data {
    let sample = object_at(v, "sample", ["at", "select", "enter"])
    samples.push({ at: number_at(sample, "at"), action: read_action(sample), })
  }
  let fit = layout.align(page, samples)
  let problem : Json = match fit.first_mismatch {
    None => @json.null
    Some(d) =>
      {
        "index": d.index,
        "at": d.at,
        "expected": action_json(d.expected),
        "observed": action_json(d.observed),
      }
  }
  let status = if fit.on_clock == fit.total {
    "pass"
  } else if fit.best == fit.total {
    "shifted"
  } else {
    "inconsistent"
  }
  {
    "version": 1,
    "page": page,
    "status": status,
    "period": fit.period,
    "total": fit.total,
    "on_clock": fit.on_clock,
    "best": fit.best,
    "shift": fit.shift,
    "offsets": fit.offsets.map(gap_json),
    "first_mismatch": problem,
  }
}

///|
/// Compare a chronological focus log with a page's declared rotation.
pub fn trace(text : String) -> String {
  respond(() => trace_report(text))
}
