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
# Only for the installed app: macOS lists the services and Focus filters of every copy it finds.
SERVICE=""
if [ "$BUNDLE_ID" = local.macnotes ]; then
  # Makes the compiler write down the Focus filter (Sources/MacNotes/FocusFilter.swift), as Xcode does.
  PROTOCOLS="$PWD/.build/intent-protocols.json"
  mkdir -p .build
  echo '["AppIntent","EntityQuery","AppEntity","TransientEntity","AppEnum","AppShortcutProviding","AppShortcutsProvider",
    "AnyResolverProviding","AppIntentsPackage","DynamicOptionsProvider"]' > "$PROTOCOLS"
  OPTIONS+=(-Xswiftc -emit-const-values -Xswiftc -Xfrontend -Xswiftc -const-gather-protocols-file)
  OPTIONS+=(-Xswiftc -Xfrontend -Xswiftc "$PROTOCOLS")
  # The action is newNoteFromSelection(_:userData:error:) in AppController.
  SERVICE='<key>NSServices</key><array><dict>
    <key>NSMenuItem</key><dict><key>default</key><string>New MacNotes Note</string></dict>
    <key>NSMessage</key><string>newNoteFromSelection</string>
    <key>NSPortName</key><string>MacNotes</string>
    <key>NSSendTypes</key><array>
      <string>public.utf8-plain-text</string><string>public.html</string><string>public.rtf</string>
    </array>
  </dict></array>'
fi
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
  $SERVICE
</dict></plist>
PLIST
plutil -lint -s "$APP/Info.plist"

# Tells macOS about the Focus filter. Needs Xcode; without it everything else works.
add_intents() {
  local tool values work
  tool=$(xcrun --find appintentsmetadataprocessor 2>/dev/null) || return 1
  work=$(mktemp -d)
  # The newest file that describes the filter; where the compiler puts it differs between versions.
  values=$(find "$PWD/.build" -name '*.swiftconstvalues' -exec grep -l NotesFocusFilter {} + | tr '\n' '\0' \
    | xargs -0 stat -f '%m %N' | sort -rn | head -1 | cut -d' ' -f2-)
  [ -n "$values" ] || return 1
  echo "$values" > "$work/values"
  find "$PWD/Sources/$PRODUCT" -name '*.swift' > "$work/sources"
  "$tool" --output "$APP/Resources" --toolchain-dir "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain" \
    --module-name "$PRODUCT" --sdk-root "$(xcrun --show-sdk-path)" --platform-family macOS --deployment-target 14.0 \
    --xcode-version "$(xcodebuild -version | awk '/Build version/ { print $3 }')" --target-triple arm64-apple-macos14.0 \
    --source-file-list "$work/sources" --swift-const-vals-list "$work/values" --force > "$work/log" 2>&1 \
    || { cat "$work/log" >&2; return 1; }
  grep -q FocusConfiguration "$APP/Resources/Metadata.appintents/extract.actionsdata"
}
if [ "$BUNDLE_ID" = local.macnotes ]; then
  rm -rf "$APP/Resources/Metadata.appintents"
  add_intents || echo "The Focus filter was left out: it needs Xcode." >&2
fi
codesign --force --sign - "$3"
codesign --verify --strict "$3"
