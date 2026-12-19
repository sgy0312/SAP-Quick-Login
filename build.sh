#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

echo "Compiling SAP 快捷登录..."
mkdir -p build
swiftc -parse-as-library -swift-version 5 -O \
  Sources/*.swift \
  -o build/SAPQuickLogin \
  -framework SwiftUI -framework AppKit -framework Security

APP="build/SAP快捷登录.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/SAPQuickLogin "$APP/Contents/MacOS/SAPQuickLogin"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/SAPMenuIcon.png "$APP/Contents/Resources/SAPMenuIcon.png"
cp Resources/connection-test.cjs "$APP/Contents/Resources/connection-test.cjs"
chmod 644 "$APP/Contents/Resources/connection-test.cjs"
chmod +x "$APP/Contents/MacOS/SAPQuickLogin"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

echo "Built: $PWD/$APP"

if [[ "${1:-}" == "--install" ]]; then
  DEST="/Applications/SAP 快捷登录.app"
  rm -rf "$DEST"
  ditto "$APP" "$DEST"
  codesign --force --deep --sign - "$DEST" >/dev/null 2>&1 || true
  echo "Installed: $DEST"
fi
