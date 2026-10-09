import CoreGraphics
import Foundation
// uso: click <x> <y> [right|double|move] — coordinate nei pixel della foto (larga 1600)
let a = CommandLine.arguments
let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
var origin = CGPoint.zero, w = 0.0
let pid = Int(a.last!)!
for win in l where (win["kCGWindowOwnerPID"] as? Int) == pid && (win["kCGWindowLayer"] as? Int) == 0 {
  let b = win["kCGWindowBounds"] as! [String: Any]
  if (b["Width"] as! Double) >= 600 { origin = CGPoint(x: b["X"] as! Double, y: b["Y"] as! Double); w = b["Width"] as! Double; break }
}
let k = w / min(1600, w * 2)
let p = CGPoint(x: origin.x + Double(a[1])! * k, y: origin.y + Double(a[2])! * k)
let mode = a.count > 4 ? a[3] : "left"
guard w > 0 else { print("finestra non trovata"); exit(1) }
func post(_ t: CGEventType, _ b: CGMouseButton, _ n: Int64 = 1) { let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: b)!; e.setIntegerValueField(.mouseEventClickState, value: n); e.post(tap: .cghidEventTap); usleep(60000) }
post(.mouseMoved, .left)
switch mode {
case "move": break
case "right": post(.rightMouseDown, .right); post(.rightMouseUp, .right)
case "double": post(.leftMouseDown, .left); post(.leftMouseUp, .left); post(.leftMouseDown, .left, 2); post(.leftMouseUp, .left, 2)
default: post(.leftMouseDown, .left); post(.leftMouseUp, .left)
}
