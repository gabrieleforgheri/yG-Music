#!/bin/sh
# Prove unitarie sull'iPhone collegato al Mac, mai sul simulatore.
# La firma (Apple ID gratuito) si accende solo qui: il progetto resta senza firma.
#   ./Scripts/test_device.sh                 tutte le prove unitarie
#   ./Scripts/test_device.sh YGMusicTests/QueueOrderingTests
set -e
cd "$(dirname "$0")/.."
# dopo una prova il telefono sparisce dall'elenco per qualche secondo
for _ in 1 2 3 4 5 6; do xcrun devicectl list devices 2>/dev/null | grep -q "iPhone.*available (paired)" && break; sleep 5; done
DEVICE=${YGMUSIC_DEVICE:-$(xcrun devicectl list devices 2>/dev/null | grep 'available (paired)' | grep 'iPhone' | grep -oE '[0-9A-F]{8}-[0-9A-F]{16}' | head -1)}
[ -n "$DEVICE" ] || { echo "Nessun iPhone collegato"; exit 1; }
xcodegen generate -q
xcodebuild test -project YGMusic.xcodeproj -scheme YGMusic -destination "id=$DEVICE" \
  -derivedDataPath build/dd-device -only-testing:"${1:-YGMusicTests}" -allowProvisioningUpdates \
  DEVELOPMENT_TEAM=${YGMUSIC_TEAM:-HKR6AKCLPA} CODE_SIGN_STYLE=Automatic CODE_SIGNING_ALLOWED=YES \
  CODE_SIGNING_REQUIRED=YES CODE_SIGN_IDENTITY="Apple Development" GENERATE_INFOPLIST_FILE=YES \
  2>&1 | grep -E "error:|Test Case .* failed|Executed .* tests|\*\* TEST"
