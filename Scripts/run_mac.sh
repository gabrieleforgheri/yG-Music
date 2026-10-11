#!/bin/sh
# Compila yG Music per Mac (Catalyst) e la apre.
#   ./Scripts/run_mac.sh              compila e apre
#   ./Scripts/run_mac.sh build        compila soltanto
#   ./Scripts/run_mac.sh VAR=valore   apre con variabili d'ambiente (agganci di DebugAutoLogin)
set -e
cd "$(dirname "$0")/.."
xcodegen generate -q
xcodebuild -project YGMusic.xcodeproj -scheme YGMusic -configuration "${CONFIGURATION:-Debug}" \
  -destination 'platform=macOS,variant=Mac Catalyst' -derivedDataPath build/dd-mac \
  CODE_SIGN_IDENTITY="-" CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=NO build 2>&1 \
  | grep -E "error:|BUILD" || true
APP="build/dd-mac/Build/Products/${CONFIGURATION:-Debug}-maccatalyst/yG Music.app"
[ -d "$APP" ] || { echo "✗ $APP non c'è"; exit 1; }
[ "$1" = build ] && exit 0
pkill -x YGMusic 2>/dev/null || true
for kv in "$@"; do export "$kv"; done
exec "$APP/Contents/MacOS/YGMusic"
