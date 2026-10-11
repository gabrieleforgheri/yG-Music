#!/bin/sh
# Giro dell'app vera sull'iPhone collegato (`DeviceWalkTests`): esegue i passi e salva
# schermate ed elenchi in build/walk/. Le variabili YGMUSIC_* vanno all'app (DebugAutoLogin).
#   ./Scripts/walk_device.sh 'wait:5;shot:home;dump:home'
#   YGMUSIC_ROUTE=settings ./Scripts/walk_device.sh 'wait:4;shot:impostazioni'
set -e
cd "$(dirname "$0")/.."
for _ in 1 2 3 4 5 6; do xcrun devicectl list devices 2>/dev/null | grep -q "iPhone.*available (paired)" && break; sleep 5; done
DEVICE=${YGMUSIC_DEVICE:-$(xcrun devicectl list devices 2>/dev/null | grep 'available (paired)' | grep 'iPhone' | grep -oE '[0-9A-F]{8}-[0-9A-F]{16}' | head -1)}
[ -n "$DEVICE" ] || { echo "Nessun iPhone collegato"; exit 1; }
xcodegen generate -q
OUT=build/walk
rm -rf "$OUT" build/walk.xcresult
for v in $(env | grep -oE '^YGMUSIC_[A-Z]+' | grep -vE 'YGMUSIC_(DEVICE|TEAM)'); do eval "export TEST_RUNNER_$v=\"\$$v\""; done
# CONNECT=1: al posto del giro, la prova di Connect (`DeviceConnectTests`)
ONLY=YGMusicTests/DeviceWalkTests; [ -n "$CONNECT" ] && ONLY=YGMusicTests/DeviceConnectTests
TEST_RUNNER_CONNECT="$CONNECT" TEST_RUNNER_WALK="$1" xcodebuild test -project YGMusic.xcodeproj -scheme YGMusic -destination "id=$DEVICE" \
  -derivedDataPath build/dd-device -only-testing:$ONLY -allowProvisioningUpdates \
  -resultBundlePath build/walk.xcresult \
  DEVELOPMENT_TEAM=${YGMUSIC_TEAM:-HKR6AKCLPA} CODE_SIGN_STYLE=Automatic CODE_SIGNING_ALLOWED=YES \
  CODE_SIGNING_REQUIRED=YES CODE_SIGN_IDENTITY="Apple Development" GENERATE_INFOPLIST_FILE=YES \
  2>&1 | grep -E "error:|XCTAssert|^CONNECT|Executed .* tests|\*\* TEST" | tail -30 || true
xcrun xcresulttool export attachments --path build/walk.xcresult --output-path "$OUT" >/dev/null
python3 - "$OUT" <<'PY'
import json, os, re, sys
d = sys.argv[1]
for t in json.load(open(f"{d}/manifest.json")):
    for a in t.get("attachments", []):
        name = re.sub(r"_\d+_[0-9A-F-]{36}", "", a.get("suggestedHumanReadableName", a["exportedFileName"]))
        os.rename(f"{d}/{a['exportedFileName']}", f"{d}/{name}")
print(" ".join(sorted(os.listdir(d))))
PY
