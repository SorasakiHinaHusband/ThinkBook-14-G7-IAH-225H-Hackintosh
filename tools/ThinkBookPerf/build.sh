#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
APP="$DIR/ThinkBookPerf.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$DIR/Info.plist" "$APP/Contents/Info.plist"
swiftc -O "$DIR/main.swift" -o "$APP/Contents/MacOS/ThinkBookPerf" \
  -framework Cocoa -framework CoreGraphics -framework IOKit
codesign -f -s - "$APP" >/dev/null 2>&1 || true
echo "Built: $APP"
echo "Install with: sudo cp -R \"$APP\" /Applications/ThinkBookPerf.app && open /Applications/ThinkBookPerf.app"
