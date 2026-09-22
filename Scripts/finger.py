#!/usr/bin/env python3
"""Tocchi "da dito" sul simulatore tramite `baguette input`.

Uso:
  finger.py tap X Y
  finger.py path [--edge left|bottom|top|right] [--ms 8] X0,Y0 X1,Y1 ... [hold:MS] ...
    Trascina lungo la spezzata data, interpolando ogni tratto a passi di --ms
    millisecondi. `hold:MS` fra due punti ferma il dito. Coordinate in punti
    (schermo 402x874, iPhone 17 Pro).

Diversamente da XCUITest il tracciato può essere curvo o storto, come un dito
vero: serve a riprodurre i gesti annullati dallo scorrimento e le partenze
inclinate che sul simulatore, col mouse, non si vedono mai.
"""
import json, subprocess, sys, time, math, os

W, H = 402, 874
UDID = open(os.path.join(os.path.dirname(__file__), "..", ".simudid")).read().strip()

def run(events):
    # Gli ack vanno letti: con stdout scartato gli eventi non arrivano.
    p = subprocess.Popen(["baguette", "input", "--udid", UDID], stdin=subprocess.PIPE,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1)
    for ev, delay in events:
        p.stdin.write(json.dumps(ev) + "\n"); p.stdin.flush()
        while True:
            line = p.stdout.readline()
            if not line or line.startswith("{"): break
        time.sleep(delay)
    time.sleep(0.3)
    p.stdin.close(); p.communicate(timeout=5)

def touch(kind, x, y, edge):
    ev = {"type": f"touch1-{kind}", "x": x, "y": y, "width": W, "height": H}
    if edge: ev["edge"] = edge
    return ev

def main():
    args = sys.argv[1:]
    if not args: print(__doc__); return
    if args[0] == "tap":
        x, y = float(args[1]), float(args[2])
        run([(touch("down", x, y, None), 0.06), (touch("up", x, y, None), 0)])
        return
    edge, ms, pts = None, 8, []
    i = 1
    while i < len(args):
        a = args[i]
        if a == "--edge": edge = args[i+1]; i += 2; continue
        if a == "--ms": ms = int(args[i+1]); i += 2; continue
        pts.append(a); i += 1
    events, prev = [], None
    for tok in pts:
        if tok.startswith("hold:"):
            events.append((touch("move", prev[0], prev[1], edge), int(tok[5:]) / 1000)); continue
        x, y = map(float, tok.split(","))
        if prev is None:
            events.append((touch("down", x, y, edge), ms / 1000))
        else:
            steps = max(1, int(math.hypot(x - prev[0], y - prev[1]) / 6))
            for s in range(1, steps + 1):
                t = s / steps
                events.append((touch("move", prev[0] + (x - prev[0]) * t, prev[1] + (y - prev[1]) * t, edge), ms / 1000))
        prev = (x, y)
    events.append((touch("up", prev[0], prev[1], edge), 0))
    run(events)

main()
