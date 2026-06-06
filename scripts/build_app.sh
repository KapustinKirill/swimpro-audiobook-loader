#!/usr/bin/env bash
set -euo pipefail

APP_NAME="SwimPro Audiobook Loader"
BUNDLE_ID="local.swimpro.audiobook-loader"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/.build"
DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
EXECUTABLE="SwimProAudiobookLoader"
ICON_FILE="AppIcon.icns"

mkdir -p "$BUILD_DIR" "$MACOS_DIR" "$RESOURCES_DIR"
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

python3 "$ROOT_DIR/scripts/generate_icon.py" "$ROOT_DIR/Assets/$ICON_FILE" >/dev/null
cp "$ROOT_DIR/Assets/$ICON_FILE" "$RESOURCES_DIR/$ICON_FILE"

ARM64_EXECUTABLE="$BUILD_DIR/$EXECUTABLE-arm64"
X86_64_EXECUTABLE="$BUILD_DIR/$EXECUTABLE-x86_64"

xcrun swiftc \
  -O \
  -parse-as-library \
  -framework SwiftUI \
  -framework AppKit \
  -target arm64-apple-macos13.0 \
  "$ROOT_DIR/Sources/SwimProUploader/main.swift" \
  -o "$ARM64_EXECUTABLE"

xcrun swiftc \
  -O \
  -parse-as-library \
  -framework SwiftUI \
  -framework AppKit \
  -target x86_64-apple-macos13.0 \
  "$ROOT_DIR/Sources/SwimProUploader/main.swift" \
  -o "$X86_64_EXECUTABLE"

xcrun lipo -create "$ARM64_EXECUTABLE" "$X86_64_EXECUTABLE" -output "$MACOS_DIR/$EXECUTABLE"

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>ru</string>
  <key>CFBundleExecutable</key>
  <string>$EXECUTABLE</string>
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>$APP_NAME</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>NSHumanReadableCopyright</key>
  <string>Local utility</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true

echo "Built: $APP_DIR"
