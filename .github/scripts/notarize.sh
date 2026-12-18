#!/bin/bash
# Sends one file (a ZIP of the app, or the disk image) to Apple's notary
# service and waits for the verdict. Fails, with Apple's log, unless it is
# Accepted: notarytool itself can exit 0 on an Invalid submission.
#
#   APPLE_ID=... APPLE_TEAM_ID=... APPLE_APP_PASSWORD=... notarize.sh FILE
set -euo pipefail

file="$1"
auth=(--apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD")
result="$(xcrun notarytool submit "$file" "${auth[@]}" --wait --output-format json)"
echo "$result"
read -r id status < <(python3 -c 'import json, sys; r = json.loads(sys.argv[1]); print(r.get("id", ""), r.get("status", ""))' "$result")
if [ "$status" != Accepted ]; then
  echo "::error::notarization of $(basename "$file") ended as ${status:-unknown}"
  [ -z "$id" ] || xcrun notarytool log "$id" "${auth[@]}" || true
  exit 1
fi
