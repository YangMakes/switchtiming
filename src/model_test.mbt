///|
test "focus changes on the boundary, with consecutive and wrapped slots" {
  let slots : Array[@switchtiming.Slot] = [
    { action: Select("A"), ms: 1, },
    { action: Select("B"), ms: 2, },
    { action: Select("B"), ms: 1, },
    { action: Select("A"), ms: 2, },
  ]
  let layout = @switchtiming.compile([{ id: "row", slots, }])
  @debug.assert_eq(layout.period("row"), 6)
  @debug.assert_eq(layout.pages(), ["row"])
  @debug.assert_eq(layout.items(), ["A", "B"])
  for i in 0..<24 {
    let b = i % 6 >= 1 && i % 6 < 4
    @debug.assert_eq(layout.focus("row", i), Select(if b { "B" } else { "A" }))
  }
}

///|
test "caller edits do not change the compiled scan" {
  let source : Array[@switchtiming.Slot] = [{ action: Select("茶"), ms: 1, }]
  let layout = @switchtiming.compile([{ id: "饮料", slots: source, }])
  source[0] = { action: Select("果汁"), ms: 5, }
  let result = layout.items()
  result[0] = "水"
  @debug.assert_eq(layout.items(), ["茶"])
  @debug.assert_eq(layout.focus("饮料", 2147483647), Select("茶"))
}

///|
test "page jumps and repeated item names are legal" {
  let layout = @switchtiming.compile([
    { id: "A", slots: [{ action: Enter("B"), ms: 8, }], },
    {
      id: "B",
      slots: [{ action: Enter("A"), ms: 2, }, { action: Select("A"), ms: 3, }],
    },
  ])
  @debug.assert_eq(layout.focus("A", 8), Enter("B"))
  @debug.assert_eq(layout.focus("B", 2), Select("A"))
}

///|
test "bad durations, names and references do not enter the runtime" {
  let ok : @switchtiming.Page = {
    id: "p",
    slots: [{ action: Select("x"), ms: 1, }],
  }
  let inputs : Array[Array[@switchtiming.Page]] = [
    [],
    [ok, ok],
    [{ ..ok, id: "   ", }],
    [{ ..ok, id: "\n", }],
    [{ id: "p", slots: [], }],
    [{ id: "p", slots: [{ action: Select(""), ms: 1, }], }],
    [{ id: "p", slots: [{ action: Enter("missing"), ms: 1, }], }],
    [{ id: "p", slots: [{ action: Select("x"), ms: 0, }], }],
    [{ id: "p", slots: [{ action: Select("x"), ms: -1, }], }],
    [{ id: "p", slots: [{ action: Select("x"), ms: 2147483647, }], }],
    [{ id: "p", slots: [{ action: Select("x"), ms: 8000000, }, ok.slots[0]], }],
  ]
  for pages in inputs {
    let fails = try {
      ignore(@switchtiming.compile(pages))
      false
    } catch {
      _ => true
    }
    assert_true(fails)
  }
}

///|
test "invalid position and page are separate errors" {
  let layout = @switchtiming.compile([
    { id: "p", slots: [{ action: Select("ok"), ms: 1, }], },
  ])
  try {
    ignore(layout.focus("p", -1))
    fail("negative time accepted")
  } catch {
    @switchtiming.InvalidPhase(-1) => ()
    other => raise other
  }
  try {
    ignore(layout.focus("oops", 1))
    fail("unknown page accepted")
  } catch {
    @switchtiming.UnknownPage("oops") => ()
    other => raise other
  }
}
