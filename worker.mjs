import { audit, balance, trace } from "./assets/engine.mjs";

self.onmessage = ({ data }) => {
  const { mode, input } = data;
  if (typeof input !== "string" || !["audit", "balance", "trace"].includes(mode)) return;
  const engine = { audit, balance, trace }[mode];
  self.postMessage(engine(input));
};
