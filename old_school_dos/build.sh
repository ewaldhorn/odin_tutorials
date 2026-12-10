#!/usr/bin/env bash

set -euo pipefail

mkdir -p dist

odin build src -target:js_wasm32 -o:size -out:dist/basic_wasm.wasm

cp ./web/index.html ./dist/
cp "$(odin root)/core/sys/wasm/js/odin.js" ./dist/