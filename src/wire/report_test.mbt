///|
let base : String =
  #|{"version":1,"page":"用途","item":"茶","deadline":40,
  #| "timing":{"first":3,"repeat":6,"delay_min":2,"delay_max":7,"settle":1,"reserve":1},
  #| "pages":[{"id":"用途","slots":[{"enter":"饮品","ms":5}]},
  #|          {"id":"饮品","slots":[{"select":"茶","ms":8}]}]}

///|
fn response(input : String) -> Map[String, Json] raise {
  let encoded = @wire.audit(input)
  guard @json.parse(encoded[:]) is Object(fields) else {
    fail("expected object")
  }
  fields
}

///|
test "review a menu with Unicode labels and replay actual press latencies" {
  let input = base.replace(
    old="\"version\":1",
    new="\"version\":1,\"phase\":4,\"delays\":[2,6]",
  )
  let fields = response(input)
  @debug.assert_eq(fields["status"], Json::string("pass"))
  @debug.assert_eq(fields["item"], Json::string("茶"))
  guard fields["route"] is Object(trace) else { fail("missing trace") }
  guard trace["hits"] is Array(hits) else { fail("missing hits") }
  guard hits[1] is Object(last) else { fail("missing second hit") }
  @debug.assert_eq(last["at"], Json::number(17))
  @debug.assert_eq(last["page"], Json::string("饮品"))
}

///|
test "invalid input returns a diagnostic instead of a timing result" {
  for
    patch in [
      "\"version\":1,\"version\":1", "\"version\":2", "\"version\":1.0", "\"version\":1.0000000000000001",
      "\"version\":1e0", "\"version\":\"1\"", "\"version\":1,\"phase\":-0", "\"version\":1,\"phase\":5",
      "\"version\":1,\"phase\":2147483648", "\"version\":1,\"delays\":[]", "\"version\":1,\"delays\":[2,8]",
      "\"version\":1,\"unused\":0", "\"version\":1,\"phase\":null", "\"version\":1,\"delays\":false",
    ] {
    let bad = base.replace(old="\"version\":1", new=patch)
    let fields = response(bad)
    @debug.assert_eq(fields["status"], Json::string("invalid"))
    assert_true(fields.contains("error"))
    assert_false(fields.contains("route"))
  }
}

///|
test "malformed layouts, misspelled keys and empty requests fail" {
  for
    invalid in [
      "",
      "{",
      "[]",
      "null",
      "{}",
      base.replace(
        old="\"select\":\"茶\"",
        new="\"select\":\"茶\",\"enter\":\"用途\"",
      ),
      base.replace(old="\"select\":", new="\"action\":"),
      base.replace(old="\"delay_max\":7", new="\"delay_mx\":7"),
      base.replace(old="\"delay_max\":7", new="\"delay_max\":1"),
      base.replace(old="\"item\":\"茶\"", new="\"item\":\"Coffee\""),
      base.replace(old="\"enter\":\"饮品\"", new="\"enter\":\"not-there\""),
      base.replace(old="\"ms\":5", new="\"ms\":0"),
    ] {
    @debug.assert_eq(response(invalid)["status"], Json::string("invalid"))
  }
}

///|
test "a missing deadline and an unreachable action have different results" {
  let missed = response(
    base.replace(old="\"deadline\":40", new="\"deadline\":20"),
  )
  @debug.assert_eq(missed["status"], Json::string("miss"))
  @debug.assert_eq(missed["on_time"], Json::number(0))
  let disconnected = response(
    base.replace(old="\"enter\":\"饮品\"", new="\"enter\":\"用途\""),
  )
  @debug.assert_eq(disconnected["status"], Json::string("disconnected"))
  @debug.assert_eq(disconnected["route"], @json.null)
  let blocked = response(
    base.replace(old="\"ms\":5", new="\"ms\":5},{\"ms\":1,\"select\":\"x\""),
  )
  @debug.assert_eq(blocked["status"], Json::string("blocked"))
  guard blocked["barriers"] is Array(cut) else { fail("missing diagnostic") }
  @debug.assert_eq(cut.length(), 1)
}

///|
let flat : String =
  #|{"version":1,
  #| "slots":[{"item":"茶","ms":7,"low":6,"high":20},{"item":"水","ms":13,"low":6,"high":20}],
  #| "deadlines":{"茶":17,"水":17},
  #| "timing":{"first":2,"repeat":0,"delay_min":1,"delay_max":3,"settle":0,"reserve":0}}

///|
fn proposed(input : String) -> Map[String, Json] raise {
  guard @json.parse(@wire.balance(input)[:]) is Object(fields) else {
    fail("missing allocation report")
  }
  fields
}

///|
test "wire balance returns a checked allocation or an explicit infeasibility witness" {
  let p = proposed(flat)
  @debug.assert_eq(p["status"], Json::string("pass"))
  @debug.assert_eq(p["durations"], Json::array([10, 10]))
  @debug.assert_eq(p["max_lateness"], Json::number(0))
  @debug.assert_eq(p["peak_change"], Json::number(3))
  let late = proposed(flat.replace(old="\"茶\":17", new="\"茶\":15"))
  @debug.assert_eq(late["status"], Json::string("miss"))
  @debug.assert_eq(late["max_lateness"], Json::number(1))
  let bad = proposed(flat.replace(old="\"reserve\":0", new="\"reserve\":8"))
  @debug.assert_eq(bad["status"], Json::string("impossible"))
  guard bad["conflict"] is Array(chain) else { fail("missing proof") }
  assert_true(chain.length() > 0)
  assert_false(bad.contains("durations"))
}

///|
test "balance uses the same exact integer and identifier checks as audit" {
  for
    input in [
      base,
      "{}",
      flat.replace(old="\"茶\":17", new="\"茶\":17.0"),
      flat.replace(old="\"茶\":17", new="\"茶\":17,\"茶\":20"),
      flat.replace(old="\"茶\":17", new="\"果\":17"),
      flat.replace(old="\"茶\":17", new="\"茶\":17,\"果\":20"),
      flat.replace(old="\"high\":20", new="\"high\":4"),
      flat.replace(old="\"ms\":7", new="\"ms\":1,\"enter\":\"A\""),
      flat.replace(old="\"item\":\"水\"", new="\"item\":\"茶\""),
      flat.replace(old="\"slots\":[", new="\"slots\":false,\"other\":["),
    ] {
    let report = proposed(input)
    @debug.assert_eq(report["status"], Json::string("invalid"))
    assert_false(report.contains("conflict"))
  }
}

///|
test "trace differentiates a reset from a selection and reports the clock disagreement" {
  let raw =
    #|{"version":1,"page":"q",
    #|"pages":[{"id":"q","slots":[{"ms":1,"enter":"q"},{"ms":1,"select":"q"}]}],
    #|"samples":[{"at":0,"select":"q"},{"at":1,"enter":"q"}]}
  guard @json.parse(@wire.trace(raw)[:]) is Object(r) else {
    fail("missing report")
  }
  @debug.assert_eq(r["status"], Json::string("shifted"))
  @debug.assert_eq(r["on_clock"], Json::number(0))
  @debug.assert_eq(r["best"], Json::number(2))
  @debug.assert_eq(r["shift"], Json::number(1))
  let bad = raw.replace(old="\"at\":1", new="\"at\":1.00000000000000001")
  guard @json.parse(@wire.trace(bad)[:]) is Object(invalid) else {
    fail("missing report")
  }
  @debug.assert_eq(invalid["status"], Json::string("invalid"))
}
