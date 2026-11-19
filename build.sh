#!/bin/bash
# Builds the demo app into build/JFWTimeLineDemo.app (no Xcode project needed).
set -euo pipefail
cd "$(dirname "$0")"

APP="build/JFWTimeLineDemo.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

clang -fobjc-arc -fmodules -std=gnu11 -O1 -g -Wall -Wextra -Wno-unused-parameter \
  -mmacosx-version-min=12.0 \
  -fmodules-cache-path="${TMPDIR:-/tmp}/jfw-modcache" -ISource -IDemo \
  Source/*.m Demo/*.m \
  -framework Cocoa -framework QuartzCore \
  -o "$APP/Contents/MacOS/JFWTimeLineDemo"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>JFWTimeLineDemo</string>
  <key>CFBundleIdentifier</key><string>me.weinert.JFWTimeLineDemo</string>
  <key>CFBundleName</key><string>JFWTimeLineDemo</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
EOF

echo "Built $APP"
echo "Run with: open $APP"
