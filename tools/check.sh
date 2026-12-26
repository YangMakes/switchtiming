#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
moon fmt --check
for backend in wasm-gc wasm js native
do
  printf '\nTesting %s\n' "$backend"
  moon check --frozen --deny-warn --target "$backend"
  moon build --frozen --deny-warn --target "$backend"
  moon test --frozen --deny-warn --target "$backend"
done
node tools/build.mjs
node --test tests/cli.test.mjs
