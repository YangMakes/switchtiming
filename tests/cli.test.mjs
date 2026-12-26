import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { audit, balance, trace } from "../docs/assets/engine.mjs";
import { check } from "../tools/audit.mjs";

const cwd = fileURLToPath(new URL("../", import.meta.url));
const read = name => readFileSync(new URL(`../examples/${name}.json`, import.meta.url), "utf8");
function run(arg, input) {
  const res = spawnSync(process.execPath, ["tools/audit.mjs", ...[arg].flat()], {
    cwd, encoding: "utf8", input, maxBuffer: 8 * 1024 * 1024,
  });
  if (res.error) throw res.error;
  return res;
}

for (const [name, status, code] of [
  ["river", "miss", 1], ["centre", "pass", 0],
  ["panel", "pass", 0], ["narrow", "blocked", 1],
]) {
  test(`file, stdin and library agree on ${name}`, async () => {
    const input = read(name);
    const expected = audit(input);
    assert.equal(JSON.parse(expected).status, status);
    assert.deepEqual(await check(input), { json: expected, code });
    for (const result of [run(`examples/${name}.json`), run("-", input)]) {
      assert.equal(result.status, code);
      assert.equal(result.stderr, "");
      assert.equal(result.stdout, expected + "\n");
    }
  });
}

test("JSON syntax errors and noninteger durations have a separate exit code", async () => {
  for (const text of ["", "null", read("river").replace("2000", "2e3"),
    read("river").replace('"version": 1', '"version": 1, "version": 1')]) {
    const result = await check(text);
    assert.equal(result.code, 2);
    assert.equal(JSON.parse(result.json).status, "invalid");
  }
  assert.equal(run("-", "{").status, 2);
  assert.equal(run("-", Buffer.from([0xc0, 0xaf])).status, 2);
});

test("Unicode IDs, literal property names and exact latency replay", () => {
  const request = JSON.parse(read("panel"));
  request.phase = 55;
  request.delays = [41, 75];
  request.page = request.pages[0].id = "__proto__";
  request.pages[1].slots[2].enter = request.page;
  request.item = request.pages[1].slots[1].select = "🍵 茶";
  const output = JSON.parse(audit(JSON.stringify(request)));
  assert.equal(output.route.hits.at(-1).action.select, "🍵 茶");
  assert.deepEqual(output.route.delays, [41, 75]);
  assert.equal(output.route.hits[1].at, output.route.steps[0].wait + output.route.steps[1].wait + 116);
});

test("large failing report fully drains into a pipe", () => {
  const request = JSON.parse(read("river"));
  request.deadline = 1;
  request.pages[0].slots = Array.from({ length: 4096 }, (_, i) =>
    ({ select: i % 2 ? "other" : "left", ms: 900 }));
  const input = JSON.stringify(request);
  const expected = audit(input);
  assert.ok(expected.length > 512 * 1024);
  const result = run("-", input);
  assert.equal(result.status, 1, result.stderr);
  assert.equal(result.stdout.length, expected.length + 1);
  assert.equal(result.stdout, expected + "\n");
});


// A consumer can check the returned witness without calling the planner,
// running Bellman–Ford or trusting the solver's reported times.
function verify(request, result) {
  const { slots, timing: t, deadlines } = request;
  const sizes = slots.map(s => s.ms);
  const period = sizes.reduce((a, b) => a + b, 0);
  const floor = t.first + t.delay_max;
  const trim = t.settle + t.reserve + t.delay_max - t.delay_min;
  const count = sizes.length;

  function certificate(chain, lateness, peak) {
    assert.ok(chain.length > 0 && chain.length <= count + 1);
    let sum = 0;
    for (const [index, arc] of chain.entries()) {
      const i = arc.slot;
      let expected;
      if (arc.rule === "period_upper" || arc.rule === "period_lower") {
        assert.equal(i, -1);
        expected = arc.rule === "period_upper" ? [0, count, period] : [count, 0, -period];
      } else {
        const slot = slots[i];
        assert.ok(slot);
        if (arc.rule === "gap_after") {
          let j = i + 1;
          while (slots[j % count].item !== slot.item) ++j;
          const gap = deadlines[slot.item] + lateness - floor - trim;
          expected = [i + 1, j % count, gap - (j >= count ? period : 0)];
        } else if (arc.rule === "dwell_upper") {
          expected = [i, i + 1, Math.min(slot.ms + peak, slot.high)];
        } else {
          assert.equal(arc.rule, "dwell_lower");
          expected = [i + 1, i, -Math.max(slot.low, slot.ms - peak, trim + 1)];
        }
      }
      assert.deepEqual([arc.from, arc.to, arc.bound], expected);
      assert.equal(arc.to, chain[(index + 1) % chain.length].from);
      sum += arc.bound;
    }
    assert.ok(sum < 0);
  }

  // Count waits by the complementary gaps between usable runs. The old
  // schedule may have occurrences that do not admit a safe press at all.
  function measure(item, lengths) {
    const runs = [];
    let at = 0;
    for (const [i, d] of lengths.entries()) {
      if (slots[i].item === item && d > trim) runs.push([at, at + d - trim]);
      at += d;
    }
    if (!runs.length) return { on_time: 0, worst: null };
    const gaps = runs.map(([, end], i) => (runs[i + 1]?.[0] ?? runs[0][0] + period) - end);
    const spare = deadlines[item] - floor;
    const on_time = spare < 0 ? 0 : gaps.reduce((n, len) => n - Math.max(0, len - spare), period);
    return { on_time, worst: floor + Math.max(...gaps) };
  }

  assert.equal(result.version, 1);
  if (result.status === "impossible") {
    assert.equal(result.durations, undefined);
    return certificate(result.conflict, floor + period, period);
  }
  const { durations, items, max_lateness: lateness, peak_change: peak } = result;
  assert.equal(result.period, period);
  assert.equal(durations.length, count);
  assert.equal(durations.reduce((a, b) => a + b, 0), period);
  for (const [i, d] of durations.entries()) {
    assert.ok(Number.isInteger(d) && d >= slots[i].low && d <= slots[i].high && d > trim);
  }
  assert.equal(peak, Math.max(...durations.map((d, i) => Math.abs(sizes[i] - d))));
  assert.deepEqual(items.map(x => x.item).sort(), Object.keys(deadlines).sort());
  for (const entry of items) {
    assert.equal(entry.deadline, deadlines[entry.item]);
    assert.deepEqual(entry.before, measure(entry.item, sizes));
    assert.deepEqual(entry.after, measure(entry.item, durations));
  }
  assert.equal(lateness, Math.max(...items.map(x => x.after.worst - x.deadline)));
  assert.equal(result.status, lateness > 0 ? "miss" : "pass");
  certificate(result.earlier, lateness - 1, period);
  if (peak) certificate(result.closer, lateness, peak - 1);
  else assert.equal(result.closer, null);
}

