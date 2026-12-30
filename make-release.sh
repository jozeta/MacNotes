#!/bin/bash
# Builds the files of a release in .build/release-files: the app as a .zip, and its signature. Publishes nothing.
# macOS asks before it lets this use the update key in your keychain.
set -euo pipefail
cd "$(dirname "$0")"

VERSION=$(cat VERSION)
OUT="$PWD/.build/release-files"
ZIP="$OUT/MacNotes-$VERSION.zip"

rm -rf "$OUT"
mkdir -p "$OUT"
./make-app.sh release local.macnotes "$PWD/.build/install/MacNotes.app"
ditto -c -k --keepParent "$PWD/.build/install/MacNotes.app" "$ZIP"
used=$(swift run -c release ReleaseTool sign "$VERSION" "$ZIP")
if ! grep -qF "\"$used\"" Sources/MacNotes/Updates/Updater.swift; then
  rm -rf "$OUT"
  echo "The key in your keychain is not the one the app trusts. No release was made." >&2
  exit 1
fi
echo "Ready: $ZIP and its .sig. Publish both in a GitHub release with the tag v$VERSION."
