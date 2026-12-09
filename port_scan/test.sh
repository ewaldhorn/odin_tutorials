#!/usr/bin/env bash

# Abort if any test fails or reports memory leaks or bad frees.
set -euo pipefail

# Odin has built-in test support, and we enable ODIN_TEST_FAIL_ON_BAD_MEMORY because we want
# any bad memory management detected to count as a failure. Examples are unfreed or incorrectly
# freed memory.
odin test src -vet -define:ODIN_TEST_FAIL_ON_BAD_MEMORY=true "$@"
