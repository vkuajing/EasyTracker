#!/bin/bash
set -eu
sdk="${SDKROOT:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk}"
if [ ! -d "$sdk" ]; then sdk="$(xcrun --sdk macosx --show-sdk-path)"; fi
cd "$(dirname "$0")"
target="build/Easy Tracker.app"
mkdir -p "$target/Contents/"{MacOS,Resources}
swiftc -sdk "$sdk" -swift-version 5 -parse-as-library -module-cache-path "$TMPDIR/EasyTrackerModules" -target arm64-apple-macos15.0 *.swift -o "$target/Contents/MacOS/EasyTracker"
cp Info.plist "$target/Contents/"
cp LICENSE AppIcon.icns InitialMappings.json "$target/Contents/Resources/"
codesign --force --sign - "$target"
