#!/bin/bash
# Builds the app and starts it as a real .app bundle, so that macOS shows its own name and icon. ("swift run"
# starts a bare program, which macOS shows with the black "exec" tile.) Ctrl-C stops it.
# It keeps its own notes in .build/dev-data, apart from the installed app's.
set -euo pipefail
cd "$(dirname "$0")"

APP="$PWD/.build/MacNotes.app"
./make-app.sh debug local.macnotes.dev "$APP"
export MACNOTES_DATA_DIR="${MACNOTES_DATA_DIR:-$PWD/.build/dev-data}"
exec "$APP/Contents/MacOS/MacNotes" "$@"
