#!/bin/sh
# Compila e installa l'app (Debug) sull'iPhone collegato, poi la apre.
set -e
cd "$(dirname "$0")/.."
# dopo una prova il telefono sparisce dall'elenco per qualche secondo
for _ in 1 2 3 4 5 6; do xcrun devicectl list devices 2>/dev/null | grep -q "iPhone.*available (paired)" && break; sleep 5; done
DEVICE=${YGMUSIC_DEVICE:-$(xcrun devicectl list devices 2>/dev/null | grep 'available (paired)' | grep 'iPhone' | grep -oE '[0-9A-F]{8}-[0-9A-F]{16}' | head -1)}
[ -n "$DEVICE" ] || { echo "Nessun iPhone collegato"; exit 1; }
xcodegen generate -q
xcodebuild -project YGMusic.xcodeproj -scheme YGMusic -configuration Debug -destination "id=$DEVICE" \
  -derivedDataPath build/dd-device -allowProvisioningUpdates DEVELOPMENT_TEAM=${YGMUSIC_TEAM:-HKR6AKCLPA} \
  CODE_SIGN_STYLE=Automatic CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES CODE_SIGN_IDENTITY="Apple Development" \
  build 2>&1 | grep -E "error:|\*\* BUILD"
xcrun devicectl device install app --device "$DEVICE" "build/dd-device/Build/Products/Debug-iphoneos/yG Music.app" >/dev/null
xcrun devicectl device process launch --device "$DEVICE" com.gabrieleforghieri.ygmusic >/dev/null && echo "Installata e aperta"
