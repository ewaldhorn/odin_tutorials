#!/usr/bin/env bash

# anything goes wrong, abort the whole process
set -euo pipefail

# create output dir if it doesn't already exist
mkdir -p dist

# compile our wasm binary
odin build src -target:js_wasm32 -o:size -out:dist/simple_car.wasm

# if we got here, it's fine to copy the index.html and Odin's JavaScript driver files
cp ./html/index.html ./dist/
cp "$(odin root)/core/sys/wasm/js/odin.js" ./dist/

# use http-server to serve a demo
http-server ./dist/ -p 9000 -c-1 -o
