#!/bin/bash
set -euo pipefail

PRODUCT="FocusGlow"
BUILD_DIR="${FOCUSGLOW_BUILD_DIR:-.build}"
VISTA_ARCHIVE="Resources/VistaCursors.zip"
POINTER_PLIST="VistaPointer.plist"
if [[ $# -eq 2 && $1 == --vista-test ]]; then
    BUILD_DIR="$BUILD_DIR/vista-pointer-test"
    VISTA_ARCHIVE="$2"
    POINTER_PLIST="VistaPointerTest.plist"
elif [[ $# -ne 0 ]]; then
    echo "Usage: $0 [--vista-test /path/to/windows-vista.zip]" >&2
    exit 2
fi
APP_BUNDLE="$BUILD_DIR/$PRODUCT.app"
SDK=$(xcrun --show-sdk-path)

SOURCES=(Sources/DockHighlight/*.swift)

echo "Building $PRODUCT..."
mkdir -p "$BUILD_DIR"
/usr/bin/python3 -B Scripts/prepare-vista-pointers.py "$VISTA_ARCHIVE" "$BUILD_DIR/$POINTER_PLIST" "$BUILD_DIR/svg"

swiftc \
    "${SOURCES[@]}" \
    -o "$BUILD_DIR/$PRODUCT" \
    -sdk "$SDK" \
    -target arm64-apple-macosx13.0 \
    -framework AppKit \
    -framework ApplicationServices \
    -swift-version 5 \
    -O -whole-module-optimization

echo "Creating app bundle..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BUILD_DIR/$PRODUCT" "$APP_BUNDLE/Contents/MacOS/$PRODUCT"
cp Resources/Info.plist "$APP_BUNDLE/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
cp "$BUILD_DIR/$POINTER_PLIST" "$APP_BUNDLE/Contents/Resources/"
if [[ $# -eq 2 ]]; then
    /usr/libexec/PlistBuddy \
        -c 'Set :CFBundleIdentifier com.kageetai.FocusGlow.VistaPointerTest' \
        -c 'Set :CFBundleDisplayName FocusGlow Vista Test' \
        "$APP_BUNDLE/Contents/Info.plist"
fi
codesign --force --sign - "$APP_BUNDLE"

echo "App bundle created at: $APP_BUNDLE"
echo ""
echo "To run:  open $APP_BUNDLE"
if [[ $# -eq 0 ]]; then
    echo "To install: cp -r $APP_BUNDLE /Applications/"
fi
