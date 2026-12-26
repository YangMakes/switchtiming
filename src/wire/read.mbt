///|
priv struct Request {
  layout : @scan.Layout
  page : String
  item : String
  timing : @scan.Timing
  deadline : Int32
  phase : Int32?
  delays : Array[Int32]?
}

///|
priv suberror BadRequest {
  BadRequest(String)
}

///|
fn object_at(
  value : Json,
  name : String,
  allowed : Array[String],
) -> Map[String, Json] raise BadRequest {
  guard value is Object(fields) else {
    raise BadRequest("\{name} must be an object")
  }
  for key, _ in fields {
    if !allowed.contains(key) {
      raise BadRequest("unexpected field in \{name}")
    }
  }
  fields
}

///|
fn required(obj : Map[String, Json], key : String) -> Json raise BadRequest {
  match obj.get(key) {
    Some(value) => value
    None => raise BadRequest("missing field '\{key}'")
  }
}

///|
fn text_at(obj : Map[String, Json], key : String) -> String raise BadRequest {
  guard required(obj, key) is String(s) else {
    raise BadRequest("'\{key}' must be a string")
  }
  s
}

///|
/// Require a decimal integer token. Reading the lexeme prevents a value
/// such as 1.0000000000000001 being rounded into an admissible tick.
fn natural(value : Json, field : String) -> Int32 raise BadRequest {
  guard value is Number(_, repr=Some(s)) else {
    raise BadRequest("'\{field}' must be an unsigned decimal integer")
  }
  let mut n = 0
  for ch in s {
    if ch < '0' || ch > '9' {
      raise BadRequest("'\{field}' must be an unsigned decimal integer")
    }
    let digit = ch.to_int() - 48
    if n > (2147483647 - digit) / 10 {
      raise BadRequest("'\{field}' is too large")
    }
    n = n * 10 + digit
  }
  n
}

///|
fn number_at(obj : Map[String, Json], field : String) -> Int32 raise BadRequest {
  natural(required(obj, field), field)
}

///|
fn read_action(obj : Map[String, Json]) -> @scan.Action raise BadRequest {
  if obj.contains("enter") == obj.contains("select") {
    raise BadRequest("expected exactly one of 'enter' or 'select'")
  }
  if obj.contains("enter") {
    Enter(text_at(obj, "enter"))
  } else {
    Select(text_at(obj, "select"))
  }
}

///|
fn read_pages(obj : Map[String, Json]) -> @scan.Layout raise {
  guard required(obj, "pages") is Array(pages) else {
    raise BadRequest("pages must be an array")
  }
  let spec : Array[@scan.Page] = []
  for value in pages {
    let row = object_at(value, "page", ["id", "slots"])
    spec.push({
      id: text_at(row, "id"),
      slots: read_slots(required(row, "slots")),
    })
  }
  @scan.compile(spec)
}

///|
fn read_slots(raw : Json) -> Array[@scan.Slot] raise BadRequest {
  guard raw is Array(values) else { raise BadRequest("slots must be an array") }
  let slots : Array[@scan.Slot] = []
  for value in values {
    let obj = object_at(value, "slot", ["ms", "select", "enter"])
    slots.push({ action: read_action(obj), ms: number_at(obj, "ms"), })
  }
  slots
}

///|
fn parse_text(text : String) -> Json raise BadRequest {
  if text.length() > 1048576 {
    raise BadRequest("request exceeds 1048576 UTF-16 units")
  }
  let raw = @json.parse(
    text[:],
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
    _ => raise BadRequest("invalid JSON, duplicate field or excessive nesting")
  }
  raw
}

///|
fn read_timing(obj : Map[String, Json]) -> @scan.Timing raise BadRequest {
  let params = object_at(required(obj, "timing"), "timing", [
    "first", "repeat", "delay_min", "delay_max", "settle", "reserve",
  ])
  {
    first: number_at(params, "first"),
    repeat: number_at(params, "repeat"),
    delay_min: number_at(params, "delay_min"),
    delay_max: number_at(params, "delay_max"),
    settle: number_at(params, "settle"),
    reserve: number_at(params, "reserve"),
  }
}

///|
fn read(text : String) -> Request raise {
  let raw = parse_text(text)
  let obj = object_at(raw, "request", [
    "version", "pages", "page", "item", "timing", "deadline", "phase", "delays",
  ])
  if number_at(obj, "version") != 1 {
    raise BadRequest("expected version 1")
  }
  let timing = read_timing(obj)
  let phase = match obj.get("phase") {
    Some(number) => Some(natural(number, "phase"))
    None => None
  }
  let delays = match obj.get("delays") {
    Some(Array(values)) => Some(values.map(v => natural(v, "delays")))
    Some(_) => raise BadRequest("delays must be an array")
    None => None
  }
  {
    layout: read_pages(obj),
    page: text_at(obj, "page"),
    item: text_at(obj, "item"),
    deadline: number_at(obj, "deadline"),
    timing,
    phase,
    delays,
  }
}
