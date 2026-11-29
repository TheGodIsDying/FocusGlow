#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build="${FOCUSGLOW_BUILD_DIR:-.build}"
app="$build/FocusGlow.app"
codesign --verify --deep --strict "$app"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
out="$build/releases/$version"
mkdir -p "$out"
ditto -c -k --keepParent "$app" "$out/FocusGlow-$version-macOS-arm64.zip"
"$build/tools/Sparkle-2.10.1/bin/generate_appcast" --account FocusGlow-updates \
    --maximum-deltas 0 --download-url-prefix "https://github.com/TheGodIsDying/FocusGlow/releases/download/v$version/" "$out"
