#!/bin/sh
# Fotografa la finestra di yG Music sul Mac, anche se è coperta da altre.
#   ./Scripts/shot_mac.sh nome   → build/mac/nome.png
cd "$(dirname "$0")/.."
mkdir -p build/mac
ID=$(swift -e 'import CoreGraphics
let l = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as! [[String: Any]]
for w in l where (w["kCGWindowOwnerName"] as? String) == "yG Music" && (w["kCGWindowLayer"] as? Int) == 0 {
  let b = w["kCGWindowBounds"] as! [String: Any]
  // la più grande: le altre sono la barra dei menu e finestre di servizio
  if (b["Width"] as! Double) >= 600, (b["Height"] as! Double) >= 400 { print(w["kCGWindowNumber"] as! Int); break }
}')
[ -n "$ID" ] || { echo "finestra non trovata"; exit 1; }
screencapture -x -o -l "$ID" "build/mac/${1:-shot}.png" && sips -Z 1600 "build/mac/${1:-shot}.png" >/dev/null && echo "build/mac/${1:-shot}.png"
