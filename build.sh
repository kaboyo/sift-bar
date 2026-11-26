#!/bin/bash
set -e

APP_NAME="SieveBar"
BUNDLE_ID="com.local.sievebar"
MIN_OS="13.0"
VERSION="$(cat VERSION)"

echo "==> Building $APP_NAME..."
if [[ -n "${SWIFT_BUILD_FLAGS:-}" ]]; then
    # shellcheck disable=SC2086
    swift build -c release $SWIFT_BUILD_FLAGS
    # shellcheck disable=SC2086
    BIN_PATH="$(swift build -c release $SWIFT_BUILD_FLAGS --show-bin-path)"
else
    swift build -c release
    BIN_PATH="$(swift build -c release --show-bin-path)"
fi

BINARY="$BIN_PATH/$APP_NAME"
if [[ ! -f "$BINARY" ]]; then
    BINARY=".build/release/$APP_NAME"
fi
APP_BUNDLE="$APP_NAME.app"

echo "==> Generating icon..."
swiftc -framework AppKit make_icon.swift -o .make_icon
./.make_icon
rm .make_icon
iconutil -c icns AppIcon.iconset -o AppIcon.icns
rm -rf AppIcon.iconset

echo "==> Assembling app bundle..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BINARY" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp AppIcon.icns "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

cat > "$APP_BUNDLE/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleSignature</key>
    <string>????</string>
    <key>LSMinimumSystemVersion</key>
    <string>${MIN_OS}</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSSupportsAutomaticTermination</key>
    <false/>
    <key>NSSupportsSuddenTermination</key>
    <false/>
    <key>NSUserNotificationAlertStyle</key>
    <string>banner</string>
</dict>
</plist>
PLIST

echo "==> Signing..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo ""
echo "Done: $APP_BUNDLE"
echo ""
echo "To run now:       open $APP_BUNDLE"
echo "To install:       cp -r $APP_BUNDLE /Applications/"
