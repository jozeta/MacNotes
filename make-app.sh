#!/bin/bash
# Builds MacNotes as a real .app bundle. Used by run-app.sh and install-app.sh.
# Usage: ./make-app.sh <debug|release> <bundle id> <path of the .app> [universal]
# universal: for both Apple silicon and Intel, which needs Xcode. Otherwise only for this Mac.
set -euo pipefail
cd "$(dirname "$0")"

CONFIGURATION="$1"
BUNDLE_ID="$2"
APP="$3/Contents"
PRODUCT="MacNotes"
VERSION=$(cat VERSION)

OPTIONS=(-c "$CONFIGURATION")
if [ "${4:-}" = universal ]; then OPTIONS+=(--arch arm64 --arch x86_64); fi
swift build "${OPTIONS[@]}" --product "$PRODUCT"
BIN=$(swift build "${OPTIONS[@]}" --show-bin-path)
mkdir -p "$APP/MacOS" "$APP/Resources"
rm -f "$APP/MacOS/$PRODUCT"   # a new file: macOS refuses to start a signed program that was written over
cp "$BIN/$PRODUCT" "$APP/MacOS/$PRODUCT"
cp Resources/AppIcon.icns "$APP/Resources/AppIcon.icns"
cat > "$APP/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>$PRODUCT</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>$PRODUCT</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSMultipleInstancesProhibited</key><true/>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>© 2026 Johan Zetterström. MIT License.</string>
</dict></plist>
PLIST
codesign --force --sign - "$3"
codesign --verify --strict "$3"
