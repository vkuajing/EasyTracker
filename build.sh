#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
sdk="${SDKROOT:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk}"
[[ $(plutil -extract CFBundleIdentifier raw Info.plist) == local.lester.EasyTracker.isolated ]]
mkdir -p build
[[ $# -le 1 ]] || exit 2
bundle=local.lester.EasyTracker.isolated
case "${1:-isolated}" in
  isolated) root=$(mktemp -d "$PWD/build/isolated.XXXXXX") ;;
  release-candidate)
    [[ "${SIGN_IDENTITY:-}" == 2D42120C823DBC132AA33CDDCAEDA4FC93ED1FF2 ]] || exit 2
    bundle=local.lester.EasyTracker
    root="$PWD/build/release-candidate"
    mkdir "$root" # never overwrite an existing candidate
    ;;
  *) exit 2 ;;
esac
target="$root/Easy Tracker.app"
mkdir -p "$target/Contents/"{MacOS,Resources}
swiftc -O -sdk "$sdk" -swift-version 5 -parse-as-library -module-cache-path "$PWD/build/modules" -target arm64-apple-macos15.0 *.swift -o "$target/Contents/MacOS/EasyTracker"
cp Info.plist "$target/Contents/"
plist="$target/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "$bundle" "$plist"
[[ $(plutil -extract CFBundleShortVersionString raw "$plist") == 2.1.0 ]]
[[ $(plutil -extract CFBundleVersion raw "$plist") == 7 ]]
cp LICENSE AppIcon.icns InitialMappings.json "$target/Contents/Resources/"
codesign --force --timestamp=none --sign "${SIGN_IDENTITY:--}" "$target"
codesign --verify --deep --strict --verbose=2 "$target"
if [[ "$bundle" == local.lester.EasyTracker ]]; then
  codesign --verify --strict -R="identifier \"$bundle\" and certificate leaf = H\"${SIGN_IDENTITY}\"" "$target"
fi
codesign -d -r- "$target"
shasum -a 256 "$target/Contents/MacOS/EasyTracker"
