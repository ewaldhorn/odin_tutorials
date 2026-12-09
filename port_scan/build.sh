#!/usr/bin/env bash

# Abort the build if any command fails or an unset variable is read.
set -euo pipefail

# Create the output directory if it does not already exist.
mkdir -p dist

# Compile the native binary with static vet checks enabled.
odin build src -vet -o:speed -out:dist/port_scan
