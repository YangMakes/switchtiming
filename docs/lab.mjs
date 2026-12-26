import { audit, balance, trace } from "./assets/engine.mjs";
import {
  language,
  html,
  header,
  tabs,
  locate,
  auditView,
  auditResult,
  balanceView,
  traceView,
} from "./view.mjs";

const source = "https://github.com/YangMakes/switchtiming";
const engines = { audit, balance, trace };
const fixtures = ["river", "panel", "narrow", "balance", "trace"];

async function load(name) {
  const response = await fetch(new URL("./assets/" + name + ".json", import.meta.url));
  if (!response.ok) throw new Error("Example unavailable");
  return [name, await response.json()];
}

// All editable reports use the engine in a separate, replaceable worker.
// The built-in experiments below call the same engine with small fixtures.
export function mount(doc, win, examples) {
  const el = (id) => doc.getElementById(id);
  const text = (id, value) => {
    el(id).textContent = value;
  };
  const put = (id, content) => {
    el(id).innerHTML = String(content);
  };
  let zh = /^zh/i.test(win.navigator.language);
  let kit = language(zh);
  const t = (a, b) => kit.t(a, b);
  let scenario = "river";
  let mode = "audit";
  let request = structuredClone(examples.river);
  let floor = 400;
  let recording = 0;
  let result, current, frameId, worker, timer;
  let sequence = 0;

  function builtIn() {
    if (mode === "audit") return request;
    if (mode === "balance") {
      const spec = structuredClone(examples.balance);
      for (const s of spec.slots) s.low = floor;
      return spec;
    }
    const spec = structuredClone(examples.trace);
    if (recording !== 0) spec.samples[2].select = "centre";
    if (recording === 1) for (const sample of spec.samples) sample.at += 3;
    return spec;
  }
  function run() {
    current = builtIn();
    result = JSON.parse(engines[mode](JSON.stringify(current)));
    if (result.status === "invalid") throw new Error(result.error);
  }
  function stop() {
    if (frameId !== undefined) win.cancelAnimationFrame(frameId);
    frameId = undefined;
    if (el("play")) text("play", t("▶ Preview", "▶ 预览轮换"));
  }
  function cursor() {
    const { phase, period, windows } = result;
    const w = windows[locate(windows, period, phase)];
    text("lit", kit.action(w.action));
    text("at", kit.ms(phase));
    el("marker").style.left = (100 * phase) / period + "%";
    const slider = el("phase");
    slider.value = String(phase);
    slider.setAttribute("aria-valuetext", kit.ms(phase) + ", " + kit.action(w.action));
    for (const tile of doc.querySelectorAll("[data-it]")) {
      const active = tile.dataset.it === (w.action.select ?? w.action.enter);
      if (tile.dataset.lit !== String(active)) tile.dataset.lit = String(active);
    }
  }
  function move(at) {
    request.phase = (at + result.period) % result.period;
    run();
    cursor();
    put("steps", auditResult(result, kit));
  }
  function play() {
    if (frameId !== undefined) {
      stop();
      return;
    }
    const start = win.performance.now();
    const initial = result.phase;
    const period = result.period;
    let last = -100;
    text("play", t("Ⅱ Pause", "Ⅱ 暂停"));
    const advance = (now) => {
      const dt = Math.max(0, Math.floor(now - start));
      if (dt >= period) {
        move(initial);
        stop();
        return;
      }
      if (dt - last >= 40) {
        move(initial + dt);
        last = dt;
      }
      frameId = win.requestAnimationFrame(advance);
    };
    frameId = win.requestAnimationFrame(advance);
  }
  function draw({ announce = true, retain = true } = {}) {
    const active = doc.activeElement?.id;
    const keep = retain && el("params")?.open;
    stop();
    run();
    put("intro", header(mode, kit));
    put("modes", tabs(mode, kit));
    if (mode === "audit") {
      put("work", auditView(request, result, scenario, kit));
      if (keep) el("params").open = true;
      cursor();
    } else if (mode === "balance") put("work", balanceView(current, result, kit));
    else put("work", traceView(current, result, recording, kit));
    if (active && el(active) && doc.activeElement !== el(active)) {
      el(active).focus({ preventScroll: true });
    }
    if (announce) {
      const parts = [...doc.querySelectorAll(".result h2, .result .big, .result > p:first-of-type")];
      text("notice", parts.map((p) => p.textContent.trim()).join(". "));
    }
  }
  function reset(nextScenario) {
    scenario = nextScenario;
    request = structuredClone(examples[scenario]);
    draw({ retain: false });
  }
  function localize() {
    kit = language(zh);
    doc.documentElement.lang = zh ? "zh-CN" : "en";
    doc.title = t("Switch Timing · Single-switch scanner", "Switch Timing · 单键扫描时序");
    const toggle = el("language");
    toggle.lang = zh ? "en" : "zh-CN";
    toggle.textContent = zh ? "English" : "中文";
    text("skip", t("Skip to the experiment", "跳到实验区"));
    text("advanced", t("Test your own JSON", "检查自己的 JSON"));
    text(
      "privacy",
      t(
        "Load a visible example or choose a UTF-8 file. Run the check again after editing. The input stays in this tab.",
        "可以载入当前示例，也可选择 UTF-8 文件。编辑后请重新检查。输入仅在此页面处理。",
      ),
    );
    text("mode-label", t("Operation", "检查方式"));
    text("use", t("Use visible example", "载入当前示例"));
    text("upload-label", t("Open JSON", "打开 JSON"));
    text("request-label", t("Request", "请求"));
    text("response-label", t("Report", "报告"));
    text("run", t("Run check", "运行检查"));
    text("download", t("Save report", "保存报告"));
    text("guide", t("Format guide ↗", "格式说明 ↗"));
    put(
      "foot",
      html`<span
          >${t(
            "Exact under the stated assumptions. Test the interface with the people who use it.",
            "结论只在给定假设下成立。请邀请实际使用者测试界面。",
          )}</span
        >
        <span
          ><a href="${source}/blob/main/docs/model.md" rel="noreferrer">MoonBit ↗</a> ·
          <a href="./LICENSE.txt">MIT</a> · <a href="./NOTICE.txt">${t("Credits", "许可说明")}</a></span
        >`,
    );
  }
  function onClick(event) {
    const b = event.target.closest("button");
    if (!b || b.disabled) return;
    const d = b.dataset;
    if (b.id === "play") return play();
    stop();
    if (b.id === "language") {
      zh = !zh;
      localize();
      draw({ announce: false });
    } else if (d.mode) {
      mode = d.mode;
      draw({ retain: false });
    } else if (d.it) {
      request.item = d.it;
      delete request.phase;
      draw();
    } else if (d.low) {
      floor = Number(d.low);
      draw();
    } else if (d.log !== undefined) {
      recording = Number(d.log);
      draw();
    } else if (b.id === "worst" && result.summary) move(result.summary.worst_phase);
    else if (b.id === "back") move(result.phase - 1);
    else if (b.id === "forward") move(result.phase + 1);
    else if (b.id === "restore") reset(scenario);
    else if (b.id === "widen") {
      request.pages[0].slots[0].ms++;
      delete request.phase;
      draw();
    }
  }
  el("modes").addEventListener("click", onClick);
  el("language").addEventListener("click", onClick);
  el("work").addEventListener("click", onClick);
  el("work").addEventListener("submit", (e) => {
    e.preventDefault();
    if (e.target.id !== "timing") return;
    stop();
    const timing = Object.fromEntries([...new win.FormData(e.target)].map(([k, v]) => [k, Number(v)]));
    if (timing.delay_min > timing.delay_max) {
      text("timing-error", t("Minimum delay exceeds maximum delay.", "最小延迟不能超过最大延迟。"));
      e.target.elements.delay_min.focus();
      return;
    }
    request.timing = timing;
    delete request.phase;
    draw();
  });
  el("work").addEventListener("input", (e) => {
    stop();
    if (e.target.id === "phase") move(e.target.valueAsNumber);
  });
  el("work").addEventListener("change", (e) => {
    const control = e.target;
    if (control.id === "scenario") reset(control.value);
    if (control.id === "deadline") {
      if (!control.reportValidity()) return;
      request.deadline = control.valueAsNumber;
      draw();
    }
  });
  doc.addEventListener("visibilitychange", () => {
    if (doc.hidden) stop();
  });
  doc.addEventListener("keydown", (event) => {
    if (event.key === "Escape") stop();
  });
  win.addEventListener("pagehide", stop);
  function cancel() {
    worker?.terminate();
    worker = undefined;
    win.clearTimeout(timer);
    el("run").disabled = false;
  }
  function dirty() {
    ++sequence;
    cancel();
    el("response").value = "";
    el("download").disabled = true;
    text("diagnostic", "");
    const guide = { audit: "cli", balance: "balancing", trace: "traces" }[el("kind").value];
    el("guide").href = source + "/blob/main/docs/" + guide + ".md";
  }
  function loadExample() {
    el("kind").value = mode;
    dirty();
    el("file").value = "";
    el("request").value = JSON.stringify(current, null, 2);
  }
  el("request").addEventListener("input", () => {
    el("file").value = "";
    dirty();
  });
  el("kind").addEventListener("change", dirty);
  el("use").addEventListener("click", loadExample);
  el("file").addEventListener("change", async () => {
    const file = el("file").files[0];
    if (!file) return;
    dirty();
    const serial = sequence;
    el("request").value = "";
    if (file.size > 3145731) {
      text("diagnostic", t("File exceeds the input limit.", "文件超过输入限制。"));
      return;
    }
    el("run").disabled = true;
    try {
      const data = await file.arrayBuffer();
      if (serial !== sequence) return;
      const raw = new TextDecoder("utf-8", { fatal: true }).decode(data);
      el("request").value = raw;
    } catch {
      if (serial === sequence) text("diagnostic", t("Choose a valid UTF-8 file.", "请选择有效的 UTF-8 文件。"));
    } finally {
      if (serial === sequence) el("run").disabled = false;
    }
  });
  function evaluate() {
    stop();
    dirty();
    const serial = sequence;
    const input = el("request").value;
    if (input.length > 1048576) {
      text("diagnostic", t("Request exceeds the input limit.", "内容超过输入限制。"));
      return;
    }
    el("run").disabled = true;
    text("diagnostic", t("Checking…", "检查中…"));
    const fail = () => {
      if (serial !== sequence) return;
      cancel();
      text(
        "diagnostic",
        t(
          "The check could not finish. Try a smaller input or use the CLI.",
          "检查未能完成。可缩小输入或使用命令行。",
        ),
      );
    };
    try {
      worker = new win.Worker(new URL("./worker.mjs", import.meta.url), { type: "module" });
      worker.onerror = fail;
      worker.onmessage = ({ data }) => {
        if (serial !== sequence) return;
        cancel();
        const report = JSON.parse(data);
        el("response").value = data.length > 500000 ? data : JSON.stringify(report, null, 2);
        el("download").disabled = false;
        text("diagnostic", report.error || report.status);
      };
      timer = win.setTimeout(fail, 15000);
      worker.postMessage({ input, mode: el("kind").value });
    } catch {
      fail();
    }
  }
  el("run").addEventListener("click", evaluate);
  el("download").addEventListener("click", () => {
    if (!el("response").value) return;
    const link = doc.createElement("a");
    link.href = win.URL.createObjectURL(
      new win.Blob([el("response").value, "\n"], { type: "application/json" }),
    );
    link.download = "switchtiming-" + el("kind").value + ".json";
    link.click();
    win.setTimeout(() => win.URL.revokeObjectURL(link.href), 2000);
  });

  localize();
  draw({ announce: false });
  loadExample();
}

if (typeof document !== "undefined") {
  Promise.all(fixtures.map(load))
    .then((entries) => mount(document, window, Object.fromEntries(entries)))
    .catch(() => {
      document.getElementById("work").textContent =
        "Cannot load examples. Run node tools/build.mjs and serve docs over HTTP. / 请先编译并使用 HTTP 访问本页面。";
    });
}
