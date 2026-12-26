# Switch Timing · 单键扫描时序分析

[Open the interactive lab · 在线试用](https://yangmakes.github.io/switchtiming/) · [中文上手指南](docs/start-zh.md) · [Timing model](docs/model.md)

A MoonBit library for developers of single-switch menus and timed games. Focus advances by itself. One press chooses the highlighted action. **Will the intended action still have focus when the input arrives?**

Take a 110 ms focus slot. Reserve 13 ms at its start and 7 ms at its end. An input takes 11–100 ms to arrive. A press issued at 2 ms can land anywhere from 13 to 102 ms, inclusive. That is the only safe issuance time. Shorten that slot by just 1 ms and there is none.

开发者可以检查每个操作能否留出足够的响应时间。输入延迟和前后缓冲都以整数毫秒建模。这个工具适合排查菜单、沟通面板或小游戏中的时间问题。实际体验仍需请使用者测试。

## Try a one-millisecond experiment

In the [lab](https://yangmakes.github.io/switchtiming/), choose **Left**. At 610 ms the highlight is still on the left. Why is the worst-case selection time 3540 ms? Move the start back just one millisecond. Now a press after the minimum 200 ms wait can land at 949 ms even with the maximum 140 ms delay. At 950 ms the reserved margin begins. A later request has to wait for the next lap.

The site works in English and Chinese. Each experiment includes an exact JSON request. You can load it into the editor, run the compiled MoonBit engine locally and save a machine-readable report.

## Check a real request

```sh
node tools/build.mjs
node tools/audit.mjs examples/panel.json
```

Use [the CLI and JavaScript guide](docs/cli.md) for JSON fields, input validation, exit codes and replay options. The thin Node.js wrapper needs Node 20 or newer. The pure MoonBit package has no Node dependency.

## Compare the model with a recording

```sh
node tools/audit.mjs --trace examples/trace.json
```

This deliberately failing log points to the first incorrect highlight at 1000 ms. [Reproduce the issue with two releases of a game](docs/traces.md). With 1440 simulation samples the old version had 16 discrepancies. The fixed version had none.

## Keep the four-second rotation

```sh
node tools/audit.mjs --balance examples/balance.json
```

A highlight visits left, centre, right, centre for 1000 ms each. The two sides can miss their sample deadlines by 500 ms. Redistributing the same four seconds to 1500, 500, 1500 and 500 ms brings both sides on time. The centre's worst time rises from 1540 to 2040 ms. [Inspect the trade-off and verify the optimality proof](docs/balancing.md).

## Try the model

With the [MoonBit toolchain](https://www.moonbitlang.com/download/) installed, run the examples in [the test suite](src/windows_test.mbt).

```sh
moon check --frozen --deny-warn
moon test --frozen --target wasm-gc
moon test --frozen --target js
moon test --frozen --target native
```

```moonbit
let layout = @switchtiming.compile([
  { id: "bar", slots: [
      { action: Select("send"), ms: 110 },
      { action: Select("skip"), ms: 109 },
  ] },
])
let timing : @switchtiming.Timing = {
  first: 2, repeat: 3, delay_min: 11, delay_max: 100, settle: 13, reserve: 7,
}
let windows = layout.windows("bar", timing)
// windows[0].safe_width == 1
// windows[1].shortfall == 1
```

## What a window means

A page repeats indefinitely. Each slot includes its start and excludes its end. Repeating the same action in adjacent slots keeps focus continuous, even across the seam. A constant page never changes focus.

For each continuous focus run, `safe_start` and `safe_width` describe the circular band of **earliest arrival** phases for which every possible arrival belongs to the same action, clear of both margins. `shortfall` measures how much longer the run needs to be to fit one such instant. `Layout::focus` reads the action at elapsed time using a binary search over runs.

## Check a deadline

```moonbit
let plan = layout.plan("bar", "send", timing)
let result = plan.coverage(150)
let worst = plan.summary().unwrap().worst_phase
let route = plan.route(worst).unwrap()
plan.verify(worst, route)
```

Use `plan.diagnose()` to distinguish an unreachable item from a blocked focus window before unwrapping optional results. The graph can contain submenus, repeated items, cycles and resets. The planner minimizes the worst guaranteed time, then the press count. Every page change is observed before the next press is scheduled.

For a worked example, the proof and the input limits, see [the timing model](docs/model.md). The [public interface](src/pkg.generated.mbti) lists all types and methods. Run `sh tools/check.sh` to check four backends and the CLI. A separate [per-tick reference](src/oracle_test.mbt) checks the fast algorithm across 16,552 initial phases.

## Run the lab locally

```sh
node tools/build.mjs
python3 -m http.server 8000 --bind 127.0.0.1 --directory docs
```

Open [localhost](http://127.0.0.1:8000/). Development requires the MoonBit toolchain. The static site uses no external scripts, services or fonts. Its optional DOM tests use pinned development dependencies with Node 22.15 or newer.

```sh
npm ci --prefix qa --ignore-scripts --no-audit --no-fund
node --test qa/ui.test.mjs
```

These tests simulate the DOM, exercise a worker through Node's worker threads and check accessible structure. They do not simulate the visual layout or a hardware switch. The [manual Linux workflow](.github/workflows/verify.yml) verifies the toolchain downloads and runs the checks on a public source snapshot.

## Scope and license

This is an original implementation with no third-party runtime dependencies. It models a discrete scanner and developer-supplied timing bounds. It does not measure a person's ability or certify accessibility. Development uses AI assistance for implementation, testing and documentation.

[MIT](LICENSE)
