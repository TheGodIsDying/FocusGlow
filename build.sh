#!/bin/bash
set -euo pipefail

PRODUCT="DockHighlight"
BUILD_DIR=".build"
APP_BUNDLE="$BUILD_DIR/$PRODUCT.app"
SDK=$(xcrun --show-sdk-path)

SOURCES=(Sources/DockHighlight/*.swift)

echo "Building $PRODUCT..."
mkdir -p "$BUILD_DIR"

swiftc \
    "${SOURCES[@]}" \
    -o "$BUILD_DIR/$PRODUCT" \
    -sdk "$SDK" \
    -target arm64-apple-macosx13.0 \
    -framework AppKit \
    -framework ApplicationServices \
    -swift-version 5 \
    -O

echo "Creating app bundle..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BUILD_DIR/$PRODUCT" "$APP_BUNDLE/Contents/MacOS/$PRODUCT"
cp Resources/Info.plist "$APP_BUNDLE/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

echo "App bundle created at: $APP_BUNDLE"
echo ""
echo "To run:  open $APP_BUNDLE"
echo "To install: cp -r $APP_BUNDLE /Applications/"
