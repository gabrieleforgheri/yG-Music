#!/bin/sh
# Apre la build per Mac già compilata con le credenziali di DevConfig.local.json,
# in sottofondo. Le variabili in più passano all'app: ./Scripts/run_mac_demo.sh YGMUSIC_ROUTE=liked
cd "$(dirname "$0")/.."
CFG=DevConfig.local.json
export YGMUSIC_SERVER=$(python3 -c "import json;print(json.load(open('$CFG'))['baseURL'])")
export YGMUSIC_USER=$(python3 -c "import json;print(json.load(open('$CFG'))['username'])")
export YGMUSIC_PASSWORD=$(python3 -c "import json;print(json.load(open('$CFG'))['password'])")
for kv in "$@"; do export "$kv"; done
pkill -x YGMusic 2>/dev/null; sleep 1
nohup "build/dd-mac/Build/Products/Debug-maccatalyst/yG Music.app/Contents/MacOS/YGMusic" > build/mac.log 2>&1 &
