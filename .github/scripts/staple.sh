#!/bin/bash
# Staples the notarization ticket to an app or disk image. Apple's ticket can
# lag a minute or two behind "Accepted", so it tries a few times.
set -euo pipefail

for attempt in 1 2 3 4 5 6; do
  xcrun stapler staple "$1" && exit 0
  [ "$attempt" = 6 ] || sleep 20
done
exit 1
