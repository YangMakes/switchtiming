import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { Worker } from "node:worker_threads";
import { JSDOM } from "jsdom";
import axe from "axe-core";
import { mount } from "../docs/lab.mjs";
import { audit, balance, trace } from "../docs/assets/engine.mjs";
import { percent, locate, valueAt } from "../docs/view.mjs";

const read = (p) => readFileSync(new URL("../docs/" + p, import.meta.url), "utf8");
const inputs = Object.fromEntries(
  ["river", "panel", "narrow", "trace", "balance"].map((key) => [
    key,
    JSON.parse(read("assets/" + key + ".json")),
  ]),
);

function fixture(t, locale = "en", access = false) {
  const dom = new JSDOM(read("index.html"), {
    url: "https://example.org/switchtiming/",
    pretendToBeVisual: true,
    ...(access && { runScripts: "outside-only" }),
  });
  t.after(() => dom.window.close());
  const win = dom.window;
  Object.defineProperty(win.navigator, "language", { value: locale });
  const doc = win.document;
  const style = doc.createElement("style");
  style.textContent = read("lab.css");
  doc.head.append(style);
  const errors = [];
  win.addEventListener("error", (e) => errors.push(e.message));
  t.after(() => assert.deepEqual(errors, []));
  const id = (key) => doc.getElementById(key);
  const click = (key) => {
    const b = id(key);
    assert.ok(b && !b.disabled, "missing control " + key);
    b.focus();
    b.click();
  };
  const input = (key, value, type = "change") => {
    const c = id(key);
    c.value = String(value);
    c.dispatchEvent(new win.Event(type, { bubbles: true }));
  };
  const result = () => doc.querySelector(".big").textContent.trim().replace(/\s+/g, " ");
  const workers = new Set();
  win.Worker = class Relay {
    constructor(url) {
      assert.equal(url.href, new URL("../docs/worker.mjs", import.meta.url).href);
      this.w = new Worker(new URL("./relay.mjs", import.meta.url));
      this.w.on("message", (data) => this.onmessage({ data }));
      this.w.on("error", (error) => {
        errors.push(error.message);
        this.onerror(error);
      });
      workers.add(this);
    }
    postMessage(data) {
      this.w.postMessage(data);
    }
    terminate() {
      workers.delete(this);
      return this.w.terminate();
    }
  };
  t.after(() => Promise.all([...workers].map((w) => w.terminate())));
  mount(doc, win, inputs);
  return { id, win, doc, input, click, result, workers };
}

test("one millisecond flips the result and all three lane controls preserve focus", (t) => {
  const { click, id, doc, input, result } = fixture(t, "zh-CN");
  assert.equal(doc.documentElement.lang, "zh-CN");
  assert.equal(result(), "61.5%");
  assert.equal(id("phase").value, "610");
  assert.match(id("steps").textContent, /晚 1,540 ms/);
  click("back");
  assert.equal(id("phase").value, "609");
  assert.match(id("steps").textContent, /提前 1,660 ms/);
  click("forward");
  assert.match(id("steps").textContent, /晚 1,540 ms/);
  input("phase", 0, "input");
  click("back");
  assert.equal(id("phase").value, "3999");
  click("forward");
  assert.equal(id("phase").value, "0");
  for (const [lane, count] of [
    ["centre", "100%"],
    ["right", "61.5%"],
    ["left", "61.5%"],
  ]) {
    click("target-" + lane);
    assert.equal(result(), count);
    assert.equal(doc.activeElement, id("target-" + lane));
    assert.equal(doc.activeElement.getAttribute("aria-pressed"), "true");
  }
  input("deadline", 3540);
  assert.equal(result(), "100%");
  click("language");
  assert.equal(doc.documentElement.lang, "en");
  assert.equal(id("deadline").value, "3540");
  input("deadline", 3539);
  assert.equal(result(), ">99.9%");
  assert.match(doc.querySelector(".result p").textContent, /3,999/);
});

