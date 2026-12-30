#!/bin/bash
# Builds the app and starts it as a real .app bundle, so that macOS shows its own name and icon. ("swift run"
# starts a bare program, which macOS shows with the black "exec" tile.) Ctrl-C stops it.
# It keeps its own notes in .build/dev-data, apart from the installed app's.
set -euo pipefail
cd "$(dirname "$0")"

PRODUCT="MacNotes"
NAME="MacNotes"
VERSION=$(cat VERSION 2>/dev/null || echo 0.1.0)

swift build --product "$PRODUCT"
APP="$PWD/.build/$NAME.app/Contents"
mkdir -p "$APP/MacOS" "$APP/Resources"
rm -f "$APP/MacOS/$PRODUCT"   # a new file: macOS refuses to start a signed program that was written over
BIN=$(swift build --show-bin-path)
cp "$BIN/$PRODUCT" "$APP/MacOS/$PRODUCT"
# Libraries and frameworks are looked for next to the program.
for lib in "$BIN"/*.framework "$BIN"/*.dylib; do
  if [ -e "$lib" ]; then rm -rf "$APP/MacOS/${lib##*/}"; cp -R "$lib" "$APP/MacOS/"; fi
done
cp Resources/AppIcon.icns "$APP/Resources/AppIcon.icns"
cat > "$APP/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>$PRODUCT</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>local.macnotes.dev</string>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMultipleInstancesProhibited</key><true/>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
export MACNOTES_DATA_DIR="${MACNOTES_DATA_DIR:-$PWD/.build/dev-data}"
exec "$APP/MacOS/$PRODUCT" "$@"
