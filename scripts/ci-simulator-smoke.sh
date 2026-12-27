#!/usr/bin/env bash
# Synthetic simulator-only smoke; no actual user data, account, model request, or device install.
set -euo pipefail
export SIMCTL_CHILD_SHOPLIST_SMOKE_ID="$(uuidgen)"
ART="$PWD/.build/ci/simulator-smoke"
mkdir -p "$ART"
xcodebuild -project ShopList.xcodeproj -target ShopList -configuration Debug \
  -sdk iphonesimulator ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
  SYMROOT="$PWD/.build/ci/sim-products" OBJROOT="$PWD/.build/ci/sim-objects" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO SWIFT_ACTIVE_COMPILATION_CONDITIONS=SHOPLIST_SIMULATOR_TESTS build
APP="$PWD/.build/ci/sim-products/Debug-iphonesimulator/ShopList.app"
test -d "$APP"
codesign --force --sign - --timestamp=none "$APP"
BUNDLE="$(plutil -extract CFBundleIdentifier raw "$APP/Info.plist")"
DEVICE="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; devices=[d for group in json.load(sys.stdin)["devices"].values() for d in group if d.get("isAvailable") and "iPhone" in d["name"]]; devices.sort(key=lambda d: ("Air" not in d["name"], d.get("state")!="Booted",d["name"])); print(devices[0]["udid"] if devices else "")')"
if [ -z "$DEVICE" ]; then
  echo "No iPhone simulator runtime available." | tee "$ART/status.txt"
  exit 1
fi
xcrun simctl boot "$DEVICE" || true
xcrun simctl bootstatus "$DEVICE" -b
xcrun simctl install "$DEVICE" "$APP"
xcrun simctl launch --terminate-running-process "$DEVICE" "$BUNDLE" -ShopListSmokeID "$SIMCTL_CHILD_SHOPLIST_SMOKE_ID"
DATA="$(xcrun simctl get_app_container "$DEVICE" "$BUNDLE" data)"
CHECK="$DATA/Library/Caches/smoke-$SIMCTL_CHILD_SHOPLIST_SMOKE_ID.txt"
for _ in $(seq 1 90); do
  if [ -f "$CHECK" ] && grep -Eq '^(PASS|FAIL) ' "$CHECK"; then break; fi
  sleep 1
done
# Capture the actual simulator once it was launched, including on failure.
xcrun simctl io "$DEVICE" screenshot "$ART/home.png" || true
if [ ! -f "$CHECK" ]; then
  echo "Smoke marker absent (launch/integration not confirmed)." | tee "$ART/status.txt"
  exit 1
fi
cp "$CHECK" "$ART/status.txt"
cat "$ART/status.txt"
grep -q '^PASS ' "$ART/status.txt"
sleep 2
xcrun simctl io "$DEVICE" screenshot "$ART/home.png"
xcrun simctl terminate "$DEVICE" "$BUNDLE" || true
unset SIMCTL_CHILD_SHOPLIST_SMOKE_ID

# Isolated XCTest UI flow uses a unique temporary app data namespace per launch.
xcodebuild -project ShopList.xcodeproj -scheme ShopListUITest \
  -configuration Debug -destination "id=$DEVICE" -parallel-testing-enabled NO \
  -derivedDataPath "$PWD/.build/ci/ui-derived" -resultBundlePath "$ART/ui-tests.xcresult" \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS=SHOPLIST_SIMULATOR_TESTS test