test("every displayed envelope value matches a fresh route for both examples", () => {
  for (const [name, spec] of Object.entries(inputs)) {
    if (!["river", "panel", "narrow"].includes(name)) continue;
    const r = JSON.parse(audit(JSON.stringify(spec)));
    for (let phase = 0; phase < r.period; ++phase) {
      const q = JSON.parse(audit(JSON.stringify({ ...spec, phase })));
      assert.equal(valueAt(r, phase), q.route?.latest ?? null);
      const w = r.windows[locate(r.windows, r.period, phase)];
      assert.ok(phase >= w.start && phase < w.start + w.width);
    }
  }
  assert.equal(percent(1, 4000), "<0.1%");
  assert.equal(percent(3999, 4000), ">99.9%");
});

test("two-page routing, a one-ms repair, invalid timing and reset", (t) => {
  const { id, doc, click, input, result } = fixture(t);
  input("scenario", "panel");
  assert.equal(result(), "100%");
  assert.equal(doc.querySelectorAll(".route li").length, 2);
  input("scenario", "narrow");
  assert.equal(result(), "0%");
  assert.match(id("steps").textContent, /needs 1 ms more/);
  click("widen");
  assert.match(id("steps").textContent, /Wait/);
  assert.equal(doc.querySelectorAll(".route li").length, 2);
  id("params").open = true;
  id("timing").elements.delay_min.value = 181;
  click("apply");
  assert.match(id("timing-error").textContent, /exceeds/);
  id("timing").elements.delay_min.value = 40;
  id("timing").elements.delay_max.value = 181;
  click("apply");
  assert.equal(id("params").open, true);
  assert.equal(result(), "0%");
  click("restore");
  assert.equal(id("timing").elements.delay_max.value, "180");
});

test("pause, escape, end of rotation and changing views stop the preview", (t) => {
  const { win, doc, id, click } = fixture(t);
  let scheduled,
    now = 500;
  Object.defineProperty(win.performance, "now", { value: () => now });
  win.requestAnimationFrame = (fn) => {
    scheduled = fn;
    return 0;
  };
  win.cancelAnimationFrame = () => {
    scheduled = undefined;
  };
  click("play");
  scheduled((now += 1000));
  assert.equal(id("phase").value, "1610");
  assert.equal(id("lit").textContent, "Centre");
  click("play");
  assert.equal(scheduled, undefined);
  click("play");
  doc.dispatchEvent(new win.KeyboardEvent("keydown", { key: "Escape" }));
  assert.equal(scheduled, undefined);
  click("play");
  scheduled((now += 4001));
  assert.equal(scheduled, undefined);
  assert.equal(id("phase").value, "1610");
  click("play");
  click("mode-balance");
  assert.equal(scheduled, undefined);
});

test("proof, status and log changes track the MoonBit engine in two languages", (t) => {
  const { id, doc, click, result } = fixture(t);
  for (const lang of ["en", "zh-CN"]) {
    assert.equal(doc.documentElement.lang, lang);
    click("mode-balance");
    for (const floor of [400, 600, 1001]) {
      click("low-" + floor);
      click("use");
      const r = JSON.parse(balance(id("request").value));
      assert.equal(result(), floor === 400 ? "0 ms" : floor === 600 ? "+100 ms" : "4,004 ms");
      assert.equal(doc.querySelectorAll(".proof li").length, (r.conflict ?? r.earlier).length);
      assert.equal(doc.querySelectorAll("tbody tr").length, r.items?.length ?? 0);
    }
    click("mode-trace");
    for (const i of [0, 1, 2]) {
      click("fixture-" + i);
      click("use");
      const r = JSON.parse(trace(id("request").value));
      assert.equal(r.status, ["inconsistent", "shifted", "pass"][i]);
      assert.equal(result(), r.on_clock + " / " + r.total);
      assert.equal(doc.querySelectorAll(".different").length, i === 2 ? 0 : 1);
    }
    click("language");
  }
});

