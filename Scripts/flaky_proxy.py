# Proxy verso music.yrb4g.com che la prova sul telefono rompe a comando:
#   /__down?s=N  per N secondi chiude ogni connessione (anche quelle in corso)
#   /__slow?s=N&kbps=K  per N secondi manda al più K kB/s
import http.client, socket, threading, time, sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs
UP = "music.yrb4g.com"
state = {"down": 0.0, "slow": 0.0, "kbps": 0}
def log(*a): print(time.strftime("%H:%M:%S"), *a, flush=True)
class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def drop(self):
        try: self.connection.shutdown(socket.SHUT_RDWR)
        except OSError: pass
        self.close_connection = True
    def do_GET(self):
        u = urlparse(self.path); q = parse_qs(u.query)
        if u.path in ("/__down", "/__slow"):
            s = float(q.get("s", ["10"])[0])
            if u.path == "/__down": state["down"] = time.time() + s
            else: state["slow"] = time.time() + s; state["kbps"] = int(q.get("kbps", ["30"])[0])
            log(u.path, s); self.send_response(200); self.send_header("Content-Length", "0"); self.end_headers(); return
        if time.time() < state["down"]: log("DROP", u.path); return self.drop()
        c = http.client.HTTPSConnection(UP, timeout=30)
        h = {k: v for k, v in self.headers.items() if k.lower() not in ("host", "connection", "accept-encoding")}
        h["Host"] = UP
        c.request("GET", self.path, headers=h)
        r = c.getresponse()
        log(r.status, u.path, self.headers.get("Range", ""))
        self.send_response(r.status)
        for k, v in r.getheaders():
            if k.lower() not in ("connection", "transfer-encoding", "content-encoding"): self.send_header(k, v)
        length = r.getheader("Content-Length")
        if length is None: self.send_header("Connection", "close"); self.close_connection = True
        self.end_headers()
        try:
            while True:
                if time.time() < state["down"]: log("CUT", u.path); c.close(); return self.drop()
                slow = time.time() < state["slow"]
                chunk = r.read(state["kbps"] * 1024 // 4 if slow else 65536)
                if not chunk: break
                self.wfile.write(chunk)
                if slow: time.sleep(0.25)
        except OSError: pass
        c.close()
ThreadingHTTPServer.daemon_threads = True
ThreadingHTTPServer(("0.0.0.0", int(sys.argv[1]) if len(sys.argv) > 1 else 8765), H).serve_forever()
