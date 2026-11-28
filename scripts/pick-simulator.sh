#!/usr/bin/env bash
# Alege primul simulator iPhone disponibil pe runner și afișează destinația pentru xcodebuild.
set -euo pipefail
UDID="$(xcrun simctl list devices available -j \
  | python3 -c 'import json,sys
d=json.load(sys.stdin)["devices"]
for rt in sorted(d, reverse=True):
    if "iOS" not in rt: continue
    for dev in d[rt]:
        if dev["name"].startswith("iPhone"):
            print(dev["udid"]); sys.exit(0)
sys.exit(1)')"
echo "platform=iOS Simulator,id=${UDID}"
