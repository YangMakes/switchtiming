# A timing model for one switch

Switch Timing answers a specific question. A request arrives at a known focus phase. Can someone choose the requested item by a deadline, with the same intended action at every step, for every input latency in a given interval?

All values are integer milliseconds. The analysis assumes a deterministic scanner, an observable change of page and a person or controller able to time presses subject to the stated bounds. The implementation uses no measured personal data. Hardware, fatigue, attention and rendering variability require separate testing with users.

## Read a page

A slot includes its start and excludes its end. At the boundary the next slot has focus. A page repeats until a press.

- `Select(id)` finishes the interaction. The same item can appear in several places.
- `Enter(page)` resets that page to phase zero at the **observed arrival** of the input. A jump to the current page is a reset. Cycles are legal.
- Adjacent equal actions merge. This also applies across phase zero. Page IDs and item IDs are case-sensitive, separate namespaces.

| Timing field | Meaning |
| --- | --- |
| `first` | Minimum wait after the request before issuing the first press |
| `repeat` | Minimum wait after observing each transition before issuing another press |
| `delay_min`, `delay_max` | Inclusive input latency bounds after each press |
| `settle` | Ticks excluded from the beginning of each continuous focus run |
| `reserve` | Ticks excluded immediately before the end of each run |

The two margins apply to focus changes within the repeating pattern. A slot that fills an entire page has no such boundary. Use `first` and `repeat` for orientation time when the prompt or a page appears. Press timing uncertainty can be included in the latency interval as long as it matches this non-negative model.

## Work a three-lane example

Focus rotates left, centre, right, centre for 1,000 ms each. Assume first = 200, delay = 40…140, settle = reserve = 50. The task is to select left within 2,000 ms.

1. A left hit must fall in [50, 950). A full 100 ms delay spread fits if the earliest possible hit falls in [50, 850).
2. A press issued as soon as allowed arrives 240…340 ms after the request. The initial phases for an immediate eligible press are [3810, 4000) and [0, 610).
3. At phase 610 the latest arrival just misses. The next safe press is 3,400 ms after the request and arrives at 3,440…3,540 ms.
4. A 2,000 ms deadline permits up to 1,660 ms of additional waiting. The missed interval is [610, 2150). Exactly 2,460 of 4,000 integer starting phases meet the deadline.

This fraction describes a scan cycle. It is a success probability only under a uniform starting-phase model. Every reported deadline includes its final tick.

## Why the calculation is exact

### Safe openings

For a nonconstant run of width W, the legal earliest-hit band has width

```text
max(0, W - settle - reserve - (delay_max - delay_min))
```

It starts at the run start plus settle. The latest possible arrival must stay before the reserved end. With integer time, even a width of one is usable. A width of zero is blocked. Comparing only the two endpoint actions could admit a press that crosses a different action between them.

### Continuation costs

After any jump we know the next page, phase zero and the minimum wait `repeat`. The earliest eligible press in a given window dominates every later press in it. Waiting a whole additional rotation can only increase the completion time. Travel times therefore need one edge per usable run.

A fixed choice has worst time `wait + delay_max + next_cost`. The observation of each reset removes the previous delay from the new page's phase. All delays may attain their upper bounds in sequence, so this bound is attainable. Taking the minimum across choices gives the optimal guarantee.

The reverse shortest-path search settles pages in increasing order of (time, press count). Every edge raises this pair, even a zero-time jump. A cycle among reset states cannot improve the result. The initial state may still benefit from resetting the starting page. The first decision is evaluated separately with its actual phase and `first` wait.

### All starting phases in one sweep

Rotate every usable first-action window backwards by `first + delay_min` and split wrapped windows at zero. These disjoint intervals describe when a press can be issued immediately after the first wait. Its guaranteed cost inside the interval is B = first + delay_max + continuation cost.

For a future opening at phase A, the cost from phase p is `A + B - p`. All waiting choices have slope −1. Scan from right to left and keep the smallest future intercept `A + B`, seeded by the next rotation. Between intervals the answer is this line. Inside an interval take the lower of that line and the constant B. They cross at most once. This also handles a slow submenu that is better skipped in favour of a later direct action.

The resulting spans support binary-search lookup, exact deadline counts, missed intervals and nearest-rank percentiles. A flat span either passes or fails in full. In a falling span the failures form one prefix. Quantiles use binary search over the integer costs with this count.

### Complexity and limits

With V pages, E continuous runs and K usable start-page openings, planning costs O(V² + E + K log K) time and O(V + E) space. One lookup costs O(log K), a deadline report O(K), and a quantile O(K log (1 + cost range)). Route reconstruction scans the starting choices, then follows at most V reset states. The storage is independent of the period in milliseconds.

Limits are 64 pages, 16,384 input slots in total, 8,000,000 ms per page and per timing field, and 128 UTF-16 code units per nonblank identifier. These bounds keep phase and route arithmetic within signed 32-bit range. The longest compact route costs at most 65 × 3 × 8,000,000 ms. Invalid dimensions, missing jumps and out-of-range phases are input errors. A disconnected item or a path blocked by narrow windows is a valid negative result.

## Independent checks

`Plan::verify` rechecks each step against raw continuous runs and validates the route totals. It checks feasibility. Optimality is tested independently by [a small-case oracle](../src/oracle_test.mbt) that expands the original slots into one cell per tick, enumerates all candidate waits, checks every tick of the guarded delay interval and uses a bounded number of remaining presses instead of a shortest-path queue.

The deterministic population contains 1,500 page graphs and 16,552 initial phases. The tests compare minimum time, press count, both extremes of latency, missed intervals and percentile ranks. The large-period fixture checks an eight-million-tick rotation without constructing a tick table.
