#!/usr/bin/env bash
# Build a self-contained, double-clickable macOS MKTHOT.app bundle in desktop/dist/MKTHOT.app
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DESKTOP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$DESKTOP_DIR/.." && pwd)"
APP_NAME="MKTHOT"
OUT_DIR="$DESKTOP_DIR/dist"
APP_BUNDLE="$OUT_DIR/$APP_NAME.app"
REPO_ROOT_XML="$(printf '%s' "$REPO_ROOT" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g')"

echo "Building $APP_NAME (Swift 6 release)..."
cd "$DESKTOP_DIR"
swift build -c release --disable-sandbox --product MKTHOTApp

BIN_PATH="$(swift build -c release --disable-sandbox --show-bin-path)/MKTHOTApp"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>io.github.xioxio77.mkthot</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>2.1.0</string>
  <key>CFBundleVersion</key><string>210</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>MKTHOTRepositoryRoot</key><string>$REPO_ROOT_XML</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
echo "Built $APP_BUNDLE (bound to $REPO_ROOT)"
echo "Launch with: open \"$APP_BUNDLE\""
