#!/usr/bin/env bash

# anything goes wrong, abort the whole process
set -euo pipefail

# create output dir if it doesn't already exist
mkdir -p dist

# compile our wasm binary
odin build src -target:js_wasm32 -o:size -out:dist/simple_animation.wasm

# if we got here, it's fine to copy the web files and Odin's JavaScript driver
cp ./web/index.html ./dist/
cp "$(odin root)/core/sys/wasm/js/odin.js" ./dist/
