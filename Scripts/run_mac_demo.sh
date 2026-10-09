#!/bin/sh
# Apre la build per Mac già compilata con le credenziali di DevConfig.local.json,
# in sottofondo. Le variabili in più passano all'app: ./Scripts/run_mac_demo.sh NAVIFY_ROUTE=liked
cd "$(dirname "$0")/.."
CFG=DevConfig.local.json
export NAVIFY_SERVER=$(python3 -c "import json;print(json.load(open('$CFG'))['baseURL'])")
export NAVIFY_USER=$(python3 -c "import json;print(json.load(open('$CFG'))['username'])")
export NAVIFY_PASSWORD=$(python3 -c "import json;print(json.load(open('$CFG'))['password'])")
for kv in "$@"; do export "$kv"; done
pkill -x Navify 2>/dev/null; sleep 1
nohup build/dd-mac/Build/Products/Debug-maccatalyst/Navify.app/Contents/MacOS/Navify > build/mac.log 2>&1 &
