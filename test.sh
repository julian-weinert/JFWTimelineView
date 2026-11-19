#!/bin/bash
# Runs the unit tests (Tests/) through Xcode's test runner. Pass -only-testing:JFWTimeLineViewTests/ClassName to narrow it.
set -euo pipefail
cd "$(dirname "$0")"
xcodebuild -project JFWTimeLineView.xcodeproj -scheme JFWTimeLineViewTests -destination 'platform=macOS' test "$@" 2>&1 \
  | grep -E "error:|Test Case .* failed|Executed [0-9]+ tests, with [0-9]+ failures \(0 unexpected\) in [0-9.]+ \([0-9.]+\) seconds$|TEST (SUCCEEDED|FAILED)" | tail -n +1
