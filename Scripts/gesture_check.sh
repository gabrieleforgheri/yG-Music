#!/bin/sh
# Prove dei gesti con tocchi "da dito" tramite baguette (brew install baguette).
# Riproduce i casi che il mouse del simulatore e XCUITest non coprono: dita
# storte, scorrimenti sopra le righe, ritorno dal bordo sopra i brani, colpo
# di lato con deriva verticale. Salva le schermate in build/gestures/.
# Richiede la build Debug in build/dd e DevConfig.local.json.
set -e
cd "$(dirname "$0")/.."
UD=$(cat .simudid); OUT=build/gestures; mkdir -p "$OUT"
CFG=DevConfig.local.json
S=$(python3 -c "import json;print(json.load(open('$CFG'))['baseURL'])")
U=$(python3 -c "import json;print(json.load(open('$CFG'))['username'])")
P=$(python3 -c "import json;print(json.load(open('$CFG'))['password'])")
Q="u=$U&p=$P&v=1.16.1&c=ygmusic-test&f=json"
ALBUM=$(curl -s "$S/rest/getAlbumList2?type=alphabeticalByName&size=20&$Q" | python3 -c "import json,sys;l=json.load(sys.stdin)['subsonic-response']['albumList2']['album'];l.sort(key=lambda a:-a['songCount']);print(l[0]['id'])")
shot() { baguette screenshot --udid "$UD" --output "$OUT/$1.png" >/dev/null 2>&1; echo "  $1"; }
F=Scripts/finger.py

echo "Album: scorrimento sopra le righe, dito storto, ritorno dal bordo sopra una riga"
Scripts/launch.sh YGMUSIC_ROUTE=album:$ALBUM; sleep 6
$F path --ms 8 200,700 214,702 216,690 218,600 220,450 hold:100; sleep 1; shot album-scrolled
$F path --ms 8 200,300 212,310 222,440 230,520 236,760 hold:100; sleep 1; shot album-back-at-top
$F path --edge left 2,700 60,705 180,712 260,715; sleep 1.2; shot album-edge-back-over-rows

echo "Lettore: colpo di lato con deriva (cambia brano), verticale dalla barra (scorre), verticale dalla copertina (chiude)"
Scripts/launch.sh YGMUSIC_PLAY=$ALBUM:full; sleep 7
$F path --ms 6 330,330 250,345 150,370 60,400; sleep 1.5; shot player-skipped
$F path --ms 8 120,651 124,600 128,500 130,350 hold:100; sleep 1.2; shot player-scrolled-from-bar
$F path --ms 8 200,300 202,400 204,600 206,800 hold:300; sleep 1.2
$F path --ms 8 200,300 205,400 210,520 212,650; sleep 1.5; shot player-dismissed

echo "Coda: su nella lista scorre, giù con lista scorsa scorre, su dall'intestazione allarga"
Scripts/launch.sh YGMUSIC_PLAY=$ALBUM:full YGMUSIC_QUEUE=1; sleep 7
$F path --ms 8 200,700 200,400 hold:100; sleep 1; shot queue-list-scrolled
$F path --ms 8 200,500 202,600 204,800 hold:100; sleep 1.2; shot queue-list-back
$F path --ms 8 200,360 200,250 200,100 hold:100; sleep 1.2; shot queue-expanded

echo "Menu laterale: apertura dal bordo, voce, chiusura toccando fuori"
Scripts/launch.sh YGMUSIC_TAB=home; sleep 5
$F path --edge left --ms 10 2,400 60,402 160,410 300,412; sleep 1.2; shot menu-open
$F tap 380 400; sleep 1.2; shot menu-closed
echo "Schermate in $OUT"
