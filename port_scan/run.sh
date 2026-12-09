#!/usr/bin/env bash

# Abort if the build or executable fails.
set -euo pipefail

./build.sh

# Forward all script arguments to the compiled scanner binary.
./dist/port_scan "$@"
