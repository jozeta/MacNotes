#!/bin/bash
# Builds the files of a release in .build/release-files: the app as a .zip, and its signature. Publishes nothing, but
# sends the app to Apple, which checks it for malware (notarising). Then it opens on other Macs without a warning.
# Needs the certificate "Developer ID Application" in the keychain, and a login for Apple's service that was saved with
#   xcrun notarytool store-credentials <profile> --apple-id <your Apple ID> --team-id <team>
#   MACNOTES_NOTARY_PROFILE  the saved login (default LadaNotary)
#   MACNOTES_SIGN_IDENTITY   the certificate, when there are several (default "Developer ID Application")
# macOS asks before it lets this use the update key in your keychain.
set -euo pipefail
cd "$(dirname "$0")"

VERSION=$(cat VERSION)
OUT="$PWD/.build/release-files"
ZIP="$OUT/MacNotes-$VERSION.zip"
APP="$PWD/.build/release-app/MacNotes.app"
PROFILE="${MACNOTES_NOTARY_PROFILE:-LadaNotary}"
IDENTITY="${MACNOTES_SIGN_IDENTITY:-Developer ID Application}"

# Both are checked first, because the build takes a while.
if [ "$(security find-identity -v -p codesigning | grep -cF -- "$IDENTITY")" != 1 ]; then
  echo "\"$IDENTITY\" is not exactly one certificate in your keychain. No release was made." >&2
  exit 1
fi
if ! problem=$(xcrun notarytool history --keychain-profile "$PROFILE" 2>&1 >/dev/null); then
  echo "Apple's service does not accept the login \"$PROFILE\". No release was made. $problem" >&2
  exit 1
fi

rm -rf "$OUT" "$PWD/.build/release-app"
mkdir -p "$OUT"
SIGN_IDENTITY="$IDENTITY" ./make-app.sh release local.macnotes "$APP" universal
archs=$(lipo -archs "$APP/Contents/MacOS/MacNotes")
for arch in arm64 x86_64; do
  [[ " $archs " == *" $arch "* ]] || { echo "The app was not built for $arch. No release was made." >&2; exit 1; }
done
[ -d "$APP/Contents/Resources/Metadata.appintents" ] || { echo "The actions are missing. No release was made." >&2; exit 1; }

echo "Sending the app to Apple. This takes a few minutes."
UPLOAD="$PWD/.build/release-app/upload.zip"
ditto -c -k --keepParent "$APP" "$UPLOAD"
answer=$(xcrun notarytool submit "$UPLOAD" --keychain-profile "$PROFILE" --wait --output-format json) || true
if [ "$(plutil -extract status raw - <<< "$answer" 2>/dev/null)" != Accepted ]; then
  echo "Apple did not accept the app. No release was made. $answer" >&2
  id=$(plutil -extract id raw - <<< "$answer" 2>/dev/null) && xcrun notarytool log "$id" --keychain-profile "$PROFILE" >&2
  exit 1
fi
# The answer is put in the app, so that it can be checked without a network.
xcrun stapler staple "$APP"
spctl --assess --type execute "$APP"

ditto -c -k --keepParent "$APP" "$ZIP"
used=$(swift run -c release ReleaseTool sign "$VERSION" "$ZIP")
if ! grep -qF "\"$used\"" Sources/MacNotes/Updates/Updater.swift; then
  rm -rf "$OUT"
  echo "The key in your keychain is not the one the app trusts. No release was made." >&2
  exit 1
fi
echo "Ready: $ZIP and its .sig. Publish both in a GitHub release with the tag v$VERSION."
