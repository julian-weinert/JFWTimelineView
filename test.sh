#!/bin/bash
# Runs the unit tests (Tests/JFWTimelineViewTests) through Xcode's test runner. Extra arguments go to xcodebuild,
# e.g. ./test.sh -only-testing:JFWTimelineViewTests/TrackReorderTests
set -euo pipefail
cd "$(dirname "$0")"
xcodebuild -project JFWTimelineView.xcodeproj -scheme JFWTimelineViewTests -destination 'platform=macOS' test "$@" 2>&1 \
  | grep -E "error:|warning:|Test Case .* failed|Executed [0-9]+ tests, with [0-9]+ failures \(0 unexpected\) in [0-9.]+ \([0-9.]+\) seconds$|TEST (SUCCEEDED|FAILED)" | tail -n +1
