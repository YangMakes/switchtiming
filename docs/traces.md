# Test what actually had focus

A timing model helps only if the scanner follows its declared rotation. Record a short sequence of timestamps and focused actions without collecting any user input. Run it against the same page definition used for an audit.

```sh
node tools/build.mjs
node tools/audit.mjs --trace examples/trace.json
```

[This seven-sample fixture](../examples/trace.json) exits 1. At 1000 ms the model expects centre, but the log still shows left. No single change of time origin explains all seven points. The best fit retains six.

## Input and output

Use `version` 1, `pages` and `page` from the [audit format](cli.md). Replace item, deadline and timing fields with `samples`, an array of 1 to 16,384 records. Each has `at` and exactly one of `select` or `enter`. Time is a nonnegative integer millisecond up to 2,147,483,647. The records must be in nondecreasing order. Each votes separately, including simultaneous observations. A well-formed label missing from the layout counts as a disagreement.

The clock is local to **one continuous run of one page**. Start a new trace after a page reset, and handle pauses in the recording clock. Input delay and selection deadlines play no part in this check. Those belong to a separate audit.

| Result | Exit | Meaning |
| --- | --- | --- |
| `pass` | 0 | Every recorded action agrees at its stated time. |
| `shifted` | 1 | Every action fits a common offset, but some disagree at offset zero. |
| `inconsistent` | 1 | No constant offset explains every observation. |
| `invalid` | 2 | A field or processing limit was violated. |

`on_clock` counts matches without adjustment. `first_mismatch` gives the zero-based index, time, expected and observed actions, or null. `best` gives the most matches possible for one constant offset. `offsets` stores all maximizing offsets as sorted half-open intervals in the first rotation. For convenience `shift` represents the one nearest zero as a signed value, preferring positive in a tie. Add it to the observation time and reduce modulo the period before looking up focus. It is a diagnostic hint. The exit status always uses the unadjusted clock.

In MoonBit call `layout.align(page, observations)`. In JS call `trace(jsonText)` in the compiled engine and parse its output. The [implementation](../src/trace.mbt) shifts each matching focus interval backwards by the sample time, splits wraps and counts the overlapping intervals by sorting and sweeping endpoints. For r runs, n samples and m matching sample/run pairs the time is O(r + n log(r + 1) + m log(m + 1)) with expected constant-time map operations. Storage is O(r + m), independent of the period in milliseconds. The pair limit is 262,144. [The reference test](../src/trace_test.mbt) enumerates every offset on 900 small rotations.

## A regression in a real scanner

[Reedpost](https://github.com/YangMakes/Reedpost) is a game by the same developer. Its one-switch control cycles through left, centre, right and centre once per four seconds. The optional adapter imports the game module from a local directory, so supply only a trusted copy. The adapter needs no network, browser, camera or key.

```sh
node tools/reedpost.mjs ../Reedpost
```

For this check we loaded each released simulation, advanced it in increments of 1/60 s for 24 s and sampled before every advance. We converted frame times to milliseconds by rounding down. The target changes on integer seconds, so that conversion preserves the expected lane. The original game accumulated the scan time by repeatedly adding 1/120 s. Some sums fell just short of the next whole second.

| Game source | On its own clock | Best fit | Earliest discrepancy |
| --- | ---: | ---: | --- |
| [0.1.0](https://github.com/YangMakes/Reedpost/blob/68c5dae5a47c81f4af394b6ec47a4a2764c7b151/docs/core/voyage.js) | 1424 / 1440 | 1432 / 1440 | At 1000 ms the lane was still left |
| [0.1.1](https://github.com/YangMakes/Reedpost/blob/6fd207db3d784cbcf51b6ce27d8945a039cb3e0c/docs/core/voyage.js) | 1440 / 1440 | 1440 / 1440 | None |

[The fix](https://github.com/YangMakes/Reedpost/commit/6fd207db3d784cbcf51b6ce27d8945a039cb3e0c) counts simulation steps and repaints when focus changes. This harness checks the simulation's selection state. It cannot measure display refresh, device latency or a person's reaction time. Even a clean trace cannot determine what happened between sample points. For example, the new trace permits every offset from 0 to 16 ms inclusive.

The [separate allocation example](balancing.md) explores a different possible rhythm under hypothetical deadlines. The released game keeps the original one-second dwells.
