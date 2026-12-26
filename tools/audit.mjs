import { openSync, readSync, closeSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { resolve } from "node:path";

function readInput(name) {
  const fd = name === "-" ? 0 : openSync(name, "r");
  // A request fits in 1 Mi UTF-16 code units, at most three UTF-8 bytes each.
  const limit = 3 * 1024 * 1024 + 3;
  const chunks = [];
  let length = 0;
  try {
    for (;;) {
      const chunk = Buffer.allocUnsafe(65536);
      const n = readSync(fd, chunk, 0, chunk.length, null);
      if (!n) return Buffer.concat(chunks, length);
      length += n;
      if (length > limit) throw new Error("Request exceeds the input limit");
      chunks.push(chunk.subarray(0, n));
    }
  } finally {
    if (name !== "-") closeSync(fd);
  }
}

export async function check(input, mode = "audit") {
  if (!["audit", "balance", "trace"].includes(mode)) throw new Error("Unknown mode");
  const engine = await import("../docs/assets/engine.mjs");
  const json = engine[mode](input);
  const status = JSON.parse(json).status;
  return { json, code: status === "pass" ? 0 : status === "invalid" ? 2 : 1 };
}

if (process.argv[1] && pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  try {
    const args = process.argv.slice(2);
    const mode = ["--balance", "--trace"].includes(args[0]) ? args.shift().slice(2) : "audit";
    if (args.length !== 1 || args[0].startsWith("--")) {
      throw new Error("Usage: node tools/audit.mjs [--balance|--trace] <REQUEST.json|->");
    }
    const bytes = readInput(args[0]);
    const { json, code } = await check(new TextDecoder("utf-8", { fatal: true }).decode(bytes), mode);
    process.stdout.write(json + "\n");
    process.exitCode = code;
  } catch (error) {
    const message = error.code === "ERR_MODULE_NOT_FOUND"
      ? "Build the engine first with node tools/build.mjs"
      : error.message;
    process.stderr.write("Switch Timing: " + message + "\n");
    process.exitCode = 2;
  }
}
