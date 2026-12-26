///|
/// A switch press either completes a selection or starts the named page at
/// phase zero, including when jumping back to the same page.
#derive(Eq, Hash, @debug.Debug)
pub(all) enum Action {
  Select(String)
  Enter(String)
}

///|
/// The focus remains on this action for a positive number of milliseconds.
#derive(Eq, @debug.Debug)
pub(all) struct Slot {
  action : Action
  ms : Int32
}

///|
/// A circular scan. Adjacent equal actions form one continuous focus,
/// including where the end of the list meets the beginning.
#derive(Eq, @debug.Debug)
pub(all) struct Page {
  id : String
  slots : Array[Slot]
}

///|
/// All units are integer milliseconds. First and repeat are minimum waits
/// before issuing a press, measured from the request and from each observed
/// page transition respectively. The input delay includes both endpoints.
#derive(Eq, @debug.Debug)
pub(all) struct Timing {
  first : Int32
  repeat : Int32
  delay_min : Int32
  delay_max : Int32
  settle : Int32
  reserve : Int32
}

///|
/// No waiting, no delay and no focus margins.
pub fn Timing::instant() -> Timing {
  { first: 0, repeat: 0, delay_min: 0, delay_max: 0, settle: 0, reserve: 0, }
}

///|
/// Input or lookup errors. A known item with no feasible route is a valid
/// analysis result, distinct from asking about an unknown identifier.
#derive(Eq, @debug.Debug)
pub(all) suberror InputError {
  InvalidLayout(String)
  InvalidTiming(String)
  UnknownPage(String)
  UnknownItem(String)
  InvalidPhase(Int32)
  InvalidQuery(String)
  InvalidRoute(Int32, String)
}

///|
/// One maximal continuous focus. The run can wrap, so start + width may
/// exceed the period.
priv struct Run {
  action : Action
  start : Int32
  width : Int32
}

///|
priv struct Wheel {
  id : String
  period : Int32
  runs : Array[Run]
}

///|
/// Validated and detached from the caller's mutable arrays.
struct Layout {
  wheels : Array[Wheel]
  index : Map[String, Int32]
  items : Array[String]
}

///|
/// The limits allow every time in a simple path, including one extra reset
/// from an arbitrary start phase, to fit in a signed 32-bit integer.
const MAX_TIME : Int32 = 8_000_000

///|
const MAX_PAGES : Int32 = 64

///|
const MAX_SLOTS : Int32 = 16_384

///|
fn valid_name(s : String) -> Bool {
  if s.length() > 128 || s.trim().is_empty() {
    return false
  }
  for ch in s {
    if ch < ' ' || ch == '\u007f' {
      return false
    }
  }
  true
}

///|
/// Compile a set of pages. Page labels and item labels are separate
/// namespaces. Repeated item names intentionally denote the same action.
pub fn compile(pages : Array[Page]) -> Layout raise InputError {
  if pages.is_empty() || pages.length() > MAX_PAGES {
    raise InvalidLayout("expected 1 to \{MAX_PAGES} pages")
  }
  let index : Map[String, Int32] = Map([])
  let mut count = 0
  for i, page in pages {
    if !valid_name(page.id) || index.contains(page.id) {
      raise InvalidLayout("invalid or duplicate page at index \{i}")
    }
    if page.slots.is_empty() {
      raise InvalidLayout("page '\{page.id}' is empty")
    }
    if page.slots.length() > MAX_SLOTS - count {
      raise InvalidLayout("more than \{MAX_SLOTS} slots")
    }
    count += page.slots.length()
    index[page.id] = i
  }
  let found : Map[String, Bool] = Map([])
  let items : Array[String] = []
  let wheels : Array[Wheel] = []
  for page in pages {
    let runs : Array[Run] = []
    let mut period = 0
    for i, slot in page.slots {
      if slot.ms <= 0 || slot.ms > MAX_TIME - period {
        raise InvalidLayout("invalid duration or period at \{page.id}[\{i}]")
      }
      match slot.action {
        Enter(dest) => if !index.contains(dest) { raise UnknownPage(dest) }
        Select(item) => {
          if !valid_name(item) {
            raise InvalidLayout("invalid item at \{page.id}[\{i}]")
          }
          if !found.contains(item) {
            found[item] = true
            items.push(item)
          }
        }
      }
      match runs.last() {
        Some(prev) if prev.action == slot.action =>
          runs[runs.length() - 1] = { ..prev, width: prev.width + slot.ms, }
        _ => runs.push({ action: slot.action, start: period, width: slot.ms, })
      }
      period += slot.ms
    }
    if runs.length() > 1 && runs[0].action == runs[runs.length() - 1].action {
      let first = runs.remove(0)
      let last = runs.length() - 1
      runs[last] = { ..runs[last], width: runs[last].width + first.width, }
    }
    wheels.push({ id: page.id, period, runs, })
  }
  { wheels, index, items, }
}

///|
fn Layout::wheel_index(self : Layout, page : String) -> Int32 raise InputError {
  match self.index.get(page) {
    Some(idx) => idx
    None => raise UnknownPage(page)
  }
}

///|
/// Page identifiers in input order.
pub fn Layout::pages(self : Layout) -> Array[String] {
  self.wheels.map(wheel => wheel.id)
}

///|
/// Item identifiers in encounter order, including items on disconnected pages.
pub fn Layout::items(self : Layout) -> Array[String] {
  self.items.copy()
}

///|
/// Return the duration of one full rotation in milliseconds.
pub fn Layout::period(self : Layout, page : String) -> Int32 raise InputError {
  self.wheels[self.wheel_index(page)].period
}

///|
/// The action in focus at a non-negative elapsed millisecond. Multiple
/// revolutions are allowed. A boundary belongs to the following slot.
pub fn Layout::focus(
  self : Layout,
  page : String,
  elapsed : Int32,
) -> Action raise InputError {
  let wheel = self.wheels[self.wheel_index(page)]
  if elapsed < 0 {
    raise InvalidPhase(elapsed)
  }
  let phase = elapsed % wheel.period
  // Upper bound on start positions. A wrapped run covers the initial gap.
  let mut lo = 0
  let mut hi = wheel.runs.length()
  while lo < hi {
    let mid = (lo + hi) / 2
    if wheel.runs[mid].start <= phase {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  wheel.runs[if lo == 0 { wheel.runs.length() - 1 } else { lo - 1 }].action
}
