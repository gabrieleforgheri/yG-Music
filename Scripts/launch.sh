#!/bin/sh
# Avvia la build Debug sul simulatore con le credenziali di DevConfig.local.json.
# Uso: Scripts/launch.sh [VAR=valore ...]   es. Scripts/launch.sh YGMUSIC_ROUTE=playlist:ID
cd "$(dirname "$0")/.."
CFG=DevConfig.local.json
S=$(python3 -c "import json;print(json.load(open('$CFG'))['baseURL'])")
U=$(python3 -c "import json;print(json.load(open('$CFG'))['username'])")
P=$(python3 -c "import json;print(json.load(open('$CFG'))['password'])")
UD=$(cat .simudid)
APP="build/dd/Build/Products/Debug-iphonesimulator/yG Music.app"
BID=$(defaults read "$(pwd)/$APP/Info.plist" CFBundleIdentifier)
xcrun simctl install "$UD" "$APP" >/dev/null
xcrun simctl terminate "$UD" "$BID" 2>/dev/null
for kv in "$@"; do export "SIMCTL_CHILD_$kv"; done
SIMCTL_CHILD_YGMUSIC_SERVER="$S" SIMCTL_CHILD_YGMUSIC_USER="$U" SIMCTL_CHILD_YGMUSIC_PASSWORD="$P" \
  xcrun simctl launch "$UD" "$BID" >/dev/null