test("rebalancing a four-stop cycle returns two independently checkable bounds", async () => {
  const text = read("balance");
  const request = JSON.parse(text);
  const expected = balance(text);
  const answer = JSON.parse(expected);
  assert.deepEqual(answer.durations, [1500, 500, 1500, 500]);
  verify(request, answer);
  assert.deepEqual(await check(text, "balance"), { json: expected, code: 0 });
  for (const result of [run(["--balance", "examples/balance.json"]), run(["--balance", "-"], text)]) {
    assert.equal(result.status, 0, result.stderr);
    assert.equal(result.stdout, expected + "\n");
  }
  answer.earlier[0].bound--;
  assert.throws(() => verify(request, answer), assert.AssertionError);
});

test("return a best miss, a proof of impossibility, or a parse error separately", () => {
  const req = JSON.parse(read("balance"));
  for (const [low, status] of [[600, "miss"], [1001, "impossible"], [0, "invalid"]]) {
    req.slots.forEach(s => s.low = low);
    const cli = run(["--balance", "-"], JSON.stringify(req));
    const result = JSON.parse(cli.stdout);
    assert.equal(result.status, status);
    assert.equal(cli.status, low === 0 ? 2 : 1);
    if (low) verify(req, result);
  }
  assert.equal(run(["--unknown", "-"], "").status, 2);
});

test("check proofs with wide arithmetic, missing old windows and repeated item names", () => {
  for (const n of [2, 3, 6, 12, 128]) {
    const request = JSON.parse(read("balance"));
    const names = n === 2 ? ["🍵", "__proto__"] : ["🍵", "__proto__", "constructor"];
    request.slots = Array.from({ length: n }, (_, i) => ({
      item: names[i % names.length], ms: i % 2 ? 119600 : 100, low: 1, high: 8000000,
    }));
    for (const deadline of [0, 3000000, 2147483647]) {
      request.deadlines = Object.fromEntries(names.map(k => [k, deadline]));
      verify(request, JSON.parse(balance(JSON.stringify(request))));
    }
  }
});

test("unadjusted trace decides exit status, even if another offset fits", async () => {
  const example = read("trace");
  const expected = trace(example);
  const original = JSON.parse(expected);
  assert.equal(original.status, "inconsistent");
  assert.equal(original.best, 6);
  assert.equal(original.first_mismatch.at, 1000);
  assert.deepEqual(original.first_mismatch.expected, { select: "centre" });
  const file = run(["--trace", "examples/trace.json"]);
  assert.equal(file.status, 1);
  assert.equal(file.stdout, expected + "\n");
  const spec = JSON.parse(example);
  spec.samples[2].select = "centre";
  for (const delay of [0, 3, 2000]) {
    const samples = spec.samples.map(x => ({ ...x, at: x.at + delay }));
    const input = JSON.stringify({ ...spec, samples });
    const { code, json } = await check(input, "trace");
    const report = JSON.parse(json);
    const result = run(["--trace", "-"], input);
    assert.equal(code, delay ? 1 : 0);
    assert.equal(result.status, code);
    assert.equal(result.stdout, json + "\n");
    assert.equal(report.status, delay ? "shifted" : "pass");
    assert.equal(report.shift, delay === 2000 ? 2000 : delay === 0 ? 0 : -delay);
    assert.equal(report.best, samples.length);
  }
});

test("inconsistent evidence differs from invalid traces", () => {
  const example = JSON.parse(read("trace"));
  const checkTrace = samples => JSON.parse(trace(JSON.stringify({ ...example, samples })));
  assert.equal(checkTrace([{ at: 0, enter: "unseen" }]).status, "inconsistent");
  for (const samples of [[], null, [{ at: -1, select: "left" }], [{ at: 0, ms: 1 }],
    [{ at: 0, select: "left", enter: "river" }], [...example.samples].reverse()]) {
    assert.equal(checkTrace(samples).status, "invalid");
  }
});
