// UI text is escaped at the HTML boundary. Only templates created here
// can insert tags. Custom JSON reports are always written as plain text.
class Fragment {
  constructor(value) {
    this.value = value;
  }
  toString() {
    return this.value;
  }
}
const entities = { "&": "&amp;", "<": "&lt;", ">": "&gt;", "'": "&#39;", '"': "&quot;" };
function escape(value) {
  if (value instanceof Fragment) return value.value;
  if (Array.isArray(value)) return value.map(escape).join("");
  return String(value ?? "").replace(/[&<>'"]/g, (ch) => entities[ch]);
}
export function html(strings, ...args) {
  return new Fragment(args.reduce((acc, arg, i) => acc + escape(arg) + strings[i + 1], strings[0]));
}

export const modes = ["audit", "balance", "trace"];
export function language(zh) {
  const t = (en, cn) => (zh ? cn : en);
  const names = {
    left: t("Left", "左道"),
    centre: t("Centre", "中道"),
    right: t("Right", "右道"),
    tea: t("Tea", "茶"),
    water: t("Water", "水"),
    drinks: t("Drinks", "饮品"),
    rest: t("Rest", "休息"),
    next: t("Next", "下一页"),
    panel: t("Board", "主面板"),
    river: t("River", "河道"),
  };
  const name = (key) => (Object.hasOwn(names, key) ? names[key] : key);
  const action = (a) => (a.select !== undefined ? name(a.select) : name(a.enter) + " ↗");
  const num = new Intl.NumberFormat(zh ? "zh-CN" : "en", { maximumFractionDigits: 2 });
  const ms = (n) => num.format(n) + " ms";
  return { t, name, action, ms, num: (n) => num.format(n) };
}

export function percent(n, d) {
  if (n === d) return "100%";
  if (n === 0) return "0%";
  if (n * 1000 < d) return "<0.1%";
  if (n * 1000 > d * 999) return ">99.9%";
  return Number(((100 * n) / d).toFixed(1)) + "%";
}

export function locate(windows, period, at) {
  return windows.findIndex((w) => (at - w.start + period) % period < w.width);
}

// The graphical ruler and the exact text use the engine's same piecewise
// envelope. No approximate resampling for narrow gaps or discontinuities.
export function valueAt(report, at) {
  const span = report.spans.find((s) => s.start <= at && at < s.stop);
  return span ? span.value - (span.falling ? at - span.start : 0) : null;
}

export function header(mode, { t }) {
  const entries = [
    [
      t("Can one press arrive in time?", "按一次，来得及吗？"),
      t(
        "Focus moves by itself. Pick an action, then move the starting time to see when a press can safely reach it.",
        "高亮会自动轮换。选一个目标，再拖动起点，看看按键最迟何时能安全到达。",
      ),
    ],
    [
      t("Share four seconds across three lanes", "三条航道，怎么分配四秒？"),
      t(
        "Give the sides more time without changing the order. See how a minimum dwell affects every deadline.",
        "保持轮换顺序和总时长，试试每次高亮至少停多久，才能让三个目标都准时。",
      ),
    ],
    [
      t("Does the highlight follow the clock?", "高亮和时钟对得上吗？"),
      t(
        "Compare a short recording with its declared cycle. Check whether a single shift explains every difference.",
        "将实际记录和预定节奏逐条对照，检查能否用同一个时间偏移解释所有差异。",
      ),
    ],
  ];
  const [title, intro] = entries[modes.indexOf(mode)];
  return html`<h1>${title}</h1>
    <p>${intro}</p>`;
}

export function tabs(mode, { t }) {
  const labels = [t("Check timing", "检查时限"), t("Balance dwell", "分配时长"), t("Check a log", "核对记录")];
  return modes
    .map(
      (key, i) =>
        html`<button
          id="mode-${key}"
          data-mode="${key}"
          type="button"
          aria-pressed="${key === mode}"
          aria-controls="work"
        >
          <small aria-hidden="true">0${i + 1}</small> ${labels[i]}
        </button>`,
    )
    .join("");
}

const river = html`<svg class="boat" viewBox="0 0 104 60" aria-hidden="true">
  <path
    d="M8 47q10-4 20 0t20 0t20 0t20 0t10 1M20 55q9-4 18 0m18 0q9-4 20 0"
    fill="none"
    stroke="currentColor"
    stroke-linecap="round"
    stroke-width="2"
    opacity=".46"
  />
  <path fill="currentColor" d="M24 33 51 8l25 25Z" opacity=".65" />
  <path fill="currentColor" d="m51 8-4 25h29Z" opacity=".5" />
  <path fill="currentColor" d="m12 26 43 9 37-12-20 20H32Z" />
  <path fill="var(--tile)" opacity=".37" d="m12 26 43 9-23 8Z" />
  <circle fill="currentColor" cx="78" cy="11" r="5" />
</svg>`;

const cup = html`<svg class="boat" viewBox="0 0 104 60" aria-hidden="true">
  <path d="M28 20h45v13a19 19 0 0 1-19 17h-7a19 19 0 0 1-19-17Z" fill="currentColor" />
  <path
    d="M73 24h6a8 8 0 0 1 0 16h-9M23 53h56"
    stroke="currentColor"
    stroke-width="4"
    fill="none"
    stroke-linecap="round"
  />
  <path
    d="M41 13c3-4-3-5 1-10m9 10c3-4-4-6 0-11m9 11c3-4-3-5 1-9"
    stroke="currentColor"
    stroke-width="2.3"
    stroke-linecap="round"
    fill="none"
    opacity=".7"
  />
</svg>`;

const pause = html`<svg class="boat" viewBox="0 0 104 60" aria-hidden="true">
  <path d="M37 14h10v32H37zm20 0h10v32H57z" fill="currentColor" />
</svg>`;
const next = html`<svg class="boat" viewBox="0 0 104 60" aria-hidden="true">
  <path
    d="M30 30h44M56 11l19 19-19 19"
    fill="none"
    stroke="currentColor"
    stroke-width="6"
    stroke-linejoin="round"
  />
</svg>`;

export function cardStrip(req, r, { t, name, action }) {
  const isRiver = req.page === "river";
  const lanes = isRiver ? ["left", "centre", "right"] : r.windows.map((w) => w.action.enter ?? w.action.select);
  const focused = r.windows[locate(r.windows, r.period, r.phase)]?.action;
  const selected = isRiver ? req.item : "drinks";
  return html`<div
    class="tiles"
    role="group"
    aria-label="${isRiver ? t("Target lane", "目标航道") : t("First page", "第一页")}"
  >
    ${lanes.map((key, i) => {
      const label = isRiver ? name(key) : action(r.windows[i].action);
      const inside = html`<span class="lights" aria-hidden="true"></span>
        ${isRiver ? river : [cup, pause, next][i]}
        <span class="tile-name">${label}</span>
        <small>${key === selected ? t("Target", "目标") : " "}</small>`;
      const lit = key === (focused?.enter ?? focused?.select);
      return isRiver
        ? html`<button
            id="target-${key}"
            data-it="${key}"
            class="tile"
            type="button"
            aria-pressed="${key === selected}"
            data-lit="${lit}"
          >
            ${inside}
          </button>`
        : html`<div data-it="${key}" class="tile ${key === selected ? "marked" : ""}" data-lit="${lit}">
            ${inside}
          </div>`;
    })}
  </div>`;
}

function timeline(req, r, { t, action, ms }) {
  const period = r.period;
  const greatest = Math.max(1, r.summary?.worst ?? 0, req.deadline);
  const pos = (x) => ((x / period) * 1000).toFixed(4);
  const ordinate = (y) => (108 - (y / greatest) * 98).toFixed(3);
  const y = ordinate(req.deadline);
  const label = t(
    "Time to selection by start. Stripes indicate late starts.",
    "横轴为起点，曲线表示选中所需时间，斜纹表示超时起点。",
  );
  const segs = r.spans.map((s) => {
    const end = s.falling ? s.value - (s.stop - s.start - 1) : s.value;
    return (
      "M" +
      pos(s.start) +
      " " +
      ordinate(s.value) +
      "L" +
      pos(s.stop - 1) +
      " " +
      ordinate(end) +
      "H" +
      pos(s.stop)
    );
  });
  return html`<div class="plot">
      <div class="rail" aria-hidden="true">
        ${r.windows.map(
          (w) => html`<span style="width:${(100 * w.width) / period}%">${action(w.action)}</span>`,
        )}
      </div>
      <svg class="curve" viewBox="0 0 1000 118" preserveAspectRatio="none" role="img" aria-label="${label}">
        <defs>
          <pattern
            id="stripe"
            width="14"
            height="14"
            patternUnits="userSpaceOnUse"
            patternTransform="rotate(30)"
          >
            <path d="M1 0V14" stroke="#ffc7a8" opacity=".30" stroke-width="3" />
          </pattern>
        </defs>
        <path d="M0 10H1000M0 59H1000M0 108H1000" class="grid" />
        ${r.windows.slice(1).map((w) => html`<path class="divider" d="M${pos(w.start)} 0V118" />`)}
        ${r.misses.map(
          (m) =>
            html`<rect
              x="${pos(m.start)}"
              y="0"
              width="${pos(m.stop - m.start)}"
              height="118"
              fill="url(#stripe)"
            />`,
        )}
        <path class="deadline" d="M0 ${y} H1000" />
        <path class="line" d="${segs.join("")}" />
      </svg>
      <div class="marker" id="marker" style="left:${(100 * r.phase) / period}%"></div>
      <input
        id="phase"
        aria-label="${t("Request start in milliseconds", "请求起点，单位毫秒")}"
        type="range"
        min="0"
        max="${period - 1}"
        step="1"
        value="${r.phase}"
        aria-valuetext="${ms(r.phase)}"
      />
    </div>
    <div class="axis" aria-hidden="true">
      <span>0</span><span>${ms(period / 2)}</span><span>${ms(period)}</span>
    </div>`;
}

function statistic(label, val) {
  return html`<div>
    <dt>${label}</dt>
    <dd>${val}</dd>
  </div>`;
}

export function auditResult(r, kit) {
  const { t, action, name, ms } = kit;
  if (!r.route) {
    const barrier = r.barriers[0];
    return html`<h3>${t("No safe route", "没有可保证的路径")}</h3>
      <p>
        ${barrier
          ? t(
              `The ${action(barrier.window.action)} window on ${name(barrier.page)} needs ${ms(barrier.window.shortfall)} more to fit a safe press.`,
              `${name(barrier.page)}的“${action(barrier.window.action)}”窗口还差 ${ms(barrier.window.shortfall)}，才有一次可安全按键的机会。`,
            )
          : t("The target is on an unreachable page.", "当前页面无法到达目标。")}
      </p>`;
  }
  const late = r.route.latest - r.deadline;
  const conclusion =
    late > 0
      ? t(`Late by ${ms(late)}`, `晚 ${ms(late)}`)
      : late === 0
        ? t("Exactly on time", "刚好准时")
        : t(`${ms(-late)} to spare`, `提前 ${ms(-late)}`);
  return html`<div class="between">
      <h3>${t("From this start", "从这个起点出发")}</h3>
      <strong class="flag ${late > 0 ? "late" : ""}">${conclusion}</strong>
    </div>
    <ol class="route">
      ${r.route.steps.map(
        (step, i) =>
          html`<li>
            <span>${action(step.action)}</span>
            <span>${t("Wait", "等待")} <b>${ms(step.wait)}</b> ${t("then press", "再按键")}</span
            ><span>${t("By", "最迟到达")} <b>${ms(r.route.hits[i].at)}</b></span>
          </li>`,
      )}
    </ol>
    <p class="fine">
      ${t(
        "Waits are relative to the last page change. Arrival times count from the request, using the maximum input delay.",
        "首次从请求开始等待，之后从上次换页开始等待。到达时间均从请求算起，按最大输入延迟计算。",
      )}
    </p>`;
}

export function auditView(req, r, scenario, kit) {
  const { t, ms, num, name } = kit;
  const count = percent(r.on_time, r.period);
  const misses = r.misses
    .map((m) => t(`${num(m.start)}–${num(m.stop - 1)} ms`, `${num(m.start)} 至 ${num(m.stop - 1)} ms`))
    .join(t(", ", "、"));
  const title =
    req.page === "river" ? t("Pick your target", "选择目标航道") : t("Select tea via Drinks", "从饮品页选择茶");
  const status =
    r.status === "pass"
      ? t("All starts pass", "全程准时")
      : r.status === "miss"
        ? t("Late starts", "部分超时")
        : t("Blocked", "窗口过短");
  return html`<div class="workspace">
      <div class="screen">
        <div class="between">
          <h2>${title}</h2>
          <button id="play" class="light" type="button">${t("▶ Preview", "▶ 预览轮换")}</button>
        </div>
        ${cardStrip(req, r, kit)}
        <div class="readout">
          <span><i></i>${t("Lit now", "当前高亮")} <b id="lit"></b></span>
          <span>${t("Start", "起点")} <strong id="at">${ms(r.phase)}</strong></span>
        </div>
        ${timeline(req, r, kit)}
        <div class="key">
          <span class="mint">${t("Selection time", "选中用时")}</span>
          <span class="dash">${t("Deadline", "时限")} ${ms(req.deadline)}</span>
          <span class="hatch">${t("Late starts", "超时起点")}</span>
        </div>
        <div class="nudge">
          <button id="back" type="button">−1 ms</button><button id="forward" type="button">+1 ms</button>
          <button id="worst" type="button" ${r.summary ? "" : "disabled"}>
            ${t("Jump to worst", "跳到最慢起点")}
          </button>
        </div>
      </div>
      <section class="result pad">
        <div class="between">
          <h2>${t("On-time starts", "准时起点占比")}</h2>
          <span class="flag ${r.status === "pass" ? "" : "late"}">${status}</span>
        </div>
        <div class="big">${count}</div>
        <div class="meter" aria-hidden="true"><i style="width:${(100 * r.on_time) / r.period}%"></i></div>
        <p>
          ${t(
            `${num(r.on_time)} of ${num(r.period)} start times can reach ${name(req.item)} within ${ms(req.deadline)}.`,
            `每轮 ${num(r.period)} 个毫秒起点中，有 ${num(r.on_time)} 个能保证在 ${ms(req.deadline)} 内选中${name(req.item)}。`,
          )}
        </p>
        <dl class="stats">
          ${statistic(t("Best", "最快"), r.summary ? ms(r.summary.best) : "—")}
          ${statistic(t("Median", "中位数"), r.summary ? ms(r.summary.median) : "—")}
          ${statistic(t("95th percentile", "第 95 百分位"), r.summary ? ms(r.summary.p95) : "—")}
          ${statistic(t("Worst", "最慢"), r.summary ? ms(r.summary.worst) : "—")}
        </dl>
        <label class="field"
          >${t("Example", "示例")}<select id="scenario">
            ${["river", "panel", "narrow"].map(
              (s, i) =>
                html`<option value="${s}" ${s === scenario ? "selected" : ""}>
                  ${[
                    t("River lanes", "游戏选道"),
                    t("Two-page menu", "两层菜单"),
                    t("Short window", "过短的窗口"),
                  ][i]}
                </option>`,
            )}
          </select></label
        >
        <label class="field"
          >${t("Deadline (ms)", "时限（毫秒）")}<input
            id="deadline"
            type="number"
            min="0"
            max="30000"
            value="${req.deadline}"
            required
        /></label>
        ${scenario === "narrow"
          ? html`<button type="button" id="widen">${t("Add 1 ms of dwell", "给窗口增加 1 毫秒")}</button>`
          : ""}
      </section>
    </div>
    <section class="panel" id="steps">${auditResult(r, kit)}</section>
    <details class="sub" id="params">
      <summary>${t("Timing assumptions and full late intervals", "时间假设与全部超时区间")}</summary>
      <div class="inner">
        <p>
          ${t("Late start times, both endpoints included", "超时起点，包含两端")} · ${misses || t("None", "无")}
        </p>
        <p>
          ${t(
            "All input latencies in the specified range must land on the same action, clear of both margins. Values below are illustrative milliseconds.",
            "指定范围内的每一种输入延迟，都要让按键落在同一选项上，并留出首尾余量。下列数值为示例，单位毫秒。",
          )}
        </p>
        <form id="timing">
          <div class="edits">
            ${["first", "repeat", "delay_min", "delay_max", "settle", "reserve"].map(
              (key, i) =>
                html`<label>
                  ${[
                    t("First wait", "首次等待"),
                    t("After page change", "换页后等待"),
                    t("Min delay", "最小延迟"),
                    t("Max delay", "最大延迟"),
                    t("Start margin", "开始余量"),
                    t("End margin", "结束余量"),
                  ][i]}
                  <input type="number" name="${key}" required min="0" max="30000" value="${req.timing[key]}" />
                </label>`,
            )}
          </div>
          <div class="toolbar">
            <button class="primary" type="submit" id="apply">${t("Apply times", "应用参数")}</button>
            <button type="button" id="restore">${t("Reset example", "重置示例")}</button>
          </div>
          <p role="alert" id="timing-error"></p>
        </form>
      </div>
    </details>`;
}

function bars(spec, durations, kit) {
  const { name, ms } = kit;
  const period = durations.reduce((a, b) => a + b, 0);
  return html`<div class="bars">
    ${durations.map(
      (d, i) =>
        html`<div class="block tone-${i}" style="width:${(d / period) * 100}%">
          <strong>${name(spec.slots[i].item)}</strong><span>${ms(d)}</span>
        </div>`,
    )}
  </div>`;
}

function compare(r, kit) {
  const { t, name, ms } = kit;
  return html`<section class="panel">
    <div class="between">
      <h3>${t("Worst time by lane", "各航道最慢用时")}</h3>
      <span class="flag">${t("Same 4 s rotation", "同为 4 秒一轮")}</span>
    </div>
    <table>
      <thead>
        <tr>
          <th>${t("Lane", "航道")}</th>
          <th>${t("Before", "原来")}</th>
          <th>${t("After", "调整后")}</th>
          <th>${t("Deadline", "时限")}</th>
        </tr>
      </thead>
      <tbody>
        ${r.items.map(
          (row) =>
            html`<tr>
              <th scope="row">${name(row.item)}</th>
              <td>${ms(row.before.worst)}</td>
              <td class="${row.after.worst > row.deadline ? "warn" : ""}">
                <strong>${ms(row.after.worst)}</strong>
              </td>
              <td>${ms(row.deadline)}</td>
            </tr>`,
        )}
      </tbody>
    </table>
    <p class="fine">
      ${t(
        "The centre appears twice per rotation. It gives up some spare time to keep the edges closer to their deadlines. Shorter dwells can be harder to follow.",
        "中道每轮出现两次。缩短中道高亮，能给两侧更多时间，也可能让中道更难跟上。",
      )}
    </p>
  </section>`;
}

export function balanceView(spec, r, kit) {
  const { t, ms, num } = kit;
  const impossible = r.status === "impossible";
  const floor = spec.slots[0].low;
  const proof = impossible ? r.conflict : r.earlier;
  const sum = proof.reduce((n, e) => n + e.bound, 0);
  const label = impossible
    ? t("Minimum required time", "合计至少需要")
    : r.max_lateness > 0
      ? t("Unavoidable overrun", "最少仍会晚")
      : t("Every lane on time", "所有航道都准时");
  return html`<div class="workspace">
      <section class="screen allocation">
        <div class="between">
          <h2>${t("One lap", "一轮高亮")}</h2>
          <span class="mono">4,000 ms</span>
        </div>
        <h3>${t("Original", "原分配")}</h3>
        ${bars(
          spec,
          spec.slots.map((s) => s.ms),
          kit,
        )}
        <h3>${t("Best fit", "最优分配")}</h3>
        ${impossible
          ? html`<div class="no-fit">
              ${t(`Four stops need at least ${ms(4 * floor)}.`, `四次高亮至少需要 ${ms(4 * floor)}。`)}
            </div>`
          : bars(spec, r.durations, kit)}
        <p>
          ${t(
            "Left and right each have a 3,040 ms deadline. The centre has 2,040 ms. No stop can take more than 2,000 ms.",
            "左右两道时限各为 3,040 毫秒，中道为 2,040 毫秒。每次高亮最多 2,000 毫秒。",
          )}
        </p>
      </section>
      <section class="pad result">
        <h2>${label}</h2>
        <div class="big compact">
          ${impossible ? num(4 * floor) : (r.max_lateness > 0 ? "+" : "") + num(r.max_lateness)}
          <small>ms</small>
        </div>
        <p>
          ${impossible
            ? t(
                "Four stops cannot fit. Reduce the minimum dwell to keep a four-second rotation.",
                "四秒内排不下四次高亮。缩短最小停留时长后再试。",
              )
            : t(
                `The largest change to any stop is ${ms(r.peak_change)}. A smaller change cannot achieve the same worst overrun.`,
                `单次停留最多调整 ${ms(r.peak_change)}。改动再小就达不到这个结果。`,
              )}
        </p>
        <h3>${t("Minimum dwell", "每次最短停留")}</h3>
        <div class="choices">
          ${[400, 600, 1001].map(
            (n) =>
              html`<button type="button" id="low-${n}" data-low="${n}" aria-pressed="${n === floor}">
                ${ms(n)}
              </button>`,
          )}
        </div>
        <p class="fine">
          ${t(
            "Initial wait 200 ms. Delay 40–140 ms. Both margins 50 ms. These examples use fixed assumptions.",
            "首次等待 200 毫秒，输入延迟 40 至 140 毫秒，首尾各留 50 毫秒。这里单独使用这组假设。",
          )}
        </p>
      </section>
    </div>
    ${impossible ? "" : compare(r, kit)}
    <details class="sub">
      <summary>
        ${impossible
          ? t("Why it cannot fit", "为什么放不下")
          : t("Why one millisecond better is impossible", "为什么不能再快一毫秒")}
      </summary>
      <div class="inner">
        <p>
          ${t(
            "Each row bounds the difference between two stop boundaries. Following the chain back to its start makes the left sides cancel. Their upper bounds add to a negative number, so the tighter requirement is impossible.",
            "每条约束都限制两个边界的时间差。沿着这些约束回到起点，左边的时间差相加恰好等于零，右边的上限却是负数，所以这些要求不能同时满足。",
          )}
        </p>
        <ol class="proof">
          ${proof.map((e) => html`<li><code>x[${e.to}] − x[${e.from}] ≤ ${e.bound}</code></li>`)}
        </ol>
        <p><b>${t("Sum", "合计")} · 0 ≤ ${sum}</b></p>
        <a href="https://github.com/YangMakes/switchtiming/blob/main/docs/balancing.md" rel="noreferrer"
          >${t("Read the derivation", "查看推导")} ↗</a
        >
      </div>
    </details>`;
}

export function traceView(req, r, kind, kit) {
  const { t, name, action, ms } = kit;
  const labels = [t("One wrong frame", "一帧选错"), t("Clock delayed", "时钟偏移"), t("Corrected", "修正后")];
  const reason =
    r.status === "pass"
      ? t("All recorded choices agree at their stated times.", "在原始时间轴上，每条样本的高亮都与预期相同。")
      : r.status === "shifted"
        ? t(
            `Moving every sample by ${ms(r.shift)} explains the whole log. The original clock still fails.`,
            `将所有样本的时刻加上 ${ms(r.shift)} 后就能对齐。原始时间轴仍有不符。`,
          )
        : t("No single timing offset explains every sample.", "没有一个固定偏移能让全部样本吻合。");
  const diff = r.first_mismatch;
  return html`<div class="workspace">
      <section class="screen recording">
        <div class="between">
          <h2>${t("Recorded focus", "记录的高亮选项")}</h2>
          <span class="mono">4,000 ms</span>
        </div>
        <div class="log">
          ${req.samples.map(
            (s, i) =>
              html`<div class="record ${diff?.index === i ? "different" : ""}">
                <span class="mono">${ms(s.at)}</span><strong>${name(s.select)}</strong>
                <span>${diff?.index === i ? t("First mismatch", "首次不符") : ""}</span>
              </div>`,
          )}
        </div>
        <p>
          ${t(
            "The declared highlight visits left, centre, right, centre. Each lasts exactly one second.",
            "计划中的高亮顺序为左、中、右、中，每次恰好停留一秒。",
          )}
        </p>
      </section>
      <section class="result pad">
        <h2>${t("Matches on the original clock", "原时间轴吻合数")}</h2>
        <div class="big">${r.on_clock} <small>/ ${r.total}</small></div>
        <p>${reason}</p>
        <p>
          ${diff
            ? t(
                `At ${ms(diff.at)} we expected ${action(diff.expected)} and observed ${action(diff.observed)}.`,
                `在 ${ms(diff.at)} 时，应为${action(diff.expected)}，实际为${action(diff.observed)}。`,
              )
            : ""}
        </p>
        <div class="choices stack">
          ${labels.map(
            (label, i) =>
              html`<button type="button" id="fixture-${i}" data-log="${i}" aria-pressed="${kind === i}">
                ${label}
              </button>`,
          )}
        </div>
      </section>
    </div>
    <section class="panel">
      <h3>${t("A game regression, measured twice", "实际游戏的两次复测")}</h3>
      <p>
        ${t(
          "On the same simulated trip at 60 frames per second, Reedpost 0.1.0 missed 16 of 1,440 focus samples. After the clock fix all 1,440 matched. The seven samples above are a small teaching example.",
          "以每秒 60 帧模拟同一段航程，《苇舟邮局》0.1.0 的 1,440 次采样中有 16 次不符。修复后 1,440 次全部吻合。上方七条样本为简化示例。",
        )}
      </p>
      <a href="https://github.com/YangMakes/switchtiming/blob/main/docs/traces.md" rel="noreferrer"
        >${t("Reproduce the test", "复现这次检查")} ↗</a
      >
    </section>`;
}
