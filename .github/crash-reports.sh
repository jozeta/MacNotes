#!/bin/bash
# Prints the crashed thread of each new crash report, because a crashing test run only says "signal code 11".
# Usage: crash-reports.sh [folder with .ips files] [seconds to wait for the first report]
set -euo pipefail

folder="${1:-$HOME/Library/Logs/DiagnosticReports}"
wait_seconds="${2:-30}"

# macOS writes the report a few seconds after the crash.
for ((i = 0; i < wait_seconds; i++)); do
  compgen -G "$folder/*.ips" >/dev/null && break
  sleep 1
done

shopt -s nullglob
for report in "$folder"/*.ips; do
  echo "== ${report##*/}"
  # The first line is a header; the report itself is the JSON after it.
  tail -n +2 "$report" | jq -r '
    (.exception // {} | "\(.type // "?") \(.signal // "") \(.subtype // "")"),
    (.asi // {} | to_entries[] | "\(.key): \(.value | join(" "))"),
    (.usedImages as $images | .threads[]? | select(.triggered) | .frames[:60][]
      | "  \($images[.imageIndex].name // "?")  \(.symbol // "?") + \(.symbolLocation // 0)  \(.sourceFile // ""):\(.sourceLine // "")")
  ' || echo "This report could not be read."
done
