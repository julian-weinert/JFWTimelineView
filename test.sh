#!/bin/bash
# Runs the unit tests (Tests/JFWTimelineViewTests) with SwiftPM. Extra arguments go to `swift test`,
# e.g. ./test.sh --filter TrackReorderTests
set -euo pipefail
cd "$(dirname "$0")"
swift test "$@" 2>&1 | grep -E "error:|warning:|Test Case .* failed|Executed [0-9]+ tests, with [0-9]+ failures \(0 unexpected\) in [0-9.]+ \([0-9.]+\) seconds$|Build complete|error" | tail -n +1
