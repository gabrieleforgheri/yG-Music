#!/bin/bash
# Compila yG Music per iPhone e impacchetta un .ipa con firma ad-hoc,
# pronto per essere installato con Sideloadly o AltStore.
#
#   ./Scripts/build_ipa.sh            → build/yGMusic.ipa
#   ./Scripts/build_ipa.sh Debug      → build con simboli di debug
set -euo pipefail

cd "$(dirname "$0")/.."

CONFIGURATION="${1:-Release}"
BUILD_DIR="build"
DERIVED="$BUILD_DIR/dd"
PAYLOAD="$BUILD_DIR/Payload"
IPA="$BUILD_DIR/yGMusic.ipa"

echo "▸ Rigenerazione del progetto Xcode"
xcodegen generate >/dev/null

echo "▸ Compilazione ($CONFIGURATION, iphoneos, senza firma)"
xcodebuild \
  -project YGMusic.xcodeproj \
  -scheme YGMusic \
  -configuration "$CONFIGURATION" \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED" \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  build | grep -E "error:|warning: .*(deprecated|unused)|BUILD" || true

APP="$DERIVED/Build/Products/$CONFIGURATION-iphoneos/yG Music.app"
if [ ! -d "$APP" ]; then
  echo "✗ Bundle non trovato in $APP" >&2
  exit 1
fi

echo "▸ Impacchettamento"
rm -rf "$PAYLOAD" "$IPA"
mkdir -p "$PAYLOAD"
cp -R "$APP" "$PAYLOAD/"

# Firma ad-hoc: AltStore rifirma con l'Apple ID di chi installa, ma un binario senza
# nessuna firma lo rifiuta ("invalid parameters"). Come l'ipa di Massimali.
codesign -f -s - "$PAYLOAD/yG Music.app"

# L'archivio deve avere Payload/ alla radice: è quello che si aspetta l'installer.
(cd "$BUILD_DIR" && zip -qry "yGMusic.ipa" "Payload")
rm -rf "$PAYLOAD"

SIZE=$(du -h "$IPA" | cut -f1)
echo "✓ $IPA ($SIZE)"
echo
echo "Per installarlo:"
echo "  · Sideloadly: trascina l'IPA, inserisci il tuo Apple ID, Start"
echo "  · AltStore:   AltStore → My Apps → + → scegli l'IPA"
