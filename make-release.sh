#!/bin/bash
# Builds the files of a release in .build/release-files: the app as a .zip, and its signature. Publishes nothing.
# macOS asks before it lets this use the update key in your keychain.
set -euo pipefail
cd "$(dirname "$0")"

VERSION=$(cat VERSION)
OUT="$PWD/.build/release-files"
ZIP="$OUT/MacNotes-$VERSION.zip"

rm -rf "$OUT" "$PWD/.build/release-app"
mkdir -p "$OUT"
./make-app.sh release local.macnotes "$PWD/.build/release-app/MacNotes.app" universal
archs=$(lipo -archs "$PWD/.build/release-app/MacNotes.app/Contents/MacOS/MacNotes")
for arch in arm64 x86_64; do
  [[ " $archs " == *" $arch "* ]] || { echo "The app was not built for $arch. No release was made." >&2; exit 1; }
done
ditto -c -k --keepParent "$PWD/.build/release-app/MacNotes.app" "$ZIP"
used=$(swift run -c release ReleaseTool sign "$VERSION" "$ZIP")
if ! grep -qF "\"$used\"" Sources/MacNotes/Updates/Updater.swift; then
  rm -rf "$OUT"
  echo "The key in your keychain is not the one the app trusts. No release was made." >&2
  exit 1
fi
echo "Ready: $ZIP and its .sig. Publish both in a GitHub release with the tag v$VERSION."
