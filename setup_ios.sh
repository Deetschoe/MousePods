#!/bin/bash
# setup_ios.sh — Generates the MousePodsStreamer Xcode project using XcodeGen
# Run this once, then open MousePodsStreamer.xcodeproj in Xcode and build to iPhone.
set -e

echo "▶ Checking for XcodeGen..."
if ! command -v xcodegen &> /dev/null; then
    echo "  XcodeGen not found. Installing via Homebrew..."
    if ! command -v brew &> /dev/null; then
        echo "ERROR: Homebrew not installed. Install from https://brew.sh then re-run."
        exit 1
    fi
    brew install xcodegen
fi

echo "▶ Generating Xcode project..."
cd "$(dirname "$0")/MousePodsStreamer"
xcodegen generate

echo ""
echo "✅ Done. Next steps:"
echo "   1. open MousePodsStreamer/MousePodsStreamer.xcodeproj"
echo "   2. In Xcode: select your iPhone as target device"
echo "   3. Set your Development Team (Signing & Capabilities)"
echo "   4. Build & run (⌘R)"
echo ""
echo "   Then on iPhone:"
echo "   - Put in AirPods Pro"
echo "   - Launch MousePodsStreamer"
echo "   - Enter your Mac's IP (shown in MousePods menu bar on Mac)"
echo "   - Tap 'Start Streaming'"
