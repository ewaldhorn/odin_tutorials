#!/usr/bin/env bash

# anything goes wrong, abort the whole process
set -euo pipefail

./build.sh

# serve the build output locally, if we can.
if command -v http-server >/dev/null 2>&1; then
	http-server ./dist/ -p 9000 -c-1 -o
else
	echo "http-server not found, falling back to python3 http.server on http://localhost:9000"
	python3 -m http.server 9000 --directory ./dist
fi
