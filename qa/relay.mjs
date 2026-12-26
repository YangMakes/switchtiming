import { parentPort } from "node:worker_threads";
globalThis.self = { postMessage: (value) => parentPort.postMessage(value) };
await import("../docs/worker.mjs");
parentPort.on("message", (data) => self.onmessage({ data }));
