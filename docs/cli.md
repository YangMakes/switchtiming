# Check a page from a file

Build the engine once with MoonBit and Node.js 20 or newer. The CLI and web demo import the same compiled module. There is no npm install step or network call.

```sh
node tools/build.mjs
node tools/audit.mjs examples/panel.json
node tools/audit.mjs - < examples/river.json > report.json
```

To check samples of the actual highlighted actions, see [the trace command](traces.md). To redistribute dwell on a flat page, use [the balance command](balancing.md) and its separate request format.

The last command exits 1 because the example has late starts. Read the report even in that case.

| Status | Exit | Meaning |
| --- | --- | --- |
| `pass` | 0 | A route exists and all starting phases meet the deadline. |
| `miss` | 1 | A route exists but some starting phases miss the deadline. |
| `blocked` | 1 | A structural route exists but input uncertainty or margins block it. |
| `disconnected` | 1 | The requested item exists elsewhere, with no path from this page. |
| `invalid` | 2 | The request violates the input contract. File and encoding errors also exit 2 and are printed on stderr. |

## Version 1 request

Use UTF-8 and nonnegative integer tokens in decimal notation. The parser rejects duplicate and unknown keys, decimals, exponents, and durations outside the [model limits](model.md). The request length is limited to 1,048,576 UTF-16 code units.

```json
{
  "version": 1,
  "page": "bar",
  "item": "send",
  "deadline": 150,
  "timing": {
    "first": 2, "repeat": 3,
    "delay_min": 11, "delay_max": 100,
    "settle": 13, "reserve": 7
  },
  "pages": [{
    "id": "bar",
    "slots": [
      {"select": "send", "ms": 110},
      {"select": "skip", "ms": 109}
    ]
  }],
  "phase": 0,
  "delays": [40]
}
```

In each slot choose exactly one of `select` or `enter`. The latter names a page that restarts at phase zero. [The panel example](../examples/panel.json) uses a group transition.

Only two fields are optional. `phase` selects a single starting phase to replay and defaults to the first worst phase when reachable. It must be within the first rotation. `delays` supplies one input latency per step in that replay. Each must lie between the configured bounds inclusive. Without it the engine uses the maximum latency at every step. The coverage and pass/fail decision always refer to **all** starting phases.

## Reading the report

- `on_time / period` is the fraction of integer phases meeting the deadline. `misses` contains half-open intervals. An empty list means every phase succeeds.
- `summary` has the minimum, median, 95th percentile and maximum of the guaranteed times, with the earliest worst phase. `spans` encodes the exact curve.
- `route.steps` contains the relative waits and delay bounds. `route.hits` shows what actually receives focus under the selected delays. `at` is measured from the request. A route can finish late even though it selects the correct item.
- `windows` describes the opening page. `barriers` names the timing bottlenecks on a blocked route. In a blocked or disconnected report, both `route` and `summary` are null.
- In the example above only 49 of the 219 starting phases meet the deadline, so the report says `miss`. At phase 0 the press waits for 2 ms and arrives at 42 ms with the specified latency.

## Use from JavaScript

```js
import { audit } from "./docs/assets/engine.mjs"
import { readFileSync } from "node:fs"
const request = readFileSync("examples/panel.json", "utf8")
const report = JSON.parse(audit(request))
console.log(report.status, report.on_time, report.period)
```

The exported function accepts and returns strings. The library itself does all parsing, validation, graph analysis and replay in MoonBit.