function waitForOutput(win, id) {
  const status = id("diagnostic");
  return new Promise((resolve, reject) => {
    const watcher = new win.MutationObserver(() => {
      if (id("run").disabled) return;
      watcher.disconnect();
      win.clearTimeout(timer);
      resolve(status.textContent);
    });
    const timer = win.setTimeout(() => {
      watcher.disconnect();
      reject(new Error("Editor did not return"));
    }, 5000);
    watcher.observe(status, { childList: true });
  });
}

test("workers return engine results without interpreting labels or retaining stale output", async (t) => {
  const { id, doc, win, input, click, workers } = fixture(t);
  id("custom").open = true;
  for (const [mode, engine] of Object.entries({ audit, balance, trace })) {
    click("mode-" + mode);
    click("use");
    const expected = JSON.parse(engine(id("request").value));
    const done = waitForOutput(win, id);
    click("run");
    assert.equal(await done, expected.status);
    assert.deepEqual(JSON.parse(id("response").value), expected);
    assert.equal(id("download").disabled, false);
    assert.equal(workers.size, 0);
  }
  click("mode-audit");
  click("use");
  const label = "<img id=unsafe src=x>";
  const data = structuredClone(inputs.river);
  data.item = data.pages[0].slots[0].select = label;
  input("request", JSON.stringify(data), "input");
  assert.equal(id("download").disabled, true);
  const done = waitForOutput(win, id);
  click("run");
  assert.equal(await done, "miss");
  assert.equal(JSON.parse(id("response").value).item, label);
  assert.equal(doc.querySelector("#unsafe"), null);
  click("run");
  assert.equal(workers.size, 1);
  input("request", "{}", "input");
  assert.equal(workers.size, 0);
  assert.equal(id("response").value, "");
  assert.equal(id("download").disabled, true);
  const invalid = waitForOutput(win, id);
  click("run");
  await invalid;
  assert.equal(JSON.parse(id("response").value).status, "invalid");
});

test("file import rejects invalid UTF-8, too many bytes and superseded reads", async (t) => {
  const { win, id, input } = fixture(t);
  const open = (file) => {
    Object.defineProperty(id("file"), "files", { configurable: true, value: [file] });
    id("file").dispatchEvent(new win.Event("change", { bubbles: true }));
  };
  open({ size: 3145732 });
  assert.match(id("diagnostic").textContent, /exceeds/);
  open({ size: 2, arrayBuffer: async () => new Uint8Array([0xc0, 0xaf]).buffer });
  await Promise.resolve();
  assert.match(id("diagnostic").textContent, /UTF-8/);
  let finish;
  open({
    size: 3,
    arrayBuffer: () =>
      new Promise((resolve) => {
        finish = resolve;
      }),
  });
  assert.equal(id("run").disabled, true);
  input("request", "newer", "input");
  finish(new TextEncoder().encode("old").buffer);
  await Promise.resolve();
  assert.equal(id("request").value, "newer");
  assert.equal(id("run").disabled, false);
  open({ size: 2, arrayBuffer: async () => new TextEncoder().encode("{}").buffer });
  await Promise.resolve();
  assert.equal(id("request").value, "{}");
});

test("no duplicate IDs or axe violations in a DOM without a layout engine", async (t) => {
  const { doc, win, id, click } = fixture(t, "en", true);
  win.eval(axe.source);
  id("custom").open = true;
  for (const lang of ["en", "zh-CN"]) {
    assert.equal(doc.documentElement.lang, lang);
    for (const mode of ["audit", "balance", "trace"]) {
      click("mode-" + mode);
      for (const d of doc.querySelectorAll("details")) d.open = true;
      const ids = [...doc.querySelectorAll("[id]")].map((n) => n.id);
      assert.equal(new Set(ids).size, ids.length);
      assert.ok(!doc.querySelector("input[tabindex='-1']"));
      const report = await win.axe.run(doc, { rules: { "color-contrast": { enabled: false } } });
      assert.deepEqual(
        [...report.violations].map(
          (v) =>
            v.id +
            " " +
            v.nodes
              .slice(0, 2)
              .map((n) => n.target)
              .join(", "),
        ),
        [],
      );
    }
    click("language");
  }
});
