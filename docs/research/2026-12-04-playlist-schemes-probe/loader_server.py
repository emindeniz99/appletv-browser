"""Throwaway measuring probe for docs/bugs/2026-12-04-playlist-file-addresses.md, with
Loader.swift: serves ./assets on 127.0.0.1:8433 and keeps the headers of each request (GET /log
returns and clears them). Run: /usr/bin/python3 -I loader_server.py."""
import http.server, json, os, sys, threading
HERE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "assets")
LOG = []
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        if self.path == "/log":
            b = json.dumps(LOG).encode(); LOG.clear()
            self.send_response(200); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b); return
        LOG.append({"path": self.path, "headers": {k: v for k, v in self.headers.items() if k.lower() in ("x-asset", "x-redirect", "referer", "cookie", "range", "user-agent")}})
        p = os.path.normpath(os.path.join(HERE, self.path.lstrip("/")))
        if not p.startswith(HERE) or not os.path.isfile(p):
            self.send_response(404); self.send_header("Content-Length", "0"); self.end_headers(); return
        data = open(p, "rb").read()
        kind = {"ts": "video/mp2t", "m4s": "video/iso.segment", "mp4": "video/mp4", "vtt": "text/vtt"}.get(p.rsplit(".", 1)[-1], "application/octet-stream")
        self.send_response(200); self.send_header("Content-Type", kind); self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
open(os.path.join(HERE, "sub.vtt"), "w").write("WEBVTT\n\n00:00.000 --> 00:30.000\nhello\n")
s = http.server.ThreadingHTTPServer(("127.0.0.1", 8433), H)
print("ready", flush=True)
s.serve_forever()
