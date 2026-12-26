// Optional integration test. The trusted game module runs locally in Node.
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { trace } from "../docs/assets/engine.mjs";

if (process.argv.length !== 3) {
  process.stderr.write("Usage: node tools/reedpost.mjs <trusted Reedpost directory>\n");
  process.exitCode = 2;
} else {
  const source = pathToFileURL(resolve(process.argv[2], "docs/core/voyage.js"));
  const { Voyage } = await import(source.href);
  const { page, pages } = JSON.parse(readFileSync(new URL("../examples/river.json", import.meta.url)));
  const names = ["left", "centre", "right"];
  const v = new Voyage(0, 2);
  const samples = [];
  for (let frame = 0; frame < 24 * 60; frame++) {
    if (v.finished || names[v.nextLane] === undefined) throw new Error("Unexpected voyage state");
    samples.push({ at: Math.floor(frame * 1000 / 60), select: names[v.nextLane] });
    v.step(1 / 60);
  }
  const report = trace(JSON.stringify({ version: 1, page, pages, samples }));
  const status = JSON.parse(report).status;
  process.stdout.write(report + "\n");
  process.exitCode = status === "pass" ? 0 : status === "invalid" ? 2 : 1;
}
