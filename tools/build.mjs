import { execFileSync } from "node:child_process";
import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../", import.meta.url));
process.chdir(root);
execFileSync("moon", ["build", "--target", "js", "--release", "--strip", "--frozen", "--deny-warn"], { stdio: "inherit" });
const output = readFileSync("_build/js/release/build/jsapi/jsapi.js", "utf8");
if (!/export\s*\{[^}]*\btrace\b/.test(output) ||
    !/export\s*\{[^}]*\bbalance\b/.test(output) ||
    !/export\s*\{[^}]*\baudit\b/.test(output) || output.includes(root)) {
  throw new Error("Unexpected module export or absolute source path");
}
mkdirSync("docs/assets", { recursive: true });
writeFileSync("docs/assets/engine.mjs", output);
for (const name of ["river", "centre", "panel", "narrow", "balance", "trace"]) {
  copyFileSync(`examples/${name}.json`, `docs/assets/${name}.json`);
}
console.log("Switch Timing engine ready.");
