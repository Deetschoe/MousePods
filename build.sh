#!/bin/bash
# build.sh — Build MousePods and package as a proper macOS .app bundle
# Usage: ./build.sh [--release|--debug]
set -e

MODE="${1:---release}"
CONFIG="release"
[[ "$MODE" == "--debug" ]] && CONFIG="debug"

echo "▶ Building MousePods ($CONFIG)..."
swift build -c $CONFIG 2>&1

BINARY=".build/$CONFIG/MousePods"
APP="MousePods.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

echo "▶ Assembling .app bundle..."
rm -rf "$APP"
mkdir -p "$MACOS" "$RESOURCES"

cp "$BINARY" "$MACOS/MousePods"
cp "Info.plist" "$CONTENTS/Info.plist"

echo "▶ Signing with Apple Developer certificate..."
codesign --sign "Apple Development: Thomas Stubblefield (5A5K3DYDMA)" --force --deep "$APP"

echo "▶ Installing to /Applications..."
cp -R "$APP" /Applications/MousePods.app

echo ""
echo "✅ Done. Launching from /Applications..."
pkill -f MousePods 2>/dev/null; sleep 0.3
open /Applications/MousePods.app
echo ""
echo "⚠️  One-time setup: grant Accessibility in"
echo "   System Settings → Privacy & Security → Accessibility"
