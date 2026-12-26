import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { audit } from "../docs/assets/engine.mjs";
import { check } from "../tools/audit.mjs";

const cwd = fileURLToPath(new URL("../", import.meta.url));
const read = name => readFileSync(new URL(`../examples/${name}.json`, import.meta.url), "utf8");
function run(arg, input) {
  const res = spawnSync(process.execPath, ["tools/audit.mjs", arg], {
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
