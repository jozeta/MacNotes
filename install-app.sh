#!/bin/bash
# Builds MacNotes and installs it in /Applications, or in the folder given as argument. Your notes are kept: they are
# in ~/Library/Application Support/MacNotes, not in the app.
set -euo pipefail
FOLDER="${1:-/Applications}"
# Seen from where this was started, before the next line goes elsewhere.
if [[ "$FOLDER" != /* ]]; then FOLDER="$PWD/$FOLDER"; fi
cd "$(dirname "$0")"

BUNDLE_ID="local.macnotes"
TARGET="$FOLDER/MacNotes.app"
BUILT="$PWD/.build/install/MacNotes.app"

if [ -e "$TARGET" ]; then
  installed=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$TARGET/Contents/Info.plist" 2>/dev/null || true)
  if [ "$installed" != "$BUNDLE_ID" ]; then
    echo "$TARGET is another app ($installed). Nothing was changed." >&2
    exit 1
  fi
fi

rm -rf "$BUILT"
./make-app.sh release "$BUNDLE_ID" "$BUILT"

# How many copies of the installed app are running. With "quit", asks them to quit as if you chose Quit in the menu, so
# that they save first.
running() {
  osascript -l JavaScript - "$BUNDLE_ID" "${1:-}" <<'JS'
ObjC.import("AppKit");
function run([id, action]) {
  const apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier(id).js;
  if (action === "quit") apps.forEach((app) => app.terminate);
  return apps.length;
}
JS
}

was_running=$(running quit)
for _ in $(seq 60); do
  if [ "$(running)" = 0 ]; then break; fi
  sleep 0.5
done
if [ "$(running)" != 0 ]; then
  echo "MacNotes is still open. Quit it and try again. Nothing was changed." >&2
  exit 1
fi

# Copied beside the old one first, so that there is always a complete app.
NEW="$FOLDER/.MacNotes-new.app"
rm -rf "$NEW"
ditto "$BUILT" "$NEW"
codesign --verify --strict "$NEW"
rm -rf "$TARGET"
mv "$NEW" "$TARGET"
echo "Installed MacNotes $(cat VERSION) in $FOLDER."
if [ "$was_running" != 0 ]; then open "$TARGET"; fi
