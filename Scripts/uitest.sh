#!/bin/sh
# Esegue le prove d'interfaccia con le credenziali di DevConfig.local.json e
# un album e un artista presi dal server. Uso: Scripts/uitest.sh [Classe[/prova]]...
set -e
cd "$(dirname "$0")/.."
CFG=DevConfig.local.json
S=$(python3 -c "import json;print(json.load(open('$CFG'))['baseURL'])")
U=$(python3 -c "import json;print(json.load(open('$CFG'))['username'])")
P=$(python3 -c "import json;print(json.load(open('$CFG'))['password'])")
Q="u=$U&p=$P&v=1.16.1&c=navify-test&f=json"
ALBUM=$(curl -s "$S/rest/getAlbumList2?type=alphabeticalByName&size=1&$Q" | python3 -c "import json,sys;print(json.load(sys.stdin)['subsonic-response']['albumList2']['album'][0]['id'])")
ARTIST=$(curl -s "$S/rest/getArtists?$Q" | python3 -c "import json,sys;print(json.load(sys.stdin)['subsonic-response']['artists']['index'][0]['artist'][0]['id'])")
ONLY=""
for t in "$@"; do ONLY="$ONLY -only-testing:NavifyUITests/$t"; done
[ -z "$ONLY" ] && ONLY="-only-testing:NavifyUITests"
TEST_RUNNER_NAVIFY_SERVER="$S" TEST_RUNNER_NAVIFY_USER="$U" TEST_RUNNER_NAVIFY_PASSWORD="$P" \
TEST_RUNNER_NAVIFY_ALBUM="$ALBUM" TEST_RUNNER_NAVIFY_ARTIST="$ARTIST" \
xcodebuild test -project Navify.xcodeproj -scheme Navify -derivedDataPath build/dd \
  -destination "id=$(cat .simudid)" $ONLY 2>&1 | grep -E "^Test Case.*(passed|failed)|error:|\*\* TEST"
