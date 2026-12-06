#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
device=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin); print(next(x["udid"] for group in d["devices"].values() for x in group if "iPad" in x["name"]))')
xcrun simctl boot "$device" || true
xcrun simctl bootstatus "$device" -b
# Xcode supplies the simulator's ad-hoc signature and simulated entitlements.
# The separate device IPA remains unsigned for personal signing.
xcrun simctl install "$device" .build/simulator/Build/Products/Debug-iphonesimulator/PS5AudioRelay.app
if ! xcrun simctl launch "$device" org.ps5audiorelay.app --core-self-test; then
  xcrun simctl spawn "$device" log show --last 2m --style compact --predicate 'eventMessage CONTAINS "org.ps5audiorelay"' || true
  exit 1
fi
sleep 4
xcrun simctl spawn "$device" launchctl list | grep org.ps5audiorelay.app
container=$(xcrun simctl get_app_container "$device" org.ps5audiorelay.app data)
python3 - "$container/Library/Preferences/org.ps5audiorelay.app.plist" <<'PY'
import sys,plistlib
with open(sys.argv[1],'rb') as f: result=plistlib.load(f)
assert result.get('coreSelfTestPassed'), 'Native protocol initialization/destruction failed'
assert result.get('keychainReadPassed'), 'Keychain entitlement/read test failed'
print('PASS: native crypto ABI, offline session lifecycle, and simulator Keychain access')
PY
xcrun simctl io "$device" screenshot .build/relay-simulator.png
