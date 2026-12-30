#!/bin/bash
# Prints the crashed thread of each crash report newer than a file, because a crashing test run only says "signal code 11".
# Usage: crash-reports.sh <file made before the tests> [folder with .ips files] [seconds to wait for the first report]
set -euo pipefail

started="$1"
folder="${2:-$HOME/Library/Logs/DiagnosticReports}"
wait_seconds="${3:-30}"

new_reports() {
  [ ! -d "$folder" ] || find "$folder" -maxdepth 1 -name '*.ips' -newer "$started"
}

# macOS writes the report a few seconds after the crash.
for ((i = 0; i < wait_seconds; i++)); do
  [ -z "$(new_reports)" ] || break
  sleep 1
done

new_reports | while IFS= read -r report; do
  echo "== ${report##*/}"
  # The first line is a header; the report itself is the JSON after it.
  tail -n +2 "$report" | jq -r '
    (.exception // {} | "\(.type // "?") \(.signal // "") \(.subtype // "")"),
    (.asi // {} | to_entries[] | "\(.key): \(.value | join(" "))"),
    (.usedImages as $images | .threads[]? | select(.triggered) | .frames[:60][]
      | "  \($images[.imageIndex].name // "?")  \(.symbol // "?") + \(.symbolLocation // 0)  \(.sourceFile // ""):\(.sourceLine // "")")
  ' || echo "This report could not be read."
done
