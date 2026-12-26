import { execFileSync } from "node:child_process";
import { copyFileSync, mkdirSync, readFileSync, writeFileSync, realpathSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { homedir } from "node:os";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../", import.meta.url));
process.chdir(root);
execFileSync("moon", ["build", "--target", "js", "--release", "--strip", "--frozen", "--deny-warn"], {
  stdio: "inherit",
});
const output = readFileSync("_build/js/release/build/jsapi/jsapi.js", "utf8");
if (
  !/export\s*\{[^}]*\btrace\b/.test(output) ||
  !/export\s*\{[^}]*\bbalance\b/.test(output) ||
  !/export\s*\{[^}]*\baudit\b/.test(output) ||
  output.includes(root)
) {
  throw new Error("Unexpected module export or absolute source path");
}
const tools = JSON.parse(execFileSync("moon", ["version", "--all", "--json"], { encoding: "utf8" }));
const compiler = tools.items.find((tool) => tool.name === "moonc");
if (!compiler?.path) throw new Error("Cannot find the standard library");
// moon can abbreviate the home directory even in its JSON output.
const binary = /^~[\\/]/.test(compiler.path) ? join(homedir(), compiler.path.slice(2)) : compiler.path;
const core = resolve(dirname(realpathSync(binary)), "../lib/core");
const notice = [
  "The compiled module includes parts of the MoonBit standard library.",
  "https://github.com/moonbitlang/core",
  compiler.version,
  "",
  readFileSync(resolve(core, "LICENSE"), "utf8"),
  readFileSync(resolve(core, "NOTICE"), "utf8"),
].join("\n");
mkdirSync("docs/assets", { recursive: true });
writeFileSync("docs/assets/engine.mjs", output);
for (const name of ["river", "centre", "panel", "narrow", "balance", "trace"]) {
  copyFileSync(`examples/${name}.json`, `docs/assets/${name}.json`);
}
copyFileSync("LICENSE", "docs/LICENSE.txt");
writeFileSync("docs/NOTICE.txt", notice);
console.log("Switch Timing engine ready.");
